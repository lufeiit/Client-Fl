#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把 site/ 模板品牌化成某个站点的独立官网。

用法:
    python3 tool/brand_site.py <site> <输出目录> [--site-url URL]

品牌口径唯一来源是 site_brands.yaml（与 scripts/brand.py 同源）。模板里只保留
__SITE_*__ 占位符，本脚本负责替换、铺图标、生成首次进入用的预览图。

为什么不在模板里写品牌名：同一套页面要产出多个品牌，模板里出现任何品牌的
字面量都会在另一个品牌的站点上泄漏（业主口径：每个品牌只能出现自己的东西）。
"""
import argparse
import json
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
YAML = ROOT / "site_brands.yaml"

try:
    import yaml
except ImportError:  # pragma: no cover
    sys.exit("需要 pyyaml：pip install pyyaml")


def load_site(site_id):
    data = yaml.safe_load(YAML.read_text(encoding="utf-8"))
    for site in data.get("sites", []):
        if site["id"] == site_id:
            return site
    sys.exit(f"site_brands.yaml 里没有站点 {site_id}")


def dart_str(value):
    """站点常量是 Dart 风格单引号；这里只处理 YAML 里的普通字符串。"""
    return str(value or "").strip()


def js_str(value):
    return str(value or "").replace("\\", "\\\\").replace("'", "\\'").replace("\n", "\\n")


def brand_values(site, site_url):
    name = site.get("displayNameEn") or site["nameEn"]
    slug = (site.get("nameEn") or name).lower()
    website = (site.get("website") or "").rstrip("/")
    repo = website or site_url.rstrip("/")
    return {
        "__SITE_NAME__": name,
        "__SITE_SLUG__": slug,
        "__SITE_REPO__": repo,
        "__SITE_WEBSITE__": website or repo,
        "__SITE_WEBSITE_LABEL__": re.sub(r"^https?://", "", website or repo),
        "__SITE_TG__": js_str(site.get("telegram") or ""),
        "__SITE_URL__": site_url.rstrip("/") + "/",
        "__SITE_FDROID__": js_str(site.get("fdroidRepo") or ""),
        "__SITE_BREW_CMD__": js_str(site.get("brewCmd") or ""),
    }


def replace_placeholders(root, values):
    exts = {".html", ".js", ".css", ".json", ".md", ".webmanifest", ".txt"}
    changed = 0
    for path in root.rglob("*"):
        if not path.is_file() or path.suffix.lower() not in exts:
            continue
        text = path.read_text(encoding="utf-8")
        new = text
        for key, value in values.items():
            new = new.replace(key, value)
        if new != text:
            path.write_text(new, encoding="utf-8")
            changed += 1
    # 占位符漏替换会让页面直接暴露模板（最典型的是一次改名后新增字段没人补）
    leftovers = []
    for path in root.rglob("*"):
        if path.is_file() and path.suffix.lower() in exts:
            text = path.read_text(encoding="utf-8")
            if "__SITE_" in text:
                leftovers.append(str(path.relative_to(root)))
    if leftovers:
        sys.exit("× 还有未替换的占位符：" + ", ".join(leftovers))
    return changed


def brand_icon(site):
    logo_dir = ROOT / (site.get("logoDir") or f"assets/sites/{site['id']}")
    # 优先 1024 的成品图标：页面上的预览图要放大到 700px，低分辨率会糊。
    for name in ("app_icon_1024.png", "icon.png"):
        candidate = logo_dir / name
        if candidate.exists():
            return candidate
    fallback = ROOT / "assets/images/icon.png"
    if fallback.exists():
        return fallback
    sys.exit(f"× 找不到站点图标：{candidate}")


def write_previews(out, icon, name):
    """生成 2400x1500 的品牌预览图（模板原本放的是应用截图，含上游界面）。"""
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        print("warning: 缺少 Pillow，跳过预览图（页面会显示 404 的 preview.png）", file=sys.stderr)
        return
    base = Image.open(icon).convert("RGBA")
    size = 2400, 1500
    for filename, bg, card in (
        ("preview.png", (243, 239, 234, 255), (255, 255, 255, 255)),
        ("preview-dark.png", (24, 22, 23, 255), (44, 41, 43, 255)),
    ):
        canvas = Image.new("RGBA", size, bg)
        cx, cy = size[0] // 2, size[1] // 2
        side = 820
        # 图标素材带不透明白底与方角：按圆角遮罩裁一次，叠到背景上才不会露出方框。
        plate = Image.new("RGBA", (side, side), (0, 0, 0, 0))
        logo = base.copy()
        logo.thumbnail((side, side), Image.LANCZOS)
        plate.alpha_composite(logo, ((side - logo.width) // 2, (side - logo.height) // 2))
        mask = Image.new("L", (side, side), 0)
        ImageDraw.Draw(mask).rounded_rectangle(
            (0, 0, side - 1, side - 1), radius=int(side * 0.22), fill=255
        )
        plate.putalpha(mask)
        canvas.alpha_composite(plate, (cx - side // 2, cy - side // 2))
        canvas.convert("RGB").save(out / filename, "PNG")


def fetch_release(api_base, brand, download_base=""):
    """从 Gitea API 取最新 release，生成页面需要的 release.json。

    api_base 形如 http://host/api/v1/repos/<owner>/<repo>。失败返回 None：
    页面会回退到 CHANGELOG 的版本号（下载按钮仍可用，只是没有大小/校验和）。
    """
    if not api_base:
        return None
    url = api_base.rstrip("/") + "/releases?limit=1"
    try:
        with urllib.request.urlopen(url, timeout=15) as response:
            releases = json.load(response)
    except Exception as error:  # noqa: BLE001 - 构建脚本只关心「拿不到」
        print(f"warning: 拉取 release 失败（{url}）：{error}", file=sys.stderr)
        return None
    if not releases:
        return None
    release = releases[0]
    # 两个品牌共用同一个 release tag：站点只能列出本站点的包，
    # 否则页面上会直接出现另一个品牌的文件名（铁律）。
    prefix = f"{brand}-"
    tag = release.get("tag_name") or ""
    assets = []
    for asset in release.get("assets") or []:
        name = asset.get("name")
        if not name or not (name.startswith(prefix) or name.startswith("SHA256SUMS")):
            continue
        # downloadBase 配了就用镜像站的结构；没配退回 API 的真实地址。
        url = (
            f"{download_base.rstrip('/')}/{tag}/{name}"
            if download_base
            else asset.get("browser_download_url", "")
        )
        assets.append({"name": name, "size": asset.get("size", 0), "url": url})
    return {
        "tag": tag,
        "publishedAt": release.get("published_at"),
        "htmlUrl": release.get("html_url"),
        "assets": assets,
        "stars": None,
    }


def main():
    ap = argparse.ArgumentParser(description="站点官网品牌化生成器")
    ap.add_argument("site", help="站点 id（site_brands.yaml）")
    ap.add_argument("out", help="输出目录")
    ap.add_argument("--site-url", default="", help="站点根 URL（默认取 site_brands.yaml 的 website）")
    ap.add_argument("--release-api", default="", help="Gitea API 仓库前缀，用于生成 release.json")
    ap.add_argument("--changelog", default="", help="CHANGELOG.md 路径（默认仓库根）")
    args = ap.parse_args()

    site = load_site(args.site)
    site_url = args.site_url or site.get("website") or ""
    if not site_url:
        sys.exit(f"× 站点 {args.site} 没有 website，也没有传 --site-url")
    if not site_url.startswith(("http://", "https://")):
        sys.exit(f"× 站点 URL 必须以 http(s):// 开头：{site_url}")

    out = Path(args.out).resolve()
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)

    shutil.copytree(ROOT / "site", out, dirs_exist_ok=True)
    values = brand_values(site, site_url)
    changed = replace_placeholders(out, values)
    print(f"站点 {args.site} → {out}（替换 {changed} 个文件）")

    icon = brand_icon(site)
    shutil.copyfile(icon, out / "icon.png")
    write_previews(out, icon, values["__SITE_NAME__"])

    changelog = Path(args.changelog) if args.changelog else ROOT / "CHANGELOG.md"
    if changelog.exists():
        text = changelog.read_text(encoding="utf-8")
        text = text.replace("FlClash", values["__SITE_NAME__"])
        (out / "CHANGELOG.md").write_text(text, encoding="utf-8")

    release = fetch_release(
        args.release_api, values["__SITE_NAME__"], site.get("downloadBase") or ""
    )
    if release:
        (out / "release.json").write_text(
            json.dumps(release, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        print(f"release.json：{release['tag']} / {len(release['assets'])} 个资产")
    else:
        print("warning: 没有 release.json，页面回退到 CHANGELOG 最新版本")


if __name__ == "__main__":
    main()
