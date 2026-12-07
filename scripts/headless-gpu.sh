#!/usr/bin/env bash
# 无显示器开发会话：weston（VNC + GPU 渲染）+ FlClash。
#
# 用法：
#   scripts/headless-gpu.sh start [debug|release] [rdp|vnc]
#   scripts/headless-gpu.sh restart [debug|release]   重新构建后重启应用，不断开 VNC/RDP
#   scripts/headless-gpu.sh stop
#   scripts/headless-gpu.sh status
#
# 默认 rdp：端口 3390，macOS 用 Windows App（原 Microsoft Remote Desktop）连，
# Windows 用 mstsc 连；用户名 flclash，密码见 /root/.weston-vnc-pass。
# vnc 模式：端口 5902，客户端必须支持 RSA-AES（RealVNC、TigerVNC），
# macOS 自带的「屏幕共享」不支持该认证方式。
# 与 Xvfb + x11vnc 的 5901 互不影响。
set -euo pipefail

DISPLAY_USER=${DISPLAY_USER:-flclash}
RUNTIME_DIR=/run/user/1100
WAYLAND_SOCKET=wayland-fl
VNC_PORT=${VNC_PORT:-5902}
RDP_PORT=${RDP_PORT:-3390}
BACKEND=${BACKEND:-rdp}
REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)

run_as_user() {
  su "$DISPLAY_USER" -s /bin/bash -c "$*"
}

start_weston() {
  local backend=$1
  if pgrep -x weston >/dev/null; then
    return
  fi
  mkdir -p "$RUNTIME_DIR"
  chown "$DISPLAY_USER" "$RUNTIME_DIR"
  chmod 700 "$RUNTIME_DIR"
  local args
  case "$backend" in
    vnc)
      args="--backend=vnc --renderer=gl --xwayland --width=1600 --height=1000 \
        --port=$VNC_PORT --disable-transport-layer-security"
      ;;
    *)
      args="--backend=rdp --renderer=gl --xwayland --width=1600 --height=1000 \
        --port=$RDP_PORT --rdp-tls-cert=/etc/weston/rdp-cert.pem \
        --rdp-tls-key=/etc/weston/rdp-key.pem"
      ;;
  esac
  run_as_user "export XDG_RUNTIME_DIR=$RUNTIME_DIR; setsid nohup weston \
    $args --idle-time=0 \
    --socket=$WAYLAND_SOCKET > /tmp/weston.log 2>&1 < /dev/null &"
  for _ in $(seq 1 50); do
    [ -S "$RUNTIME_DIR/$WAYLAND_SOCKET" ] && break
    sleep 0.2
  done
  # 触发并等待 Xwayland
  for _ in $(seq 1 30); do
    if run_as_user "export XDG_RUNTIME_DIR=$RUNTIME_DIR; DISPLAY=:0 xdpyinfo >/dev/null 2>&1"; then
      break
    fi
    sleep 0.3
  done
  if ! grep -q 'GL renderer: Mesa' /tmp/weston.log 2>/dev/null; then
    echo "weston 没有用上 GL 渲染，检查 /tmp/weston.log" >&2
  fi
}

start_app() {
  local bundle=$1
  local pattern="build/linux/x64/$bundle/bundle/FlClash"
  if pgrep -f "^\./$pattern$" >/dev/null; then
    echo "$bundle 已经在运行"
    return
  fi
  # FlClash 跑在 weston 的 Xwayland 上：Wayland 原生下点击收不到，X11 路径与 Xvfb 一致。
  run_as_user "export XDG_RUNTIME_DIR=$RUNTIME_DIR; export DISPLAY=:0; \
    export GDK_BACKEND=x11; cd $REPO_DIR; \
    setsid nohup ./$pattern > /tmp/flclash-wl.log 2>&1 < /dev/null &"
}

stop_app() {
  pkill -f "^\./build/linux/x64/debug/bundle/FlClash$" 2>/dev/null || true
  pkill -f "^\./build/linux/x64/release/bundle/FlClash$" 2>/dev/null || true
}

stop_all() {
  stop_app
  pkill -x weston 2>/dev/null || true
}

# 只重启应用，weston 与 VNC/RDP 会话保持不动，远端客户端不会断开。
restart_app() {
  local bundle=$1
  stop_app
  for _ in $(seq 1 20); do
    pgrep -f "^\./build/linux/x64/(debug|release)/bundle/FlClash$" >/dev/null || break
    sleep 0.2
  done
  start_app "$bundle"
}

print_status() {
  local pid
  pid=$(pgrep -f "^\./build/linux/x64/(debug|release)/bundle/FlClash$" | head -1 || true)
  if pgrep -x weston >/dev/null; then
    local port
    port=$(pgrep -a weston | grep -o -- '--port=[0-9]*' | head -1 | cut -d= -f2)
    echo "weston: 运行中 (端口 ${port:-未知})"
  else
    echo "weston: 未运行"
  fi
  if [ -n "${pid:-}" ]; then
    echo "FlClash: pid=$pid"
    pidstat -p "$pid" 1 2 | tail -1
  else
    echo "FlClash: 未运行"
  fi
}

case "${1:-}" in
  start)
    BACKEND="${3:-rdp}"
    start_weston "$BACKEND"
    start_app "${2:-debug}"
    print_status
    ;;
  restart)
    # 重新构建之后用它，weston 不重启，VNC/RDP 客户端保持连接。
    if ! pgrep -x weston >/dev/null; then
      echo "weston 没有运行，先 start" >&2
      exit 1
    fi
    start_weston "${3:-vnc}"
    restart_app "${2:-debug}"
    print_status
    ;;
  stop)
    stop_all
    ;;
  status)
    print_status
    ;;
  *)
    echo "用法: $0 {start [debug|release] [rdp|vnc]|restart [debug|release]|stop|status}" >&2
    exit 1
    ;;
esac
