"""Writes the walk of a pet for the house of the hub as one WebP image.

Usage, from the root of the repository:

    python3 tools/animali/sprite.py SHEET OUT

SHEET is the sprite sheet drawn by an image generator from the prompt of the
project (docs/spec/animali.md, section 3): 12 frames of one walk cycle, in 4
columns and 3 rows, the animal seen from its left side and facing right, on a
flat pure blue background (#0000FF), every frame with the animal at the same
place. OUT is the image of the app, for example
app/assets/pets/labrador_yellow_walk.webp.

The script cuts the animal out of the blue (alpha from how blue a pixel is,
then the blue taken out of the edges), crops every frame to the same box,
with the feet on its bottom edge, and scales the frames down to FRAME_HEIGHT
pixels. The frames stay in 4 columns and 3 rows, in the order of the walk:
the app reads them with the geometry of `PetSprite`
(app/lib/design/pet_sprite.dart).
"""
import sys

import numpy as np
from PIL import Image

COLUMNS = 4
ROWS = 3

# Height of a frame in the app image: the dog of the hub is up to about 40 dp
# tall on a tablet, so 120 px are enough at 3x.
FRAME_HEIGHT = 120

# How blue a pixel must be (blue minus the larger of red and green) to start
# becoming transparent, and over how much it fades out.
KEY_START = 60
KEY_RANGE = 120

# Room left around the animal, in pixels of the sheet.
MARGIN = 6


def cut_out(rgb):
    """The animal as RGBA, without the blue background."""
    rgb = rgb.astype(np.int16)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    key = b - np.maximum(r, g)
    alpha = np.clip(1 - (key - KEY_START) / KEY_RANGE, 0, 1)
    # The blue light on the edges becomes grey.
    b = np.minimum(b, np.maximum(r, g))
    out = np.stack([r, g, b, (alpha * 255).round()], axis=-1)
    return out.clip(0, 255).astype(np.uint8)


def main(sheet_path, out_path):
    sheet = cut_out(np.asarray(Image.open(sheet_path).convert("RGB")))
    height, width = sheet.shape[:2]
    cell_w, cell_h = width // COLUMNS, height // ROWS
    cells = [
        sheet[row * cell_h : (row + 1) * cell_h, col * cell_w : (col + 1) * cell_w]
        for row in range(ROWS)
        for col in range(COLUMNS)
    ]
    # One box for every frame, so that the animal does not jump between them.
    left, top, right, bottom = cell_w, cell_h, 0, 0
    for cell in cells:
        ys, xs = np.where(cell[..., 3] > 128)
        left, right = min(left, xs.min()), max(right, xs.max())
        top, bottom = min(top, ys.min()), max(bottom, ys.max())
    left, top = max(0, left - MARGIN), max(0, top - MARGIN)
    right, bottom = min(cell_w, right + MARGIN + 1), bottom + 1
    scale = FRAME_HEIGHT / (bottom - top)
    frame_w = round((right - left) * scale)
    out = Image.new("RGBA", (frame_w * COLUMNS, FRAME_HEIGHT * ROWS))
    for index, cell in enumerate(cells):
        frame = Image.fromarray(cell[top:bottom, left:right], "RGBA")
        frame = frame.convert("RGBa").resize(
            (frame_w, FRAME_HEIGHT), Image.Resampling.LANCZOS
        )
        row, col = divmod(index, COLUMNS)
        out.paste(frame.convert("RGBA"), (col * frame_w, row * FRAME_HEIGHT))
    out.save(out_path, "WEBP", quality=90, alpha_quality=100, method=6)
    print(f"{out_path}: frames of {frame_w} x {FRAME_HEIGHT} px")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
