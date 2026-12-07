#!/usr/bin/env python3
"""按站点 logo 重新生成全部品牌图标（安卓/Windows/托盘）。

用法：python3 tool/apply_site_icons.py [站点id]
站点 id 对应 assets/sites/<id>/icon.png；缺省用 assets/brand/logo.png。
背景色由 brand.py 负责（读同一张 logo 取主色）。
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SITE = sys.argv[1] if len(sys.argv) > 1 else ''
LOGO = ROOT / (f'assets/sites/{SITE}/icon.png' if SITE else 'assets/brand/logo.png')
if not LOGO.exists():
    LOGO = ROOT / 'assets/brand/logo.png'

ANDROID = ROOT / 'android/app/src/main'
DENSITIES = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}
ICO_SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
TRAY_SIZES = {'': 18, '2.0x': 36, '3.0x': 54, '4.0x': 72}


def logo_image() -> Image.Image:
    image = Image.open(LOGO).convert('RGBA')
    canvas = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
    item = image.copy()
    item.thumbnail((980, 980), Image.LANCZOS)
    canvas.paste(item, ((1024 - item.width) // 2, (1024 - item.height) // 2), item)
    return canvas


def render(base: Image.Image, size: int, ratio: float) -> Image.Image:
    canvas = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    target = max(1, int(size * ratio))
    item = base.copy()
    item.thumbnail((target, target), Image.LANCZOS)
    canvas.paste(item, ((size - item.width) // 2, (size - item.height) // 2), item)
    return canvas


def android_icons(base: Image.Image) -> None:
    for dpi, size in DENSITIES.items():
        folder = ANDROID / f'res/mipmap-{dpi}'
        folder.mkdir(parents=True, exist_ok=True)
        square = render(base, size, 0.92)
        square.save(folder / 'ic_launcher.webp', 'WEBP', lossless=True)
        mask = Image.new('L', (size * 4, size * 4), 0)
        ImageDraw.Draw(mask).ellipse((0, 0, size * 4, size * 4), fill=255)
        mask = mask.resize((size, size), Image.LANCZOS)
        rounded = square.copy()
        rounded.putalpha(mask)
        rounded.save(folder / 'ic_launcher_round.webp', 'WEBP', lossless=True)
    render(base, 512, 0.92).save(ANDROID / 'ic_launcher-playstore.png')
    render(base, 432, 0.66).save(ANDROID / 'res/drawable-nodpi/ic_launcher_foreground.png')
    # 通知栏白色剪影
    logo = Image.open(LOGO).convert('RGBA')
    logo.thumbnail((150, 150), Image.LANCZOS)
    mask = Image.new('L', logo.size, 0)
    mask.paste(logo.split()[3], (0, 0))
    white = Image.new('RGBA', logo.size, (255, 255, 255, 255))
    silhouette = Image.new('RGBA', (192, 192), (0, 0, 0, 0))
    silhouette.paste(white, ((192 - logo.width) // 2, (192 - logo.height) // 2), mask)
    silhouette.save(ROOT / 'android/service/src/main/res/drawable-nodpi/ic_service.png')
    silhouette.save(ROOT / 'android/service/src/main/res/drawable-nodpi/ic.png')


def tray_icons(base: Image.Image) -> None:
    for status in range(1, 5):
        for suffix, size in TRAY_SIZES.items():
            ratio = 1.0 if size <= 24 else 0.9
            folder = ROOT / 'assets/images/tray/unix' / suffix
            folder.mkdir(parents=True, exist_ok=True)
            render(base, size, ratio).save(folder / f'status_{status}.png')
            mac = ROOT / 'assets/images/tray/macos' / suffix
            mac.mkdir(parents=True, exist_ok=True)
            render(base, size, ratio).save(mac / f'status_{status}.png')
        render(base, 256, 0.9).save(
            ROOT / f'assets/images/tray/windows/status_{status}.ico',
            sizes=ICO_SIZES,
        )


def main() -> None:
    base = logo_image()
    android_icons(base)
    tray_icons(base)
    render(base, 256, 0.9).save(
        ROOT / 'windows/runner/resources/app_icon.ico',
        sizes=ICO_SIZES,
    )
    print(f'icons generated from {LOGO.relative_to(ROOT)}')


if __name__ == '__main__':
    main()
