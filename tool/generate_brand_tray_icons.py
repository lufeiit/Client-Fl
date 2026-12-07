#!/usr/bin/env python3
"""从品牌 logo 生成托盘图标（Windows .ico / Linux .png / macOS template）。

用法：python3 tool/generate_brand_tray_icons.py [assets/brand/logo.png]
背景透明；状态 1/4（未启动/安全模式）用灰度，2/3（已连接）用彩色。
"""
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SOURCE = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / 'assets/brand/logo.png'

SIZES = {'': 18, '2.0x': 36, '3.0x': 54, '4.0x': 72}
ICO_SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]


def render(logo: Image.Image, size: int, gray: bool) -> Image.Image:
    canvas = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    # 托盘图标在 16~18px 下要顶满，否则任务栏看起来又黑又小。
    scale = 1.0 if size <= 24 else 0.9
    target = max(1, int(size * scale))
    item = logo.copy()
    item.thumbnail((target, target), Image.LANCZOS)
    if gray:
        alpha = item.split()[3]
        gray_item = item.convert('LA').convert('RGBA')
        gray_item.putalpha(alpha)
        item = gray_item
    canvas.paste(item, ((size - item.width) // 2, (size - item.height) // 2), item)
    return canvas


def main() -> None:
    logo = Image.open(SOURCE).convert('RGBA')
    base = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
    item = logo.copy()
    item.thumbnail((980, 980), Image.LANCZOS)
    base.paste(item, ((1024 - item.width) // 2, (1024 - item.height) // 2), item)

    for status in range(1, 5):
        # 全部用彩色：浅色任务栏上灰/黑剪影看不清。
        gray = False
        # Linux
        for suffix, size in SIZES.items():
            folder = ROOT / 'assets/images/tray/unix' / suffix
            folder.mkdir(parents=True, exist_ok=True)
            render(base, size, gray).save(folder / f'status_{status}.png')
        # macOS template（纯黑剪影，系统按主题着色）
        for suffix, size in SIZES.items():
            folder = ROOT / 'assets/images/tray/macos' / suffix
            folder.mkdir(parents=True, exist_ok=True)
            canvas = Image.new('RGBA', (size, size), (0, 0, 0, 0))
            target = int(size * (0.92 if size <= 18 else 0.86))
            item = base.copy()
            item.thumbnail((target, target), Image.LANCZOS)
            canvas.paste(item, ((size - item.width) // 2, (size - item.height) // 2), item)
            canvas.save(folder / f'status_{status}.png')
        # Windows ico
        render(base, 256, gray).save(
            ROOT / f'assets/images/tray/windows/status_{status}.ico',
            sizes=ICO_SIZES,
        )

    # 程序图标（透明底）
    render(base, 256, False).save(
        ROOT / 'windows/runner/resources/app_icon.ico',
        sizes=ICO_SIZES,
    )
    print('tray icons + windows app icon generated')


if __name__ == '__main__':
    main()
