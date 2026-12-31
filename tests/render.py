"""Renders strip images for tests/roundtrip.ps1, from the cells the addon's own Lua codec produces.

usage: render.py OUTDIR    (run from the repo root; needs lua5.1 and Pillow)
"""

import pathlib
import random
import subprocess
import sys

from PIL import Image

CELL, COLUMNS, ROWS = 4, 160, 24  # what a reader looks at; the addon uses less
PART = 106

# Writes the message to argv[1], then prints each frame as one line of cells, "101" per cell.
LUA = r"""
local ns = {}
for _, name in ipairs({ "util", "json", "codec" }) do
	assert(loadfile("Core/" .. name .. ".lua"))("SeramateSync", ns)
end
local function send(id, path, rev, size)
	-- Two bytes a letter, so the part boundaries can fall inside one. The dots shift them by a byte.
	local names = {}
	for i = 1, size do
		names[i] = { name = "Кровавыйэльф" .. i, realm = "Blackmoore-Zerstörte Öde", note = '"\\\n' .. ("."):rep(i) .. ("ж"):rep(60) }
	end
	local message = ns.Json.encode({
		v = 1, session = "9f3a01c2", section = "match", rev = rev, at = 1766600000, guid = "Player-1403-0A1B2C3D",
		data = { session = "decoy", members = names },
	})
	local file = assert(io.open(path, "wb"))
	file:write(message)
	file:close()
	for _, bytes in ipairs(ns.Codec.frames(id, message)) do
		local line = {}
		for i, cell in ipairs(ns.Codec.cells(bytes)) do
			line[i] = table.concat({ ns.Codec.color(cell) })
		end
		print(table.concat(line))
	end
end
send(tonumber(arg[1]), arg[2], tonumber(arg[3]), tonumber(arg[4]))
"""


def encode(message_id, path, rev, size):
    args = ["lua5.1", "-", str(message_id), str(path), str(rev), str(size)]
    lines = subprocess.run(args, input=LUA, text=True, capture_output=True, check=True).stdout.split()
    return [[tuple(int(c) * 255 for c in line[i:i + 3]) for i in range(0, len(line), 3)] for line in lines]


def render(cells, corrupt=None):
    """The strip over noise standing in for the game world, which shows below the last row."""
    rng = random.Random(1)
    width, height = COLUMNS * CELL, ROWS * CELL
    image = Image.frombytes("RGB", (width, height), rng.randbytes(width * height * 3))
    cells = cells + [(0, 0, 0)] * (-len(cells) % COLUMNS)
    if corrupt is not None:
        red, green, blue = cells[corrupt]
        cells[corrupt] = (red, 255 - green, blue)
    for i, color in enumerate(cells):
        x, y = i % COLUMNS * CELL, i // COLUMNS * CELL
        image.paste(color, (x, y, x + CELL, y + CELL))
    return image


def main():
    out = pathlib.Path(sys.argv[1])
    long = encode(65535, out / "long.json", 1, 3)
    short = encode(65535, out / "short.json", 2, 1)
    assert len(long) > len(short) > 1, "both messages need several parts, and different counts"

    message = (out / "long.json").read_bytes()
    split = [i for i in range(PART, len(message), PART) if message[i] & 0xC0 == 0x80]
    assert split, "no part boundary falls inside a character"

    for i, cells in enumerate(long, 1):
        image = render(cells)
        image.save(out / f"long-{i}.png")
        # Washed out and dimmed: black becomes 90, white 170, so both stay on their side of 128.
        image.point(lambda v: 90 + v * 80 // 255).save(out / f"shifted-{i}.png")
        # Gamma leaves pure black and white alone; on top of the dimming it moves both.
        image.point(lambda v: round(255 * ((20 + v * 200 // 255) / 255) ** 2)).save(out / f"gamma-{i}.png")
    for i, cells in enumerate(short, 1):
        render(cells).save(out / f"short-{i}.png")
    render(long[0], corrupt=200).save(out / "corrupt.png")
    Image.new("RGB", (COLUMNS * CELL, ROWS * CELL)).save(out / "black.png")
    print(len(long), len(short))


main()
