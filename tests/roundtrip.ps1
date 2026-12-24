<#
Encodes messages with the addon's Lua codec, draws them as images and decodes those with tools/reader.ps1.
Run from Windows; the repo and its lua5.1 and python3 with Pillow live in WSL:

  powershell -ExecutionPolicy Bypass -File \\wsl.localhost\Ubuntu-22.04\home\...\seramate-sync\tests\roundtrip.ps1
#>
$ErrorActionPreference = "Stop"

$repo = (Split-Path -Parent $PSScriptRoot) -replace '^Microsoft\.PowerShell\.Core\\FileSystem::', ''
if ($repo -notmatch '^\\\\wsl(?:\.localhost|\$)\\([^\\]+)(\\.*)$') {
	throw "Run this from the repo's \\wsl.localhost path, not $repo"
}
$distro, $linuxRepo = $Matches[1], ($Matches[2] -replace '\\', '/')

$work = Join-Path ([IO.Path]::GetTempPath()) "seramate-sync-$PID"
[void](New-Item -ItemType Directory $work)
$script:failures = 0

function Assert([string]$name, [bool]$ok) {
	Write-Host "$(if ($ok) { 'ok  ' } else { 'FAIL' }) $name"
	if (-not $ok) { $script:failures++ }
}

# Runs the reader on images; stdout goes straight to a file, since a pipeline would re-encode it.
function Invoke-Reader([string]$shell, [string[]]$images) {
	$arguments = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$repo\tools\reader.ps1`"", "-TestImage") +
		($images | ForEach-Object { "`"$work\$_.png`"" })
	$process = Start-Process $shell $arguments -Wait -PassThru -NoNewWindow `
		-RedirectStandardOutput "$work\out" -RedirectStandardError "$work\err"
	@{ code = $process.ExitCode; out = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$work\out")) }
}

# The bytes the reader should print: each message followed by a newline.
function Get-Expected([string[]]$names) {
	$bytes = @($names | ForEach-Object { [IO.File]::ReadAllBytes("$work\$_.json") + [byte]10 })
	[Convert]::ToBase64String([byte[]]$bytes)
}

try {
	$linuxWork = (wsl.exe -d $distro -- wslpath -a ($work -replace '\\', '/')).Trim()
	$counts = wsl.exe -d $distro --cd $linuxRepo -- python3 tests/render.py $linuxWork
	if ($LASTEXITCODE -ne 0) { throw "render.py failed" }
	$long, $short = $counts.Trim() -split ' ' | ForEach-Object { [int]$_ }
	Write-Host "messages of $long and $short parts"

	$shells = @("powershell", "pwsh") | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue }
	foreach ($shell in $shells) {
		$parts = $long..1
		$r = Invoke-Reader $shell (@("long-1") + ($parts | ForEach-Object { "long-$_" }) + ($parts | ForEach-Object { "long-$_" }))
		Assert "$shell`: parts in reverse order, repeated, give the message once" ($r.code -eq 0 -and $r.out -eq (Get-Expected "long"))

		foreach ($variant in "shifted", "gamma") {
			$r = Invoke-Reader $shell ($parts | ForEach-Object { "$variant-$_" })
			Assert "$shell`: $variant colors decode" ($r.code -eq 0 -and $r.out -eq (Get-Expected "long"))
		}

		$r = Invoke-Reader $shell (@("long-1") + (1..$short | ForEach-Object { "short-$_" }) + (1..$long | ForEach-Object { "long-$_" }))
		Assert "$shell`: an id reused with another part count starts over" ($r.code -eq 0 -and $r.out -eq (Get-Expected "short", "long"))

		$r = Invoke-Reader $shell (@("corrupt") + (2..$long | ForEach-Object { "long-$_" }))
		Assert "$shell`: a corrupted cell is rejected" ($r.code -eq 1 -and $r.out -eq "" -and
			(Get-Content -Raw "$work\err") -match 'corrupt\.png: checksum mismatch')

		$r = Invoke-Reader $shell "black"
		Assert "$shell`: an image without a strip is rejected" ($r.code -eq 1 -and $r.out -eq "" -and
			(Get-Content -Raw "$work\err") -match 'black\.png: no strip')
	}
} finally {
	Remove-Item -Recurse -Force $work
}
Write-Host "$script:failures failed"
exit [int]($script:failures -gt 0)
