#!/usr/bin/env python3
"""画软件图标，存成 Resources/icon.png。成品已在仓库里，只有想改图标时才需要运行。

需要：pip install numpy scipy pillow
"""
import pathlib
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates

SIZE, SCALE = 1024, 2                       # 成品边长；先放大两倍画再缩小
N = SIZE * SCALE
UNIT = N / 824                              # 坐标沿用 1024 画布里 824 的底板：100 到 924
ys, xs = np.mgrid[0:N, 0:N].astype(np.float32)
X, Y = (xs + .5) / UNIT + 100, (ys + .5) / UNIT + 100
LIGHT = np.array([-.42, -.91], np.float32)  # 光从左上来


def color(h): return np.array([h >> 16 & 255, h >> 8 & 255, h & 255], np.float32) / 255
def blur(a, sigma): return gaussian_filter(a, sigma * UNIT, mode="nearest", truncate=3)


# 形状都用带符号距离表示，里面为负。
def pill(cx, cy, w, h):
    qx, qy = np.abs(X - cx), np.abs(Y - cy) - (h - w) / 2
    return np.hypot(qx, np.maximum(qy, 0)) - w / 2


def play(cx, cy, size, r):
    q = size - r
    pts = [(cx + q, cy), (cx - q * .52, cy + q * .88), (cx - q * .52, cy - q * .88)]
    dist, sign = np.full(X.shape, 1e9, np.float32), np.ones(X.shape, np.float32)
    for (ax, ay), (bx, by) in zip(pts, pts[-1:] + pts[:-1]):
        ex, ey, wx, wy = bx - ax, by - ay, X - ax, Y - ay
        t = np.clip((wx * ex + wy * ey) / (ex * ex + ey * ey), 0, 1)
        dist = np.minimum(dist, (wx - ex * t) ** 2 + (wy - ey * t) ** 2)
        a, b, c = Y >= ay, Y < by, ex * wy > ey * wx
        sign = np.where((a & b & c) | (~a & ~b & ~c), -sign, sign)
    return sign * np.sqrt(dist) - r


def smile(cx, cy, r, tip, w):
    angle, ex, ey = np.arctan2(Y - cy, X - cx), r * np.cos(tip), cy + r * np.sin(tip)
    ends = np.minimum(np.hypot(X - cx - ex, Y - ey), np.hypot(X - cx + ex, Y - ey))
    return np.where((angle > tip) & (angle < np.pi - tip), np.abs(np.hypot(X - cx, Y - cy) - r), ends) - w / 2


def glass(image, shape, top, bottom, opacity=(1, .9), shade=(0xA8201C, .24, 10, 26), bevel=34, bend=26, rim=2.4):
    """放一块玻璃：背后的颜色被边缘折弯着透上来，边上有一条细亮线，影子带着底色。"""
    mask = np.clip(.5 - shape * UNIT, 0, 1)
    tone, strength, drop, spread = shade
    shadow = np.roll(blur(mask, spread), int(drop * UNIT), 0)[..., None] * strength
    ground = image * (1 - shadow) + color(tone) * shadow

    gy, gx = np.gradient(gaussian_filter(shape, 1.2 * UNIT))
    normal = np.stack([gx, gy], -1)
    normal /= np.maximum(np.linalg.norm(normal, axis=-1, keepdims=True), 1e-6)
    depth, facing = np.maximum(-shape, 0), normal @ LIGHT
    edge = np.clip(1 - depth / bevel, 0, 1)

    shift = (bend * edge ** 2.2)[..., None] * normal * UNIT
    at = [ys - shift[..., 1], xs - shift[..., 0]]
    behind = np.stack([map_coordinates(blur(image[..., i], 16), at, order=1, mode="nearest") for i in range(3)], -1)

    rows = Y[mask.max(1) > 0, 0]
    t = np.clip((Y - rows[0]) / (rows[-1] - rows[0]), 0, 1)[..., None]
    alpha = opacity[0] * (1 - t) + opacity[1] * t
    out = behind * (1 - alpha) + (color(top) * (1 - t) + color(bottom) * t) * alpha
    out += (1 - out) * (.32 * edge ** 2.6 * np.clip(.4 + .6 * facing, 0, 1))[..., None]
    s = np.clip((rim + 1.2 - depth) / (rim * .6 + 1.2), 0, 1)
    line = s * s * (3 - 2 * s) * (.2 + .7 * np.abs(facing) ** 1.6) * np.where(facing > 0, 1, .8)
    out += (1 - out) * line[..., None]
    return ground * (1 - mask[..., None]) + np.clip(out, 0, 1) * mask[..., None]


# 底色：左上明黄，经过橙，到右下珊瑚粉。在线性光里混合，中间不发灰。
dx, dy = np.cos(np.deg2rad(68)), np.sin(np.deg2rad(68))
t = np.clip(((X - 512) * dx + (Y - 512) * dy) / (412 * (dx + dy)) * .5 + .5, 0, 1)
stops = np.array([color(c) ** 2.2 for c in (0xFFD23A, 0xFF8E2B, 0xFF3F6E)])
image = np.stack([np.interp(t, (0, .5, 1), stops[:, i]) for i in range(3)], -1).astype(np.float32) ** (1 / 2.2)

# 一只眼睛是播放键的笑脸。越靠近粉色的一角，白色下端越偏粉。
for part, bottom in ((pill(346, 396, 90, 208), 0xFFF6EA), (play(602, 396, 121, 41), 0xFFF1EA), (smile(512, 492, 214, .64, 90), 0xFFE9E4)):
    image = glass(image, part, 0xFFFFFF, bottom)

image += np.random.default_rng(1).uniform(-.5, .5, image.shape) / 255   # 防止渐变出现色带
image = np.clip(image, 0, 1).reshape(SIZE, SCALE, SIZE, SCALE, 3).mean((1, 3))
out = pathlib.Path(__file__).resolve().parent.parent / "Resources/icon.png"
Image.fromarray((image * 255 + .5).astype(np.uint8)).save(out, optimize=True)
print(out.name, out.stat().st_size // 1024, "KB")
