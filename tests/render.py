"""Renders strip images for tests/roundtrip.ps1, from the cells the addon's own Lua codec produces.

usage: render.py OUTDIR    (run from the repo root; needs lua5.1 and Pillow)
"""

import json
import pathlib
import random
import subprocess
import sys

from PIL import Image

CELL, COLUMNS, ROWS = 1, 80, 8
PART = 226
LIT = 64

# Writes the message's frames, one line of cells each, "101" per cell. The loadout is no talent code, so it stays text
# and is as long as asked.
LUA = r"""
local ns = {}
for _, name in ipairs({ "util", "json", "codec", "packed" }) do
	assert(loadfile("Core/" .. name .. ".lua"))("SeramateSync", ns)
end
local id, level, size = tonumber(arg[1]), tonumber(arg[2]), tonumber(arg[3])
local message = ns.Packed.message("character", 1766600000, "Player-1403-0A1B2C3D", {
	-- Two bytes a letter, so a part boundary can fall inside one.
	name = "Кровавыйэльф", realm = "Blackmoore-Zerstörte Öde", level = level, loadout = '"\\\n' .. ("ж"):rep(size),
})
for _, bytes in ipairs(ns.Codec.frames(id, message)) do
	local line = {}
	for i, cell in ipairs(ns.Codec.cells(bytes)) do
		line[i] = table.concat({ ns.Codec.color(cell) })
	end
	print(table.concat(line))
end
"""


def encode(message_id, path, level, size):
    """The frames as cells, after writing the line the reader should print for them to path."""
    fields = {1: "Кровавыйэльф", 2: "Blackmoore-Zerstörte Öde", 4: level, 7: '"\\\n' + "ж" * size}
    expected = [1, 1766600000, "0000057B0A1B2C3D", fields]
    path.write_bytes(json.dumps(expected, ensure_ascii=False, separators=(",", ":")).encode())
    args = ["lua5.1", "-", str(message_id), str(level), str(size)]
    lines = subprocess.run(args, input=LUA, text=True, capture_output=True, check=True).stdout.split()
    return [[tuple(int(c) * LIT for c in line[i:i + 3]) for i in range(0, len(line), 3)] for line in lines]


def render(cells, corrupt=None):
    """The strip over noise standing in for the game world, which shows wherever no cell is drawn."""
    rng = random.Random(1)
    width, height = COLUMNS * CELL, ROWS * CELL
    image = Image.frombytes("RGB", (width, height), rng.randbytes(width * height * 3))
    if corrupt is not None:
        red, green, blue = cells[corrupt]
        cells = cells[:corrupt] + [(red, LIT - green, blue)] + cells[corrupt + 1:]
    for i, color in enumerate(cells):
        x, y = i % COLUMNS * CELL, i // COLUMNS * CELL
        image.paste(color, (x, y, x + CELL, y + CELL))
    return image


def bytes_of(cells):
    bits = "".join("1" if channel else "0" for cell in cells for channel in cell)
    return bytes(int(bits[i:i + 8], 2) for i in range(0, len(bits) - 7, 8))


def main():
    out = pathlib.Path(sys.argv[1])
    long = encode(65535, out / "long.json", 90, 250)
    short = encode(65535, out / "short.json", 80, 120)
    assert len(long) > len(short) > 1, "both messages need several parts, and different counts"

    # A part's last byte and the next one's first are of the same letter somewhere.
    payloads = [bytes_of(cells) for cells in long]
    assert any(part[10] & 0xC0 == 0x80 for part in payloads[1:]), "no part boundary falls inside a character"

    for i, cells in enumerate(long, 1):
        image = render(cells)
        image.save(out / f"long-{i}.png")
        # Brightness turned up: black becomes 90, lit 170. Both move, and the reader has to find them.
        image.point(lambda v: min(255, 90 + v * 80 // LIT)).save(out / f"shifted-{i}.png")
        # Gamma on top of that.
        image.point(lambda v: round(255 * ((60 + min(v, LIT) * 2) / 255) ** 2)).save(out / f"gamma-{i}.png")
    for i, cells in enumerate(short, 1):
        render(cells).save(out / f"short-{i}.png")
    render(long[0], corrupt=200).save(out / "corrupt.png")
    Image.new("RGB", (COLUMNS * CELL, ROWS * CELL)).save(out / "black.png")
    print(len(long), len(short))


main()
