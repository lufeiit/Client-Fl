#!/usr/bin/env bash
# macOS 本地 debug 一键构建并启动。
#
# 起因：Xcode 的 "Copy Core" 脚本阶段只从 libclash/macos/FlClashCore 拷内核，
# 而 macOS 上 setup 的 build hook 不产出 Core；包内又必须同时有名为 core 的
# 可执行文件（DirectCoreLauncher 用 `<MacOS>/core` 启动），release 由
# scripts/ci/build-macos.sh 在打包后补拷，debug 没有这一步。
#
# 用法:
#   bash scripts/dev-macos.sh          # 构建 + 启动
#   bash scripts/dev-macos.sh --no-open
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

OPEN_APP=1
[ "${1:-}" = "--no-open" ] && OPEN_APP=0

APP_NAME="$(sed -n 's/^PRODUCT_NAME *= *//p' macos/Runner/Configs/AppInfo.xcconfig | head -1)"
[ -n "$APP_NAME" ] || APP_NAME="FlClash"

TAGS="$(sed -n 's/^tags: *//p' build_config.yaml | head -1)"
CORE_GO="go"
[ -x "$HOME/go/bin/go1.26.7" ] && CORE_GO="$HOME/go/bin/go1.26.7"

case "$(uname -m)" in
  arm64) CORE_ARCH=arm64 ;;
  x86_64) CORE_ARCH=amd64 ;;
  *) echo "× 未知架构 $(uname -m)"; exit 1 ;;
esac

export PATH="$HOME/toolchains/flutter/bin:$PATH"
[ -n "${PUB_HOSTED_URL:-}" ] || export PUB_HOSTED_URL=https://pub.flutter-io.cn

echo "== 内核 darwin/$CORE_ARCH ($TAGS) =="
(
  cd core
  GOOS=darwin GOARCH="$CORE_ARCH" CGO_ENABLED=0 \
    "$CORE_GO" build -trimpath -ldflags='-w -s -buildid=' -tags="$TAGS" \
    -o "$ROOT/libclash/macos/core.dev" ./cmd/core
)
mkdir -p libclash/macos
cp -f libclash/macos/core.dev libclash/macos/FlClashCore
cp -f libclash/macos/core.dev libclash/macos/core
chmod 755 libclash/macos/FlClashCore libclash/macos/core

echo "== flutter build macos --debug =="
flutter build macos --debug

APP="$ROOT/build/macos/Build/Products/Debug/$APP_NAME.app"
[ -d "$APP" ] || { echo "× 找不到 $APP"; exit 1; }

echo "== 包内补 core + ad-hoc 签名 =="
cp -f "$ROOT/libclash/macos/core" "$APP/Contents/MacOS/core"
chmod 755 "$APP/Contents/MacOS/core"
codesign --force --deep -s - "$APP"

echo "== 产物 $APP =="
if [ "$OPEN_APP" = 1 ]; then
  pkill -f "$APP/Contents/MacOS/$APP_NAME" 2>/dev/null || true
  sleep 1
  open "$APP"
  echo "已启动 $APP_NAME"
fi
