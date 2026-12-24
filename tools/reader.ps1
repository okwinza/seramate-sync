<#
.SYNOPSIS
Development reader for the Seramate Sync pixel strip (docs/PROTOCOL.md).

.DESCRIPTION
Prints one JSON line per new message to stdout and diagnostics to stderr. Only looks at the screen: it
never activates the game window and never sends it input.

  reader.ps1                              watch the running game
  reader.ps1 -ProcessName WowT            watch another client
  reader.ps1 -ProcessId 1234              choose between several running clients
  reader.ps1 -TestImage a.png b.png       decode images and exit, with code 1 if any holds no valid frame

Window finding and capture derive from wow-ai's bridge/capture.ps1, Copyright (c) 2026 chelinho139, MIT
(https://github.com/chelinho139/wow-ai); see THIRD_PARTY.txt.
#>
[CmdletBinding(PositionalBinding = $false)]
param(
	[string]$ProcessName = "Wow",
	[int]$ProcessId,
	[int]$IntervalMs = 100,
	[string[]]$TestImage,
	# `powershell -File` passes "a.png b.png" as separate arguments, so the rest land here.
	[Parameter(ValueFromRemainingArguments = $true)]
	[string[]]$MoreImages
)

$ErrorActionPreference = "Stop"

if ($MoreImages -and -not $TestImage) {
	[Console]::Error.WriteLine("unknown arguments: $MoreImages")
	exit 2
}

Add-Type -AssemblyName System.Drawing
# PowerShell 7 spreads System.Drawing over assemblies that differ between its versions, and drops its
# default references once any are given; 5.1 needs only the one.
$drawing = [System.Drawing.Bitmap].Assembly
$references = @($drawing.Location)
if ($PSVersionTable.PSVersion.Major -ge 6) {
	$references += "System.Runtime", "System.Collections", "System.Runtime.InteropServices"
	$references += $drawing.GetReferencedAssemblies() | Where-Object { $_.Name -match "Drawing|Windows" } |
		ForEach-Object { [Reflection.Assembly]::Load($_).Location }
}

# C# 5 only: that is what Windows PowerShell 5.1 compiles.
Add-Type -ReferencedAssemblies $references -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

namespace SeramateSync
{
	public sealed class Frame
	{
		public string Error; // null when the frame is valid
		public int Id, Part, Parts;
		public byte[] Payload;
	}

	public static class Strip
	{
		public const int Cell = 4, Columns = 160, Rows = 24;
		public const int Width = Cell * Columns, Height = Cell * Rows;
		const int Header = 10, Trailer = 4, MaxPayload = 1400;

		// Returns null when there is no strip in the image.
		public static Frame Decode(Bitmap image)
		{
			int columns = Math.Min(Columns, image.Width / Cell), rows = Math.Min(Rows, image.Height / Cell);
			if (columns < Columns || rows < 1) return Fail("image is smaller than the strip");

			byte[] bytes = Unpack(image, rows);
			if (bytes[0] != 0xC7 || bytes[1] != 0x53) return null;
			if (bytes[2] != 1) return Fail("unknown version " + bytes[2]);
			if (bytes[3] != 1) return Fail("unknown kind " + bytes[3]);
			int length = U16(bytes, 8);
			if (length > MaxPayload || Header + length + Trailer > bytes.Length) return Fail("bad length " + length);

			uint a = 1, b = 0;
			for (int i = 2; i < Header + length; i++)
			{
				a = (a + bytes[i]) % 65521;
				b = (b + a) % 65521;
			}
			int end = Header + length;
			if (U16(bytes, end) != b || U16(bytes, end + 2) != a) return Fail("checksum mismatch");

			Frame frame = new Frame();
			frame.Id = U16(bytes, 4);
			frame.Part = bytes[6];
			frame.Parts = bytes[7];
			if (frame.Part < 1 || frame.Part > frame.Parts) return Fail("bad part " + frame.Part + "/" + frame.Parts);
			frame.Payload = new byte[length];
			Array.Copy(bytes, Header, frame.Payload, 0, length);
			return frame;
		}

		static byte[] Unpack(Bitmap image, int rows)
		{
			Rectangle area = new Rectangle(0, 0, Width, rows * Cell);
			BitmapData data = image.LockBits(area, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
			byte[] bytes = new byte[Columns * rows * 3 / 8];
			try
			{
				byte[] line = new byte[Width * 4];
				int acc = 0, bits = 0, count = 0;
				for (int row = 0; row < rows; row++)
				{
					Marshal.Copy(new IntPtr(data.Scan0.ToInt64() + (long)data.Stride * (row * Cell + Cell / 2)), line, 0, line.Length);
					for (int column = 0; column < Columns; column++)
					{
						int at = (column * Cell + Cell / 2) * 4; // blue, green, red, alpha
						acc = (acc << 3) | (line[at + 2] >= 128 ? 4 : 0) | (line[at + 1] >= 128 ? 2 : 0) | (line[at] >= 128 ? 1 : 0);
						bits += 3;
						if (bits >= 8)
						{
							bits -= 8;
							bytes[count++] = (byte)(acc >> bits);
							acc &= (1 << bits) - 1;
						}
					}
				}
			}
			finally
			{
				image.UnlockBits(data);
			}
			return bytes;
		}

		static int U16(byte[] bytes, int at) { return bytes[at] << 8 | bytes[at + 1]; }

		static Frame Fail(string error)
		{
			Frame frame = new Frame();
			frame.Error = error;
			return frame;
		}
	}

	// Collects the parts of messages, in any order.
	public sealed class Assembler
	{
		sealed class Partial
		{
			public byte[][] Parts;
			public int Have;
			public DateTime Touched;
		}

		// Message ids come round again, so parts left from a message that never completed must not linger.
		static readonly TimeSpan Expiry = TimeSpan.FromMinutes(2);
		readonly Dictionary<int, Partial> partials = new Dictionary<int, Partial>();

		public int Pending { get { return partials.Count; } }

		// Returns the whole message once its last part arrives, otherwise null.
		public byte[] Add(Frame frame)
		{
			DateTime now = DateTime.UtcNow;
			foreach (int id in new List<int>(partials.Keys))
				if (now - partials[id].Touched > Expiry) partials.Remove(id);

			Partial partial;
			int index = frame.Part - 1;
			// Another part count, or other bytes in a part we hold, means the id was reused.
			if (!partials.TryGetValue(frame.Id, out partial) || partial.Parts.Length != frame.Parts
				|| (partial.Parts[index] != null && !Same(partial.Parts[index], frame.Payload)))
			{
				partial = new Partial();
				partial.Parts = new byte[frame.Parts][];
				partials[frame.Id] = partial;
			}
			partial.Touched = now;
			if (partial.Parts[index] == null)
			{
				partial.Parts[index] = frame.Payload;
				partial.Have++;
			}
			if (partial.Have < partial.Parts.Length) return null;

			partials.Remove(frame.Id);
			MemoryStream message = new MemoryStream();
			foreach (byte[] part in partial.Parts) message.Write(part, 0, part.Length);
			return message.ToArray();
		}

		static bool Same(byte[] a, byte[] b)
		{
			if (a.Length != b.Length) return false;
			for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
			return true;
		}
	}

	public static class Window
	{
		[StructLayout(LayoutKind.Sequential)] struct Point { public int X, Y; }
		[StructLayout(LayoutKind.Sequential)] struct Rect { public int Left, Top, Right, Bottom; }

		[DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr window, ref Point point);
		[DllImport("user32.dll")] static extern bool GetClientRect(IntPtr window, out Rect rect);
		[DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
		[DllImport("user32.dll")] public static extern bool IsWindow(IntPtr window);
		[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);

		// Copies the client area's top-left corner from the screen into image. Returns an error or null.
		public static string Capture(IntPtr window, Bitmap image)
		{
			// Physical pixels on every monitor. The PowerShell host has already fixed the process-wide
			// setting, so this is per thread, and set on each call because PowerShell may switch threads.
			try { SetThreadDpiAwarenessContext(new IntPtr(-4)); }
			catch (EntryPointNotFoundException) { }

			Rect client;
			Point corner = new Point();
			if (!GetClientRect(window, out client) || !ClientToScreen(window, ref corner)) return "window is gone";
			if (client.Right < Strip.Width || client.Bottom < Strip.Height)
				return "window is smaller than the strip: " + client.Right + "x" + client.Bottom;
			try
			{
				using (Graphics graphics = Graphics.FromImage(image))
					graphics.CopyFromScreen(corner.X, corner.Y, 0, 0, image.Size);
			}
			catch (Exception e) // the lock screen and UAC prompts refuse captures
			{
				return "capture failed: " + e.Message;
			}
			return null;
		}
	}
}
'@

$assembler = New-Object SeramateSync.Assembler
$seen = New-Object 'System.Collections.Generic.HashSet[string]'
$stdout = [Console]::OpenStandardOutput()
$lastNote = ""

function Write-Note([string]$text) {
	[Console]::Error.WriteLine($text)
}

# For the live loop: says something once, until it changes.
function Write-Status([string]$text) {
	if ($text -ne $script:lastNote) {
		$script:lastNote = $text
		Write-Note $text
	}
}

function Receive-Frame($frame) {
	$message = $assembler.Add($frame)
	if ($null -eq $message) {
		return
	}
	try {
		$json = ConvertFrom-Json ([Text.Encoding]::UTF8.GetString($message))
	} catch {
		Write-Note "message $($frame.Id) is not JSON: $($_.Exception.Message)"
		return
	}
	if ($seen.Add("$($json.session)/$($json.section)/$($json.rev)")) {
		# Raw bytes: the console's own encoding would mangle UTF-8 or prepend a BOM.
		$stdout.Write($message, 0, $message.Length)
		$stdout.WriteByte(10)
		$stdout.Flush()
	}
}

if ($TestImage) {
	$failed = $false
	foreach ($path in @($TestImage) + @($MoreImages | Where-Object { $_ })) {
		try {
			$image = New-Object System.Drawing.Bitmap (Convert-Path -LiteralPath $path)
			try { $frame = [SeramateSync.Strip]::Decode($image) } finally { $image.Dispose() }
			$problem = if ($null -eq $frame) { "no strip" } else { $frame.Error }
		} catch {
			$problem = $_.Exception.Message
		}
		if ($problem) {
			Write-Note "${path}: $problem"
			$failed = $true
			continue
		}
		Write-Note "${path}: message $($frame.Id), part $($frame.Part)/$($frame.Parts), $($frame.Payload.Length) bytes"
		Receive-Frame $frame
	}
	if ($assembler.Pending) {
		Write-Note "$($assembler.Pending) message(s) incomplete"
	}
	exit [int]$failed
}

$image = New-Object System.Drawing.Bitmap ([SeramateSync.Strip]::Width), ([SeramateSync.Strip]::Height)
$window = [IntPtr]::Zero
while ($true) {
	if (-not [SeramateSync.Window]::IsWindow($window)) {
		$games = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
			Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero -and (-not $ProcessId -or $_.Id -eq $ProcessId) })
		if ($games.Count -gt 1) {
			Write-Note "several $ProcessName windows, choose with -ProcessId: $($games.Id -join ', ')"
		}
		$game = $games | Select-Object -First 1
		if (-not $game) {
			Write-Status "no $ProcessName window, waiting for the game"
			Start-Sleep -Seconds 2
			continue
		}
		$window = $game.MainWindowHandle
		Write-Status "watching $ProcessName, pid $($game.Id)"
	}
	if ([SeramateSync.Window]::IsIconic($window)) {
		Write-Status "game is minimised"
		Start-Sleep -Seconds 1
		continue
	}
	$problem = [SeramateSync.Window]::Capture($window, $image)
	if ($problem) {
		Write-Status $problem
		Start-Sleep -Seconds 1
		continue
	}
	$frame = [SeramateSync.Strip]::Decode($image)
	if ($null -eq $frame) {
		Write-Status "no strip on screen"
	} elseif ($frame.Error) {
		Write-Status "strip rejected: $($frame.Error)"
	} else {
		Write-Status "receiving"
		Receive-Frame $frame
	}
	Start-Sleep -Milliseconds $IntervalMs
}
