#!/usr/bin/env python3
"""
为 TermLens 生成扁平化应用图标。

设计理念：
- 单色深底（品牌 ink #202729），无边框无渐变
- 中心一个扁平放大镜（强调色 teal #278C80），纯色填充，无 3D 高光
- 镜片下方露出两到三行简化文本线条（白色，象征"被解释的词"）
- 完全无阴影、无渐变、无拟物细节，符合"更扁平更简单"的要求

输出 macOS iconset 标准的全部尺寸 + 一个 icns。
"""

import math
import os
import sys

from PIL import Image, ImageDraw

# 品牌色（与 Theme.swift 对齐）
INK = (32, 39, 41, 255)          # #202729
TEAL = (39, 140, 128, 255)       # #278C80
TEAL_SOFT = (220, 239, 235, 255) # #DCEFEB
WHITE = (255, 255, 255, 255)
WHITE_60 = (255, 255, 255, 153)  # 60% 不透明度

OUTPUT_DIR = sys.argv[1] if len(sys.argv) > 1 else "AppBundle/AppIcon.iconset"


def render(size: int) -> Image.Image:
    """在 size×size 画布上绘制扁平图标。所有比例按 size 缩放。"""
    img = Image.new("RGBA", (size, size), INK)
    draw = ImageDraw.Draw(img)

    cx, cy = size / 2, size / 2

    # === 文本线条（先画，让放大镜叠在上面）===
    # 三条横线，居中偏左，模拟"段落里的词"。
    line_thickness = max(2, int(size * 0.035))
    line_length = size * 0.34
    lines_y = [cy - size * 0.08, cy + size * 0.0, cy + size * 0.08]
    lines_x_start = cx - size * 0.28
    for i, y in enumerate(lines_y):
        # 中间那条线短一点，留给放大镜覆盖的位置一种"被聚焦"的感觉
        length = line_length if i != 1 else line_length * 0.55
        # 第一条颜色更亮（被聚焦的词），其余偏淡
        color = WHITE if i == 1 else WHITE_60
        draw.rounded_rectangle(
            (lines_x_start, y - line_thickness / 2,
             lines_x_start + length, y + line_thickness / 2),
            radius=line_thickness / 2,
            fill=color,
        )

    # === 放大镜 ===
    # 镜片圆心偏右上，手柄指向左下。
    lens_cx = cx + size * 0.10
    lens_cy = cy - size * 0.10
    lens_radius = size * 0.26
    ring_thickness = max(3, int(size * 0.055))

    # 手柄：从镜片边缘向外延伸，方向左下 45°。
    handle_angle = math.radians(45 + 180)  # 指向左下
    handle_start = lens_radius - ring_thickness * 0.3
    handle_end = lens_radius + size * 0.16
    hx1 = lens_cx + math.cos(handle_angle) * handle_start
    hy1 = lens_cy + math.sin(handle_angle) * handle_start
    hx2 = lens_cx + math.cos(handle_angle) * handle_end
    hy2 = lens_cy + math.sin(handle_angle) * handle_end
    draw.line(
        [(hx1, hy1), (hx2, hy2)],
        fill=TEAL,
        width=max(4, int(size * 0.08)),
        joint="curve",
    )
    # 手柄端点圆头：用一个圆覆盖端点，避免方头。
    cap_r = max(2, int(size * 0.04))
    draw.ellipse(
        (hx2 - cap_r, hy2 - cap_r, hx2 + cap_r, hy2 + cap_r),
        fill=TEAL,
    )

    # 镜片外环（实心圆减去内圆 = 环）。
    outer = (lens_cx - lens_radius, lens_cy - lens_radius,
             lens_cx + lens_radius, lens_cy + lens_radius)
    inner_r = lens_radius - ring_thickness
    inner = (lens_cx - inner_r, lens_cy - inner_r,
             lens_cx + inner_r, lens_cy + inner_r)
    draw.ellipse(outer, fill=TEAL)
    draw.ellipse(inner, fill=INK)

    # 镜片内壁一圈极淡的强调色，让"镜中区域"有存在感但不抢戏。
    inner_glow_r = inner_r - max(1, int(size * 0.012))
    if inner_glow_r > 0:
        draw.ellipse(
            (lens_cx - inner_glow_r, lens_cy - inner_glow_r,
             lens_cx + inner_glow_r, lens_cy + inner_glow_r),
            outline=TEAL_SOFT,
            width=max(1, int(size * 0.012)),
        )

    return img


SIZES = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]


def main():
    os.makedirs(OUTPUT_DIR, exist_ok=True)
    for name, size in SIZES:
        img = render(size)
        img.save(os.path.join(OUTPUT_DIR, name), "PNG")
        print(f"  {name} ({size}×{size})")
    print(f"Done → {OUTPUT_DIR}")


if __name__ == "__main__":
    main()
