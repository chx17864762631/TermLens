#!/usr/bin/env python3
"""
为 TermLens 生成扁平化 + macOS squircle 圆角矩形应用图标。

关键修正：上一版把图标画满整个正方形画布，系统 mask 出圆角后边缘被切，
显得很丑。本版严格遵循 macOS Big Sur+ 图标规范：
  - 1024×1024 画布
  - 内容区 938×938 居中（每边 ~43px margin）
  - 内容区是 superellipse（连续曲率圆角，俗称 squircle），不是普通圆角矩形
  - 背景色直接填充 squircle，系统不再二次裁切，边缘完美贴合

设计：
  - 深色 squircle 底（品牌 ink #202729）
  - 中心偏上一个扁平青绿色（#278C80）放大镜，纯色填充无渐变
  - 镜片下方是简化的"文本段落"隐喻：几条横线 + 一条高亮线代表"被选中解释的词"
"""

import math
import os
import sys

from PIL import Image, ImageDraw

# 品牌色（与 Theme.swift 对齐）
INK = (32, 39, 41, 255)          # #202729 背景
INK_LIGHT = (54, 64, 67, 255)    # 略亮的墨色，给 squircle 一点点立体层次但不破坏扁平
TEAL = (39, 140, 128, 255)       # #278C80 强调色
TEAL_SOFT = (220, 239, 235, 255) # #DCEFEB 镜片内壁淡光
WHITE = (255, 255, 255, 255)
WHITE_70 = (255, 255, 255, 178)  # 70% 不透明
WHITE_40 = (255, 255, 255, 102)  # 40% 不透明

OUTPUT_DIR = sys.argv[1] if len(sys.argv) > 1 else "AppBundle/AppIcon.iconset"


def squircle_path(size: float, n: float = 5.0) -> list[tuple[float, float]]:
    """
    生成圆心在 (size/2, size/2)、半边长 size/2 的 superellipse 路径点。
    n≈5 近似 Apple 的连续曲率圆角（普通圆角矩形 n=2）。
    返回顺序点列表，可让 ImageDraw.polygon / line 绘制。
    """
    cx = cy = size / 2
    r = size / 2
    points = []
    steps = 360
    for i in range(steps + 1):
        t = 2 * math.pi * i / steps
        # superellipse 参数方程：x = a·|cos t|^(2/n)·sgn(cos t)
        cos_t = math.cos(t)
        sin_t = math.sin(t)
        x = cx + r * math.copysign(abs(cos_t) ** (2.0 / n), cos_t)
        y = cy + r * math.copysign(abs(sin_t) ** (2.0 / n), sin_t)
        points.append((x, y))
    return points


def render(canvas_size: int) -> Image.Image:
    """
    在 canvas_size×canvas_size 画布上绘制图标。
    所有比例相对 content area（= canvas * 0.916）缩放，确保各尺寸视觉一致。
    """
    img = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    # macOS 图标几何：内容区占画布 91.6%，居中。
    content_ratio = 0.916
    content = canvas_size * content_ratio
    margin = (canvas_size - content) / 2

    # 1. 绘制 squircle 背景。
    squircle = squircle_path(content, n=5.0)
    # 先把所有点偏移到画布坐标（squircle_path 返回的是 0..content 坐标）。
    offset_points = [(x + margin, y + margin) for x, y in squircle]
    draw.polygon(offset_points, fill=INK)

    # 2. 在 squircle 内绘制主视觉。所有坐标相对 content area 的中心。
    cx = canvas_size / 2
    cy = canvas_size / 2
    s = content  # 用 content 长度作为缩放基准

    # --- 文本段落隐喻：放大镜下方的横线 ---
    # 三条横线，代表一段文字；中间一条高亮（被聚焦的词）。
    line_thick = max(2, int(s * 0.030))
    line_group_w = s * 0.30
    line_block_y = cy + s * 0.16  # 段落整体偏下
    line_spacing = s * 0.065
    lines_x = cx - s * 0.18

    for i in range(3):
        y = line_block_y + i * line_spacing
        # 第一条最长，第二条最短（高亮且短，象征一个词），第三条中等。
        if i == 0:
            length = line_group_w
            color = WHITE_40
        elif i == 1:
            length = line_group_w * 0.42
            color = TEAL_SOFT  # 高亮"被选中的词"，用强调色浅调
        else:
            length = line_group_w * 0.78
            color = WHITE_40
        draw.rounded_rectangle(
            (lines_x, y - line_thick / 2, lines_x + length, y + line_thick / 2),
            radius=line_thick / 2,
            fill=color,
        )

    # --- 放大镜 ---
    # 镜片圆心略偏左上，手柄指向右下（指向那段文字）。
    lens_cx = cx - s * 0.04
    lens_cy = cy - s * 0.14
    lens_radius = s * 0.24
    ring_thick = max(3, int(s * 0.052))

    # 手柄：从镜片右下边缘向外延伸。
    handle_angle = math.radians(45)  # 右下 45°
    handle_start_dist = lens_radius - ring_thick * 0.2
    handle_end_dist = lens_radius + s * 0.14
    hx1 = lens_cx + math.cos(handle_angle) * handle_start_dist
    hy1 = lens_cy + math.sin(handle_angle) * handle_start_dist
    hx2 = lens_cx + math.cos(handle_angle) * handle_end_dist
    hy2 = lens_cy + math.sin(handle_angle) * handle_end_dist
    handle_width = max(4, int(s * 0.075))
    draw.line([(hx1, hy1), (hx2, hy2)], fill=TEAL, width=handle_width, joint="curve")
    # 手柄端点圆头。
    cap_r = handle_width / 2 + 0.5
    draw.ellipse((hx2 - cap_r, hy2 - cap_r, hx2 + cap_r, hy2 + cap_r), fill=TEAL)

    # 镜片外环：实心圆减内圆。
    outer = (lens_cx - lens_radius, lens_cy - lens_radius,
             lens_cx + lens_radius, lens_cy + lens_radius)
    inner_r = lens_radius - ring_thick
    inner = (lens_cx - inner_r, lens_cy - inner_r,
             lens_cx + inner_r, lens_cy + inner_r)
    draw.ellipse(outer, fill=TEAL)
    draw.ellipse(inner, fill=INK)

    # 镜片内壁淡光圈，让"镜中区域"有存在感。
    glow_r = inner_r - max(1, int(s * 0.012))
    if glow_r > 0:
        draw.ellipse(
            (lens_cx - glow_r, lens_cy - glow_r, lens_cx + glow_r, lens_cy + glow_r),
            outline=TEAL_SOFT,
            width=max(1, int(s * 0.010)),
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
        print(f"  {name} ({size}x{size})")
    print(f"Done -> {OUTPUT_DIR}")


if __name__ == "__main__":
    main()
