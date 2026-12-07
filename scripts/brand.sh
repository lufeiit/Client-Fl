#!/usr/bin/env bash
# =============================================================================
# 站点品牌生成器入口（集中管理，详见 scripts/brand.py 与 site_brands.yaml）
#
# 用法:
#   bash scripts/brand.sh                 # dry-run 预览（默认第一个站点）
#   bash scripts/brand.sh lufei           # dry-run 指定站点
#   bash scripts/brand.sh lufei --apply   # 实际写入（替换全部平台静态品牌）
#
# 说明:
#   - 站点参数集中在 site_brands.yaml（品牌名/中文名/scheme/logo/oss）
#   - 生成范围：Android(label/调试/通知/VPN/文件提供者/string)、macOS(pbxproj/
#     xcscheme/plist/DMG)、Windows(CMake/RC/Inno/exe配置)、Linux(CMake)、
#     Dart(appName/scheme/锁文件)、打包(flutter_distributor/CI)、开发脚本(进程名)
#   - 不碰内部标识：FlClashCore/FlClashHelperService、IPC、salt、远程配置密钥
#   - 运行时 UI 品牌由 siteAppName(currentSite.nameEn) 远程配置动态下发
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# Windows 无 python3（仅 python / py launcher），按可用性探测
if command -v python3 >/dev/null 2>&1; then
  PY=(python3)
elif command -v python >/dev/null 2>&1; then
  PY=(python)
elif command -v py >/dev/null 2>&1; then
  PY=(py -3)
else
  echo "brand.sh: 未找到 python3/python/py" >&2
  exit 1
fi

"${PY[@]}" scripts/brand.py "$@"
