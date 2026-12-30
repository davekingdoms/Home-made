"""Writes the walk of a pet for the house of the hub, one WebP for each coat.

Usage, from the root of the repository:

    python3 tools/animali/sprite.py VIDEO START COUNT OUT

VIDEO is a clip drawn by a video generator from the prompt of the project
(docs/spec/animali.md, section 3): the animal walks in place, seen from its
left side and facing right, on a flat green background. START is the first
frame of a walk cycle, from 0, and COUNT how many frames it lasts: the frame
after the last one must look like the first. OUT is the beginning of the
names of the images, for example app/assets/pets/labrador: the script adds
"_yellow_walk.webp" and the other coats.

It needs ffmpeg. The script cuts the animal out of the green (alpha from how
green a pixel is, then the green taken out of the edges), crops every frame
to the same box, with the feet on its bottom edge, gives each coat its
colours and scales the frames down to FRAME_HEIGHT pixels. The frames are in
COLUMNS columns, in the order of the walk: the app reads them with the
geometry of `PetSprite` (app/lib/design/pet_sprite.dart).
"""
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

COLUMNS = 8

# Height of a frame in the app image: the dog of the hub is up to about 40 dp
# tall on a tablet, so 120 px are enough at 3x.
FRAME_HEIGHT = 120

# How green a pixel must be (green minus red: a coat always has more red) to
# start becoming transparent, and over how much it fades out.
KEY_START = 4
KEY_RANGE = 60

# Room left around the animal, in pixels of the video.
MARGIN = 5

LUMA = np.array([0.299, 0.587, 0.114])

# The base colour of the yellow coat: the one of the video is brought here.
YELLOW = np.array([240, 206, 134.0])

# The dark coats give each tone of the coat in the video its own, by
# luminance: far legs, shadows, base, lights.
TONES = [95, 135, 150, 165, 183, 196, 225]

# For each dark coat its colours at TONES, then how nose, eye and claws are
# shaded: how much of them is kept and the colour they get for the rest.
DARK_COATS = {
    "black": (
        ["17171A", "1D1D21", "25262B", "2B2C32", "33343B", "474952", "5E616C"],
        (0.75, "000000"),
    ),
    "chocolate": (
        ["2E1A12", "40251A", "4E2E20", "5A3626", "68402D", "7F5540", "976B53"],
        (0.55, "3A221A"),
    ),
}

# Between these luminances a pixel goes from detail (nose, eye) to coat.
COAT_START = 75
COAT_RANGE = 35


def rgb_of(code):
    return np.array([int(code[i : i + 2], 16) for i in (0, 2, 4)], float)


def read_frames(video, start, count):
    with tempfile.TemporaryDirectory() as folder:
        last = start + count - 1
        subprocess.run(
            [
                *("ffmpeg", "-v", "error", "-i", str(video)),
                *("-vf", f"select=between(n\\,{start}\\,{last})"),
                *("-fps_mode", "passthrough", f"{folder}/%04d.png"),
            ],
            check=True,
        )
        files = sorted(Path(folder).glob("*.png"))
        if len(files) != count:
            sys.exit(f"{len(files)} frames instead of {count}")
        return [np.asarray(Image.open(f).convert("RGB"), float) for f in files]


def cut_out(rgb):
    """The animal as RGBA floats, without the green background."""
    green = rgb[2:12, 2:12].reshape(-1, 3).mean(0)
    alpha = np.clip(1 - (rgb[..., 1] - rgb[..., 0] - KEY_START) / KEY_RANGE, 0, 1)
    alpha[alpha < 0.15] = 0
    a = alpha[..., None]
    # The edges are mixed with the background: it is taken out of them.
    out = np.where(a > 0, (rgb - (1 - a) * green) / np.maximum(a, 0.15), rgb)
    limit = np.maximum(0.86 * out[..., 0], out[..., 2])
    edge = alpha < 1
    out[..., 1] = np.where(edge, np.minimum(out[..., 1], limit), out[..., 1])
    return np.dstack([out.clip(0, 255), alpha * 255])


def yellow_coat(frames):
    solid = np.concatenate([f[..., :3][f[..., 3] > 250] for f in frames])
    gain = YELLOW / np.median(solid, axis=0)
    return lambda rgb: rgb * gain


def dark_coat(tones, details):
    colours = np.array([rgb_of(code) for code in tones])
    kept, shade = details

    def recolour(rgb):
        lum = rgb @ LUMA
        coat = np.stack([np.interp(lum, TONES, c) for c in colours.T], -1)
        detail = rgb * kept + rgb_of(shade) * (1 - kept)
        weight = np.clip((lum - COAT_START) / COAT_RANGE, 0, 1)[..., None]
        return coat * weight + detail * (1 - weight)

    return recolour


def write(frames, recolour, path):
    height, width = frames[0].shape[:2]
    frame_w = round(width * FRAME_HEIGHT / height)
    rows = -(-len(frames) // COLUMNS)
    out = Image.new("RGBA", (frame_w * COLUMNS, FRAME_HEIGHT * rows))
    for index, frame in enumerate(frames):
        pixels = frame.copy()
        pixels[..., :3] = recolour(pixels[..., :3]).clip(0, 255)
        image = Image.fromarray(pixels.round().astype(np.uint8), "RGBA")
        image = image.convert("RGBa").resize(
            (frame_w, FRAME_HEIGHT), Image.Resampling.LANCZOS
        )
        row, col = divmod(index, COLUMNS)
        out.paste(image.convert("RGBA"), (col * frame_w, row * FRAME_HEIGHT))
    out.save(path, "WEBP", quality=80, alpha_quality=90, method=6)
    print(f"{path}: {len(frames)} frames of {frame_w} x {FRAME_HEIGHT} px")


def main(video, start, count, out):
    frames = [cut_out(rgb) for rgb in read_frames(video, start, count)]
    # One box for every frame, so that the animal does not jump between them.
    solid = np.any([frame[..., 3] > 128 for frame in frames], axis=0)
    ys, xs = np.where(solid.any(1))[0], np.where(solid.any(0))[0]
    left, right = max(0, xs[0] - MARGIN), xs[-1] + MARGIN + 1
    top, bottom = max(0, ys[0] - MARGIN), ys[-1] + 1
    frames = [frame[top:bottom, left:right] for frame in frames]
    print(f"the animal in the video: {bottom - top} px tall")
    write(frames, yellow_coat(frames), f"{out}_yellow_walk.webp")
    for name, (tones, details) in DARK_COATS.items():
        write(frames, dark_coat(tones, details), f"{out}_{name}_walk.webp")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    main(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4])
