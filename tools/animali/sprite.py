"""Writes a pose of a pet for the house of the hub, one WebP for each coat.

Usage, from the root of the repository:

    python3 tools/animali/sprite.py VIDEO FRAMES OUT
        [--pose NAME] [--height PIXELS] [--toy]

VIDEO is a clip drawn by a video generator from the prompt of the project
(docs/spec/animali.md, section 3): the animal walks in place, or sleeps, seen
from its left side and facing right, on a flat green background. FRAMES are
the frames of one cycle, from 0, in the order of the motion, for
example 56-81: the frame after the last one must look like the first. A
frame that the video skips or repeats is taken from another cycle, for
example 133-147,84,148. OUT is the beginning of the names of the images, for
example app/assets/pets/labrador: the script adds "_yellow_walk.webp" and
the other coats, with the name of --pose in place of "walk". With --toy the
animal has a white soft toy in its mouth, which keeps its own colours in
every coat.

It needs ffmpeg. The script cuts the animal out of the green (alpha from how
green a pixel is, then the green taken out of the edges), crops every frame
to the same box, with the feet on its bottom edge, gives each coat its
colours and scales the frames down to --height pixels. The frames are in
COLUMNS columns, in the order of the motion: the app reads them with the
geometry of `PetSprite` (app/lib/design/pet_sprite.dart).
"""
import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

COLUMNS = 8

# Height of a frame in the app image, without --height: the walking dog of the hub is up to about 40 dp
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

# The toy is whiter than any coat (red minus blue) and light; its pixels are
# within TOY_RADIUS of its middle, its edges and feet within TOY_EDGE of them.
TOY_WARMTH = 25
TOY_LIGHT = 150
TOY_RADIUS = 80
TOY_EDGE = 13

# Between these luminances a pixel goes from detail (nose, eye) to coat.
COAT_START = 75
COAT_RANGE = 35


def rgb_of(code):
    return np.array([int(code[i : i + 2], 16) for i in (0, 2, 4)], float)


def frame_numbers(text):
    numbers = []
    for part in text.split(","):
        first, _, last = part.partition("-")
        numbers += range(int(first), int(last or first) + 1)
    return numbers


def read_frames(video, numbers):
    with tempfile.TemporaryDirectory() as folder:
        wanted = "+".join(f"eq(n\\,{n})" for n in sorted(set(numbers)))
        subprocess.run(
            [
                *("ffmpeg", "-v", "error", "-i", str(video)),
                *("-vf", f"select={wanted}", "-fps_mode", "passthrough"),
                f"{folder}/%04d.png",
            ],
            check=True,
        )
        files = sorted(Path(folder).glob("*.png"))
        if len(files) != len(set(numbers)):
            sys.exit(f"{len(files)} frames instead of {len(set(numbers))}")
        images = {
            n: np.asarray(Image.open(f).convert("RGB"), float)
            for n, f in zip(sorted(set(numbers)), files)
        }
        return [images[n] for n in numbers]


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


def hull(points):
    """The convex hull of the points, as a list of corners."""
    points = sorted(set(map(tuple, points.tolist())))

    def half(points):
        side = []
        for x, y in points:
            while len(side) > 1:
                (ax, ay), (bx, by) = side[-2:]
                if (bx - ax) * (y - ay) - (by - ay) * (x - ax) > 0:
                    break
                side.pop()
            side.append((x, y))
        return side[:-1]

    return half(points) + half(points[::-1])


def toy_mask(frame):
    """Where the toy is, from 0 to 1: its white, what is inside it (eyes,
    beak, spots) and the dark feet just under it."""
    rgb, solid = frame[..., :3], frame[..., 3] > 250
    warm = rgb[..., 0] - rgb[..., 2]
    ys, xs = np.where(solid & (warm < TOY_WARMTH) & (rgb @ LUMA > TOY_LIGHT))
    near = np.hypot(xs - np.median(xs), ys - np.median(ys)) < TOY_RADIUS
    points = np.stack([xs[near], ys[near]], 1)
    image = Image.new("L", rgb.shape[1::-1])
    ImageDraw.Draw(image).polygon(hull(points), fill=255)
    inside = np.asarray(image) > 0
    grown = np.asarray(image.filter(ImageFilter.MaxFilter(2 * TOY_EDGE + 1))) > 0
    middle = np.median(points[:, 1])
    low = np.arange(rgb.shape[0])[:, None] > middle
    around = grown & (warm < TOY_WARMTH * 2) & (low | (rgb @ LUMA > TOY_LIGHT))
    return (inside | around).astype(float)[..., None]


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


def write(frames, toys, recolour, frame_h, path):
    height, width = frames[0].shape[:2]
    frame_w = round(width * frame_h / height)
    rows = -(-len(frames) // COLUMNS)
    out = Image.new("RGBA", (frame_w * COLUMNS, frame_h * rows))
    for index, (frame, toy) in enumerate(zip(frames, toys)):
        pixels = frame.copy()
        coat = recolour(pixels[..., :3]).clip(0, 255)
        pixels[..., :3] = pixels[..., :3] * toy + coat * (1 - toy)
        image = Image.fromarray(pixels.round().astype(np.uint8), "RGBA")
        image = image.convert("RGBa").resize(
            (frame_w, frame_h), Image.Resampling.LANCZOS
        )
        row, col = divmod(index, COLUMNS)
        out.paste(image.convert("RGBA"), (col * frame_w, row * frame_h))
    out.save(path, "WEBP", quality=80, alpha_quality=90, method=6)
    print(f"{path}: {len(frames)} frames of {frame_w} x {frame_h} px")


def main(options):
    numbers = frame_numbers(options.frames)
    frames = [cut_out(rgb) for rgb in read_frames(options.video, numbers)]
    # One box for every frame, so that the animal does not jump between them.
    solid = np.any([frame[..., 3] > 128 for frame in frames], axis=0)
    ys, xs = np.where(solid.any(1))[0], np.where(solid.any(0))[0]
    left, right = max(0, xs[0] - MARGIN), xs[-1] + MARGIN + 1
    top, bottom = max(0, ys[0] - MARGIN), ys[-1] + 1
    frames = [frame[top:bottom, left:right] for frame in frames]
    print(f"the animal in the video: {bottom - top} px tall")
    toys = [toy_mask(frame) if options.toy else 0 for frame in frames]
    coats = {"yellow": yellow_coat(frames)}
    for name, (tones, details) in DARK_COATS.items():
        coats[name] = dark_coat(tones, details)
    for name, recolour in coats.items():
        path = f"{options.out}_{name}_{options.pose}.webp"
        write(frames, toys, recolour, options.height, path)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    for name in ("video", "frames", "out"):
        parser.add_argument(name)
    parser.add_argument("--pose", default="walk")
    parser.add_argument("--height", type=int, default=FRAME_HEIGHT)
    parser.add_argument("--toy", action="store_true")
    main(parser.parse_args())
