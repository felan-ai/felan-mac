"""Draws the mock's dark and light desktop wallpapers into this folder."""
import pathlib

import numpy as np
from PIL import Image

here = pathlib.Path(__file__).resolve().parent


# Warped folds lit from the upper left, colored by a gradient of stops.
def wallpaper(stops, seed, name, contrast):
    width, height = 1800, 1080
    y, x = np.mgrid[0:height, 0:width].astype(np.float64)
    u, v = x / width, y / height
    rng = np.random.default_rng(seed)
    wx, wy = u * 1.5, v * 1.0
    for k in range(3):
        a = rng.uniform(0, 6.28, 4)
        wx, wy = (wx + .16 * np.sin(2.1 * wy * (k + 1) + a[0]) + .07 * np.cos(2.7 * wx + a[1]),
                  wy + .15 * np.cos(1.8 * wx * (k + 1) + a[2]) + .05 * np.sin(3.1 * wy + a[3]))
    h = np.sin(3.0 * (wx * .9 + wy * 1.25)) + .45 * np.sin(6.3 * (wx * .5 - wy * .9) + 1.2)
    gy, gx = np.gradient(h, 1 / height, 1 / width)
    light = (-gx * .55 - gy * .85) / np.sqrt(gx ** 2 + gy ** 2 + 14)
    t = np.clip(.5 + .22 * h / 1.3 + contrast * light + .12 * (v - .5), 0, 1)
    s = np.array([[p] + list(c) for p, c in stops], float)
    image = np.stack([np.interp(t, s[:, 0], s[:, i]) for i in (1, 2, 3)], -1)
    image += rng.normal(0, 1.1, (height, width, 1))
    Image.fromarray(np.clip(image, 0, 255).astype('uint8')).resize((1600, 960), Image.LANCZOS) \
        .save(here / name, quality=80, optimize=True, progressive=True)


wallpaper([(0, (4, 14, 18)), (.3, (8, 38, 42)), (.5, (16, 74, 66)), (.68, (44, 122, 96)), (.85, (132, 178, 132)), (1, (226, 222, 170))], 7, 'wall-dark.jpg', .26)
wallpaper([(0, (58, 112, 124)), (.3, (112, 164, 164)), (.5, (164, 202, 190)), (.7, (208, 226, 206)), (.88, (240, 238, 214)), (1, (255, 250, 236))], 7, 'wall-light.jpg', .26)
