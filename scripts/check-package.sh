#!/usr/bin/env bash
# 发布前自检：Linux 安装包"装完能否在应用菜单正常启动"的快速校验
#
# 用法: bash scripts/check-package.sh <file.deb|file.rpm|file.AppImage> [品牌名]
#
# 背景：桌面文件里 Exec=<品牌> 使用裸命令名，依赖安装脚本 postinst 把
#   /usr/bin/<品牌> 软链到 /usr/share/<品牌>/<品牌>。
#   2026-09-09 一次非正规手动补打 deb 时丢失了该软链（postinst 被换成
#   仅更新图标缓存的脚本），导致用户装完后应用菜单点不开。
#   此脚本用于发布前拦截此类问题，任何包发布前必须先跑一遍。
set -u

PKG="${1:-}"
BRAND="${2:-FlClash}"
FAIL=0
WARN=0

ok()   { printf '  \033[32m[OK]\033[0m   %s\n' "$*"; }
warn() { printf '  \033[33m[WARN]\033[0m %s\n' "$*"; WARN=$((WARN+1)); }
bad()  { printf '  \033[31m[FAIL]\033[0m %s\n' "$*"; FAIL=$((FAIL+1)); }
hdr()  { printf '\n== %s ==\n' "$*"; }

if [ -z "$PKG" ] || [ ! -f "$PKG" ]; then
  echo "用法: $0 <file.deb|file.rpm|file.AppImage> [品牌名，默认 LufeiCloud]"
  exit 2
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
PKG_ABS=$(readlink -f "$PKG")

# 通用：桌面文件内容检查（$1 = desktop 文件路径）
check_desktop() {
  local d="$1"
  if [ -z "$d" ] || [ ! -f "$d" ]; then
    bad "找不到桌面文件（应用菜单里不会出现）"
    return
  fi
  grep -q "^Name=$BRAND" "$d"     && ok "桌面文件 Name=$BRAND"       || bad "Name 不是 ${BRAND}（菜单会显示错误的名字）"
  grep -qi "FlClash" "$d"         && bad "残留 FlClash 品牌字样"      || ok "无 FlClash 残留"
  grep -q "^Exec=" "$d"           && ok "有 Exec"                     || bad "缺 Exec（无法启动）"
  grep -q "^Icon=" "$d"           && ok "有 Icon"                     || bad "缺 Icon"
  grep -q "^StartupWMClass=" "$d" && ok "有 StartupWMClass（任务栏图标关联）" \
                                  || warn "缺 StartupWMClass：任务栏/程序坞可能显示灰色默认图标"
  grep -q "^Path=" "$d"           && ok "有 Path（工作目录）"          \
                                  || warn "缺 Path：窗口图标可能读不到相对路径资源"
}

case "$PKG" in
*.deb)
  hdr "DEB: $PKG"
  dpkg-deb -e "$PKG" "$TMP/DEBIAN" >/dev/null 2>&1 || { bad "无法读出控制信息，包可能已损坏"; exit 1; }
  dpkg-deb -x "$PKG" "$TMP/root"   >/dev/null 2>&1 || { bad "无法解包，包可能已损坏"; exit 1; }

  VER=$(grep '^Version:' "$TMP/DEBIAN/control" | awk '{print $2}')
  ok "control Version=$VER"
  case "${PKG##*/}" in
    *"${VER%%+*}"*) ok "文件名版本与 control 一致" ;;
    *) warn "文件名与 control 版本可能不一致（Version=$VER）" ;;
  esac

  # 关键项：/usr/bin 入口（菜单能否启动就靠它）
  if grep -qE "ln -s.*/usr/bin/" "$TMP/DEBIAN/postinst" 2>/dev/null; then
    ok "postinst 会创建 /usr/bin 软链（应用菜单可启动）"
  elif [ -e "$TMP/root/usr/bin/$BRAND" ]; then
    ok "包内直接包含 /usr/bin/$BRAND"
  else
    bad "没有 /usr/bin 入口：postinst 无 ln -s 且包内无 /usr/bin/$BRAND → 装完应用菜单点不开！"
  fi

  check_desktop "$(ls "$TMP/root/usr/share/applications/"*.desktop 2>/dev/null | head -1)"

  for s in 128x128 256x256; do
    [ -f "$TMP/root/usr/share/icons/hicolor/$s/apps/$BRAND.png" ] \
      && ok "图标 $s 存在" || warn "缺少 $s 图标"
  done

  # 安装根随 flutter_distributor 版本而异（usr/share / usr/lib / opt），逐个探测
  INSTALL_ROOT=""
  for base in usr/share usr/lib usr/local/lib opt; do
    if [ -x "$TMP/root/$base/$BRAND/$BRAND" ]; then INSTALL_ROOT="$TMP/root/$base/$BRAND"; break; fi
  done
  [ -n "$INSTALL_ROOT" ] && ok "主程序存在（${INSTALL_ROOT#$TMP/root}）" \
    || bad "找不到主程序 $BRAND"

  CORE="$INSTALL_ROOT/core"
  if [ -f "$CORE" ]; then
    sz=$(stat -c%s "$CORE")
    [ "$sz" -gt 1000000 ] && ok "内核 core 存在（$((sz / 1024 / 1024)) MB）" \
      || bad "core 文件过小（$sz 字节）"
  else
    bad "找不到内核 core"
  fi

  [ -f "$INSTALL_ROOT/lib/libapp.so" ] && ok "libapp.so 存在" \
    || warn "缺 libapp.so（可能是调试构建）"
  ;;

*.rpm)
  hdr "RPM: $PKG"
  if ! command -v rpm >/dev/null 2>&1; then
    echo "  本机没有 rpm 工具，跳过检查"
    exit 0
  fi
  LIST=$(rpm -qpl "$PKG" 2>/dev/null)
  echo "$LIST" | grep -qx "/usr/bin/$BRAND" && ok "包含 /usr/bin/$BRAND 入口（应用菜单可启动）" \
    || bad "缺 /usr/bin/$BRAND → 装完应用菜单点不开！"
  DESK=$(echo "$LIST" | grep "applications/.*\.desktop" | head -1)
  if [ -n "$DESK" ] && command -v cpio >/dev/null 2>&1; then
    (cd "$TMP" && rpm2cpio "$PKG_ABS" 2>/dev/null | cpio -idm >/dev/null 2>&1)
    check_desktop "$TMP$DESK"
  else
    bad "找不到桌面文件（或本机缺 cpio 工具）"
  fi
  ;;

*.AppImage)
  hdr "AppImage: $PKG"
  (cd "$TMP" && "$PKG_ABS" --appimage-extract >/dev/null 2>&1)
  if [ -d "$TMP/squashfs-root" ]; then
    ok "AppImage 可正常解包"
    check_desktop "$(ls "$TMP"/squashfs-root/*.desktop 2>/dev/null | head -1)"
    [ -x "$TMP/squashfs-root/AppRun" ] && ok "AppRun 存在" || warn "缺 AppRun"
  else
    bad "无法解包 AppImage（文件可能已损坏）"
  fi
  ;;

*)
  echo "未知包类型: ${PKG}（支持 .deb / .rpm / .AppImage）"
  exit 2
  ;;
esac

hdr "结论"
if [ "$FAIL" -gt 0 ]; then
  echo "  ❌ $FAIL 个 FAIL、$WARN 个 WARN —— 不要发布，先修复！"
  exit 1
elif [ "$WARN" -gt 0 ]; then
  echo "  ⚠️  0 个 FAIL、$WARN 个 WARN —— 可以发布，建议检查 WARN 项"
  exit 0
else
  echo "  ✅ 全部通过，可以发布"
  exit 0
fi
