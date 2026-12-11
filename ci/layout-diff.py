#!/usr/bin/env python3
"""Pairwise pixel diff over a set of layout captures.

Tool: Python 3 with Pillow, no other dependency. Threshold: a pixel counts as differing when any of its R, G, B
channels differs by more than 8 out of 255 from the same pixel in the other file, which ignores rounding noise in
antialiasing and gradients while still catching a moved edge. The fraction is differing pixels over total pixels.

Usage: python3 ci/layout-diff.py <directory-of-pngs> [--threshold 8] [--flag 1.0]
Prints every pair sorted by fraction, then the pairs under the flag fraction and the identical pairs.
"""
import itertools
import sys
from pathlib import Path

from PIL import Image, ImageChops


def load(path):
    im = Image.open(path).convert("RGB")
    return im


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    folder = Path(argv[1])
    threshold = 8
    flag = 1.0
    args = argv[2:]
    while args:
        key = args.pop(0)
        if key == "--threshold":
            threshold = int(args.pop(0))
        elif key == "--flag":
            flag = float(args.pop(0))
    files = sorted(folder.glob("*.png"))
    if len(files) < 2:
        print(f"only {len(files)} png file(s) in {folder}, nothing to compare")
        return 1
    print(f"tool: python3 + Pillow, channel threshold {threshold}/255, flag under {flag}% of the frame")
    print(f"files: {len(files)}")
    images = {f.name: load(f) for f in files}
    pairs = []
    for a, b in itertools.combinations(files, 2):
        ia, ib = images[a.name], images[b.name]
        if ia.size != ib.size:
            pairs.append((100.0, a.name, b.name, "different sizes", ia.size, ib.size))
            continue
        diff = ImageChops.difference(ia, ib)
        # count pixels whose worst channel exceeds the threshold
        bands = diff.split()
        worst = bands[0]
        for band in bands[1:]:
            worst = ImageChops.lighter(worst, band)
        hist = worst.histogram()
        total = ia.size[0] * ia.size[1]
        differing = sum(hist[threshold + 1:])
        pairs.append((100.0 * differing / total, a.name, b.name, differing, total, 0))
    pairs.sort(key=lambda p: p[0])
    for pct, a, b, differing, total, _ in pairs:
        if isinstance(differing, str):
            print(f"  {a} vs {b}: {differing} ({total} vs {_})")
        else:
            print(f"  {pct:6.2f} %  {a} vs {b}  ({differing} of {total} pixels)")
    under = [p for p in pairs if isinstance(p[3], int) and p[0] < flag]
    print(f"pairs under {flag}%: {len(under)}")
    for pct, a, b, _, _, _ in under:
        print(f"  near-duplicate: {a} vs {b} at {pct:.2f} %")
    zero = [p for p in pairs if isinstance(p[3], int) and p[3] == 0]
    print(f"identical pairs: {len(zero)}")
    for _, a, b, _, _, _ in zero:
        print(f"  identical: {a} vs {b}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
