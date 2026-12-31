#!/usr/bin/env python3
"""Bakes assets/noise/space_noise.png: four tileable noise fields the map shaders read instead of
working noise out for every pixel (needs numpy and Pillow; run from the project folder).
R: clouds, G: other clouds, B: finer grain, A: broad light and shade. Each averages 0.5."""
import numpy as np
from PIL import Image

SIZE = 512


def layer(cells: int, rng: np.random.Generator) -> np.ndarray:
    angle = rng.random((cells, cells)) * 2 * np.pi
    gx, gy = np.cos(angle), np.sin(angle)
    at = np.arange(SIZE) * cells / SIZE
    x, y = np.meshgrid(at, at)
    xi, yi = x.astype(int), y.astype(int)
    xf, yf = x - xi, y - yi

    def corner(dx: int, dy: int) -> np.ndarray:
        ix, iy = (xi + dx) % cells, (yi + dy) % cells
        return gx[iy, ix] * (xf - dx) + gy[iy, ix] * (yf - dy)

    u = xf ** 3 * (xf * (xf * 6 - 15) + 10)
    v = yf ** 3 * (yf * (yf * 6 - 15) + 10)
    top = corner(0, 0) * (1 - u) + corner(1, 0) * u
    low = corner(0, 1) * (1 - u) + corner(1, 1) * u
    return top * (1 - v) + low * v


def clouds(cells: int, octaves: int, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    out = sum(layer(cells * 2 ** i, rng) * 0.5 ** i for i in range(octaves))
    out = (out - out.mean()) / out.std()
    return np.clip(0.5 + out * 0.17, 0.01, 1.0)


fields = [clouds(12, 5, 1), clouds(9, 5, 2), clouds(28, 4, 3), clouds(4, 3, 4)]
image = (np.stack(fields, axis=-1) * 255).round().astype(np.uint8)
Image.fromarray(image, "RGBA").save("assets/noise/space_noise.png", optimize=True)
