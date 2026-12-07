#!/usr/bin/env bash
# P0 包级冒烟：解包/挂载后校验 品牌名、品牌图标、内核命名、无加密壳残留
# 用法: scripts/smoke_p0.sh --site lufei --platform linux --artifact dist/X.deb
# 退出码: 0=通过 1=失败（每项输出 SMOKE_P0_OK / SMOKE_P0_FAIL:<项>）
set -u
SITE="lufei"
PLATFORM="linux"
ARTIFACT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --site) SITE="$2"; shift 2 ;;
    --platform) PLATFORM="$2"; shift 2 ;;
    --artifact) ARTIFACT="$2"; shift 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

fail() { echo "SMOKE_P0_FAIL:$1"; exit 1; }
ok()   { echo "SMOKE_P0_OK:$1"; }

# 架构断言（ELF/PE/Mach-O 通吃，只依赖 od，Windows 的 git bash 也能跑）
ASSERT_ARCH="$(cd "$(dirname "$0")" && pwd)/ci/assert-binary-arch.sh"
[ -f "$ASSERT_ARCH" ] || { echo "SMOKE_P0_FAIL:missing $ASSERT_ARCH" >&2; exit 1; }
arch_ok() { bash "$ASSERT_ARCH" "$1" "$2" "$3"; }

# 品牌口径直接读口径源 site_brands.yaml，不再手抄。手抄那份停在旧签名账户 com.laona.*，
# 把按 yaml 正确打出来的包判红，白烧了一轮构建；
# PKG 也被 android 分支拿去比 applicationId，所以两条流一起修。
BRAND_FILE="$(cd "$(dirname "$0")/.." && pwd)/site_brands.yaml"
[ -f "$BRAND_FILE" ] || fail "brand source missing: $BRAND_FILE"
brand_of() {  # $1=站点 id  $2=字段名 -> 去引号的值；查不到返回空
  awk -v site="$1" -v key="$2" '
    /^  - id:/ { cur=$3; next }
    cur==site && $1==key":" { v=$2; gsub(/"/,"",v); print v; exit }
  ' "$BRAND_FILE"
}
case "$SITE" in
  lufei|mitu) : ;;
  *) echo "unknown site: $SITE" >&2; exit 2 ;;
esac
# 显示名（App 目录/可执行名）走 displayNameEn；nameEn 是小写 slug，只用于包名
NAME=$(brand_of "$SITE" displayNameEn)
[ -n "$NAME" ] || NAME=$(brand_of "$SITE" nameEn)
# 平台身份都读同一个口径源 site_brands.yaml，不再有任何第二处手抄：
#   macos -> bundleId（pbxproj 的 target 级 PRODUCT_BUNDLE_IDENTIFIER 优先于 xcconfig，
#            两处由 brand.py 与 setup.dart 同写；旧手抄表停在旧账户 com.laona.*，
#            把按 yaml 正确打出来的包判红过一次，白烧一轮构建）
#   其余  -> packageId（安卓 applicationId 的实际来源）
# 两个历史坑，别再换第三种读法：
#  1) 不能读 build.gradle.kts：setup.dart 是 brand→build→restore 一气呵成
#     （_restoreSiteBranding 在打包后执行），Smoke 跑在还原之后，那时 gradle 里只有
#     提交态的值，mitu 会被要求成 lufei 的包名而假失败。
#  2) 安卓此前实际发的包名与 yaml 不一致：CI 里先跑 brand.sh（读 yaml 统一包名）
#     再跑 setup.dart 那趟，而它用自己的手抄表把 applicationId 又改回 com.laona。
#     现在 setup.dart 也读 yaml，两趟同口径；换口径只改 site_brands.yaml 一处。
if [ "$PLATFORM" = "macos" ]; then
  PKG=$(brand_of "$SITE" bundleId)
else
  PKG=$(brand_of "$SITE" packageId)
fi
LOGO_DIR=$(brand_of "$SITE" logoDir)
{ [ -n "$NAME" ] && [ -n "$PKG" ] && [ -n "$LOGO_DIR" ]; } || fail "取不到站点 $SITE 的品牌口径 (platform=$PLATFORM)"
PKG_DEB=$(brand_of "$SITE" nameEn | tr '[:upper:]' '[:lower:]')  # deb 包名规则：小写，取自 nameEn
LOGO="$LOGO_DIR/icon.png"

[ -n "$ARTIFACT" ] && [ -f "$ARTIFACT" ] || fail "artifact missing: $ARTIFACT"

case "$PLATFORM" in
  linux)
    TMP=$(mktemp -d)
    dpkg-deb -x "$ARTIFACT" "$TMP" || fail "dpkg-deb extract"
    # 安装根目录随 flutter_distributor 版本而异（usr/share、usr/lib、opt），逐个探测：
    # 官方 deb 模板换过一轮，写死 usr/share 会把正确产物判红。
    INSTALL_ROOT=""
    for base in usr/share usr/lib usr/local/lib opt; do
      if [ -x "$TMP/$base/$NAME/$NAME" ]; then INSTALL_ROOT="$TMP/$base/$NAME"; break; fi
    done
    [ -n "$INSTALL_ROOT" ] || fail "app $NAME not found under usr/share|usr/lib|usr/local/lib|opt"
    ok "install root = ${INSTALL_ROOT#$TMP}"
    ok "app name = $NAME"
    # 内核：统一 core，同目录，且为可执行 ELF（文件类型/权限/体积 + 动态依赖完整）
    CORE="$INSTALL_ROOT/core"
    [ -x "$CORE" ] || fail "core not executable"
    file "$CORE" | grep -q "ELF" || fail "core not ELF"
    SZ=$(stat -c%s "$CORE")
    [ "$SZ" -gt 10485760 ] || fail "core too small ($SZ bytes)"
    MISSING=$(LD_LIBRARY_PATH="$INSTALL_ROOT/lib" ldd "$CORE" 2>/dev/null | grep -c "not found" || true)
    [ "$MISSING" -eq 0 ] || fail "core missing $MISSING libs"
    ok "core in install dir (ELF, $(($SZ/1024/1024))MB, deps ok)"
    # 架构：以内核为准，必须与 deb 元数据里的 Architecture 一致。
    # arm64 包里塞 amd64 内核时，装完点图标直接 "cannot execute binary file"，
    # 而包本身完全合法 —— 只有这一条能拦住。
    DEB_ARCH="$(dpkg-deb -f "$ARTIFACT" Architecture 2>/dev/null)"
    [ -n "$DEB_ARCH" ] || fail "cannot read deb Architecture"
    arch_ok "$CORE" "$DEB_ARCH" "core" || fail "core arch != deb Architecture ($DEB_ARCH)"
    arch_ok "$INSTALL_ROOT/$NAME" "$DEB_ARCH" "$NAME" || fail "app arch != deb Architecture ($DEB_ARCH)"
    ok "arch = $DEB_ARCH (core + app binary)"
    # 无加密壳残留
    if find "$TMP" -name "*.enc" -o -name "*Core.enc*" | grep -q .; then
      fail "enc residue"
    fi
    ok "no .enc residue"
    # desktop 品牌
    DESKTOP=$(grep -rl "^Name=$NAME\|^Exec=.*$NAME" "$TMP/usr/share/applications" 2>/dev/null | head -1)
    [ -n "$DESKTOP" ] || fail "desktop branding"
    ok "desktop branding"
    # 图标：包内 icon 存在且为 PNG，且与站点 logo 源 sha256 一致
    ICON=$(grep -m1 '^Icon=' "$DESKTOP" | cut -d= -f2)
    [ -n "$ICON" ] || fail "desktop icon attr"
    ICON_FILE=""
    if [ -f "$TMP/usr/share/icons/hicolor/512x512/apps/${ICON}.png" ]; then
      ICON_FILE="$TMP/usr/share/icons/hicolor/512x512/apps/${ICON}.png"
    elif [ -f "$INSTALL_ROOT/data/flutter_assets/assets/images/icon.png" ]; then
      ICON_FILE="$INSTALL_ROOT/data/flutter_assets/assets/images/icon.png"
    fi
    [ -n "$ICON_FILE" ] || fail "icon file not found"
    file "$ICON_FILE" | grep -qi "png\|image" || fail "icon not png"
    if [ -f "$PWD/$LOGO" ]; then
      SRC="$PWD/$LOGO"
    elif [ -f "$PWD/assets/images/icon.png" ]; then
      SRC="$PWD/assets/images/icon.png"
    else
      SRC=""
    fi
    if [ -n "$SRC" ]; then
      SRC_HASH=$(sha256sum "$SRC" | awk '{print $1}')
      DST_HASH=$(sha256sum "$ICON_FILE" | awk '{print $1}')
      [ "$SRC_HASH" = "$DST_HASH" ] || fail "icon hash mismatch ($SRC_HASH != $DST_HASH)"
      ok "icon = $(basename "$SRC") (sha256)"
    else
      ok "icon exists (no site logo source to compare)"
    fi
    # 平台包名（deb 元数据；小写包名）
    dpkg-deb -f "$ARTIFACT" Package 2>/dev/null | grep -qx "$PKG_DEB" || fail "deb package name != $PKG_DEB"
    ok "deb package = $PKG_DEB"
    echo "SMOKE_P0_DONE:site=$SITE platform=$PLATFORM"
    rm -rf "$TMP"
    ;;

  android)
    TMP=$(mktemp -d)
    unzip -q "$ARTIFACT" -d "$TMP" || fail "unzip apk"
    # applicationId
    if [ -n "${AAPT:-}" ] && [ -x "$AAPT" ]; then
      AAPT_BIN="$AAPT"
    elif command -v aapt >/dev/null 2>&1; then
      AAPT_BIN="$(command -v aapt)"
    else
      fail "aapt not available"
    fi
    # 注意：不能用贪婪 sed（.*name=）——badging 行里还有 platformBuildVersionName='xx'，
    # 贪婪匹配会抓到那个值（曾把 applicationId 判成 '17'），这里精确取 package: name='...'
    APPID=$("$AAPT_BIN" dump badging "$ARTIFACT" 2>/dev/null | grep -m1 "^package:" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
    [ -n "$APPID" ] || fail "cannot parse applicationId from badging"
    [ "$APPID" = "$PKG" ] || fail "applicationId $APPID != $PKG"
    ok "applicationId = $PKG"
    # 启动器显示名（application-label）必须等于品牌：包名对了、名字没换时，
    # 用户桌面上仍看到上一个品牌或默认 FlClash。
    APPLABEL=$("$AAPT_BIN" dump badging "$ARTIFACT" 2>/dev/null | sed -n "s/^application-label:'\([^']*\)'.*/\1/p" | head -1)
    [ -n "$APPLABEL" ] || fail "cannot parse application-label from badging"
    [ "$APPLABEL" = "$NAME" ] || fail "application-label $APPLABEL != $NAME"
    ok "app label = $NAME"
    # 内核：明文 libclash.so（gomobile AAR 解包后按 System.loadLibrary 改名）。
    # 旧 buildkit 结构还会多一个 JNI 桥 libcore.so；有就一起校验，没有不算失败。
    # ABI 目录按包内实际存在的取（amd64 包是 lib/x86_64，不能写死 arm64-v8a）
    ABI=""
    for A in arm64-v8a x86_64 armeabi-v7a; do
      if [ -d "$TMP/lib/$A" ]; then ABI="$A"; break; fi
    done
    [ -n "$ABI" ] || fail "no lib/<abi> dir in apk"
    # split-per-abi 必须只出一个 ABI：多 ABI 会让包体积翻倍，也说明 split 没生效
    ABI_DIRS="$(ls -d "$TMP"/lib/*/ 2>/dev/null | wc -l | tr -d ' ')"
    [ "$ABI_DIRS" = "1" ] || fail "apk has $ABI_DIRS abi dirs (expect 1)"
    LIB_LIST="lib/$ABI/libclash.so"
    [ -f "$TMP/lib/$ABI/libcore.so" ] && LIB_LIST="$LIB_LIST lib/$ABI/libcore.so"
    for LIB in $LIB_LIST; do
      [ -f "$TMP/$LIB" ] || fail "missing $LIB"
      file "$TMP/$LIB" | grep -q "ELF" || fail "$LIB not ELF"
    done
    # 架构：ABI 目录名与 .so 的 e_machine 必须一致。放错目录时安装器照样装上，
    # 一启动就 dlopen 失败（UnsatisfiedLinkError），和「没有节点」一样难查。
    case "$ABI" in
      arm64-v8a)   WANT_ABI=arm64 ;;
      x86_64)      WANT_ABI=amd64 ;;
      armeabi-v7a) WANT_ABI=arm ;;
      *)           WANT_ABI="" ;;
    esac
    if [ -n "$WANT_ABI" ]; then
      for LIB in $LIB_LIST; do
        arch_ok "$TMP/$LIB" "$WANT_ABI" "$LIB" || fail "$LIB arch != $ABI"
      done
      # 包名里的架构也要对得上（产物命名是发布侧唯一的分类依据）
      case "$(basename "$ARTIFACT")" in
        *-arm64-*|*-arm64.*) [ "$ABI" = "arm64-v8a" ] || fail "apk 名写 arm64，实际 ABI=$ABI" ;;
        *-amd64-*|*-amd64.*) [ "$ABI" = "x86_64" ] || fail "apk 名写 amd64，实际 ABI=$ABI" ;;
        *-arm-*|*-arm.*)     [ "$ABI" = "armeabi-v7a" ] || fail "apk 名写 arm，实际 ABI=$ABI" ;;
      esac
      ok "arch = $WANT_ABI (abi=$ABI, libs: $LIB_LIST)"
    fi
    ok "core libs present (ELF, abi=$ABI: $LIB_LIST)"
    # 图标：包内 assets/brand/logo.png 必须与站点素材逐字节一致。
    # 品牌化漏跑时图标会回退成通用素材（或上一个品牌的），界面里立刻能看出来，
    # 但包本身完全合法 —— 只能靠哈希比对。
    APK_LOGO="$TMP/assets/flutter_assets/assets/brand/logo.png"
    if [ -f "$APK_LOGO" ]; then
      SRC=""
      for cand in "$PWD/$LOGO" "$PWD/assets/images/icon.png"; do
        [ -f "$cand" ] && { SRC="$cand"; break; }
      done
      if [ -n "$SRC" ]; then
        SRC_HASH=$(sha256sum "$SRC" | awk '{print $1}')
        DST_HASH=$(sha256sum "$APK_LOGO" | awk '{print $1}')
        [ "$SRC_HASH" = "$DST_HASH" ] \
          || fail "brand logo mismatch（包内 $(basename "$APK_LOGO") != $(basename "$SRC")）"
        ok "brand logo = $(basename "$SRC") (sha256)"
      else
        ok "brand logo present (no site logo source to compare)"
      fi
    else
      fail "apk 里没有 assets/brand/logo.png（界面 logo 会回退成通用素材）"
    fi
    # 无 .enc 残留
    if find "$TMP" -name "*.enc" | grep -q .; then fail "enc residue"; fi
    ok "no .enc residue"
    echo "SMOKE_P0_DONE:site=$SITE platform=$PLATFORM"
    rm -rf "$TMP"
    ;;

  macos)
    TMP=$(mktemp -d)
    hdiutil attach "$ARTIFACT" -nobrowse -mountpoint "$TMP" >/dev/null 2>&1 || fail "hdiutil attach"
    APP=$(find "$TMP" -maxdepth 2 -name "*.app" | head -1)
    [ -n "$APP" ] || fail "app not found in dmg"
    # 品牌名
    [ -f "$APP/Contents/MacOS/$NAME" ] || fail "app binary name"
    ok "app = $NAME.app"
    # 内核在程序包内：Mach-O 可执行 + 体积合理 + **架构与包名一致**
    [ -x "$APP/Contents/MacOS/core" ] || fail "core not in Contents/MacOS"
    file "$APP/Contents/MacOS/core" | grep -q "Mach-O" || fail "core not Mach-O"
    SZ=$(stat -f%z "$APP/Contents/MacOS/core" 2>/dev/null || stat -c%s "$APP/Contents/MacOS/core")
    [ "$SZ" -gt 10485760 ] || fail "core too small ($SZ bytes)"
    # 架构错配是静默的：包里照常有 core、体积也对，只是 Apple Silicon 上
    # 内核 bad CPU type 起不来 —— 用户看到的是「刷新订阅成功却没有节点」。
    case "$(basename "$ARTIFACT")" in
      *-universal-*|*-universal.*) WANT_ARCH=universal ;;
      *-arm64-*|*-arm64.*) WANT_ARCH=arm64 ;;
      *-x64-*|*-x64.*)     WANT_ARCH=x86_64 ;;
      *)                   WANT_ARCH="" ;;
    esac
    if [ -n "$WANT_ARCH" ]; then
      arch_ok "$APP/Contents/MacOS/core" "$WANT_ARCH" "core" || fail "core arch != $WANT_ARCH"
      # 主程序架构必须与包名一致（x64 包也严格）：壳不对时 Intel 机器根本打不开，
      # 这类包发出去等于没有 x64 支持。产不出来就别发（矩阵侧已默认只出 arm64）。
      arch_ok "$APP/Contents/MacOS/$NAME" "$WANT_ARCH" "$NAME" \
        || fail "app binary arch != $WANT_ARCH"
      if [ "$WANT_ARCH" = "universal" ]; then
        # 只查主程序不够：壳是 fat、某个 framework 是单架构时，另一种 CPU 的机器
        # 一启动就崩（dyld 找不到切片）。逐个查。
        BAD=0
        while IFS= read -r f; do
          arch_ok "$f" universal "${f#$APP/}" >/dev/null 2>&1 || {
            echo "SMOKE_P0_WARN:非 universal ${f#$APP/}（$(lipo -archs "$f" 2>/dev/null)）"
            BAD=$((BAD + 1))
          }
        done < <(find "$APP" -type f \( -perm -u+x -o -name "*.dylib" -o -name "*.so" \) -print 2>/dev/null \
                 | while IFS= read -r f; do file -b "$f" 2>/dev/null | grep -q "Mach-O" && printf '%s\n' "$f"; done)
        [ "$BAD" = "0" ] || fail "有 $BAD 个二进制不是 universal（Intel 机器会起不来）"
        ok "全部 Mach-O 均为 universal"
      fi
      ok "arch = $WANT_ARCH (core + app binary)"
    fi
    ok "core in Contents/MacOS (Mach-O, $(($SZ/1024/1024))MB)"
    # bundle id
    BUNDLE=$(defaults read "$APP/Contents/Info" CFBundleIdentifier 2>/dev/null || /usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Contents/Info.plist" 2>/dev/null)
    [ "$BUNDLE" = "$PKG" ] || fail "bundleId $BUNDLE != $PKG"
    ok "bundleId = $PKG"
    # 程序身份三件套：CFBundleName / CFBundleDisplayName / CFBundleExecutable。
    # 少了任何一项，Finder 里显示的是上一个品牌或 FlClash；dock/关于页也读它们。
    PB=/usr/libexec/PlistBuddy
    for key in CFBundleName CFBundleDisplayName; do
      GOT="$("$PB" -c "Print :$key" "$APP/Contents/Info.plist" 2>/dev/null || true)"
      [ "$GOT" = "$NAME" ] || fail "$key=${GOT}（应为 $NAME）"
      ok "$key = $GOT"
    done
    EXEC="$("$PB" -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist" 2>/dev/null || true)"
    [ "$EXEC" = "$NAME" ] || fail "CFBundleExecutable=${EXEC}（应为 $NAME）"
    ok "CFBundleExecutable = $EXEC"
    # 图标
    [ -f "$APP/Contents/Resources/AppIcon.icns" ] || fail "AppIcon.icns missing"
    ok "AppIcon.icns present"
    if find "$APP" -name "*.enc" | grep -q .; then fail "enc residue"; fi
    ok "no .enc residue"
    hdiutil detach "$TMP" >/dev/null 2>&1 || true
    echo "SMOKE_P0_DONE:site=$SITE platform=$PLATFORM"
    ;;

  windows)
    TMP=$(mktemp -d)
    unzip -q "$ARTIFACT" -d "$TMP" || fail "unzip"
    # 应用 + 内核：PE 可执行且体积合理
    [ -f "$TMP/$NAME.exe" ] || fail "$NAME.exe missing"
    file "$TMP/$NAME.exe" | grep -qE "PE32|PE64" || fail "$NAME.exe not PE"
    ok "app = $NAME.exe"
    [ -f "$TMP/core.exe" ] || fail "core.exe missing"
    file "$TMP/core.exe" | grep -qE "PE32|PE64" || fail "core.exe not PE"
    SZ=$(stat -c%s "$TMP/core.exe")
    [ "$SZ" -gt 9437184 ] || fail "core.exe too small ($SZ bytes)"
    ok "core.exe present (PE, $(($SZ/1024/1024))MB)"
    [ -f "$TMP/helper.exe" ] || fail "helper.exe missing"
    ok "helper.exe present"
    # 程序身份（PE VERSIONINFO）：FileDescription 与 OriginalFilename 必须等于
    # 品牌。exe 文件名对、资源没换时，「应用和功能」「任务管理器」里仍显示
    # LufeiCloud/FlClash —— 品牌化漏改 Runner.rc 就是这样。
    # 读法：优先 python 解 UTF-16LE（Windows runner 上没有 strings），退化为 strings。
    pe_has() {
      local f="$1" want="$2" py=""
      for c in python3 python; do command -v "$c" >/dev/null 2>&1 && { py="$c"; break; }; done
      if [ -n "$py" ]; then
        "$py" - "$f" "$want" <<'PY'
import sys
data = open(sys.argv[1], 'rb').read()
sys.exit(0 if sys.argv[2] in data.decode('utf-16-le', 'ignore') else 1)
PY
      else
        strings -el "$f" | grep -Fxq "$want"
      fi
    }
    pe_has "$TMP/$NAME.exe" "$NAME" || fail "$NAME.exe 的 FileDescription/ProductName 不含 $NAME"
    pe_has "$TMP/$NAME.exe" "$NAME.exe" || fail "$NAME.exe 的 OriginalFilename != $NAME.exe"
    ok "PE identity = $NAME.exe (FileDescription/OriginalFilename)"
    # 架构：三个 PE 都必须与包名一致。x64 包装了 ARM64 内核时，安装、启动都不报错，
    # 只是内核进程秒退，用户看到「订阅刷新成功但没有节点」——和 macOS 那次同型。
    case "$(basename "$ARTIFACT")" in
      *-amd64-*|*-amd64.*|*-x64-*|*-x64.*) WANT_WIN=amd64 ;;
      *-arm64-*|*-arm64.*)                 WANT_WIN=arm64 ;;
      *)                                   WANT_WIN="" ;;
    esac
    if [ -n "$WANT_WIN" ]; then
      for B in "$NAME.exe" core.exe helper.exe; do
        arch_ok "$TMP/$B" "$WANT_WIN" "$B" || fail "$B arch != $WANT_WIN"
      done
      ok "arch = $WANT_WIN (app + core + helper)"
    fi
    if find "$TMP" -name "*.enc" | grep -q .; then fail "enc residue"; fi
    ok "no .enc residue"
    echo "SMOKE_P0_DONE:site=$SITE platform=$PLATFORM"
    ;;

  *)
    fail "unsupported platform: $PLATFORM"
    ;;
esac
