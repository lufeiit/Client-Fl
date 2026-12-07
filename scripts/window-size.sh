#!/usr/bin/env bash
# 调整本机 FlClash 窗口大小（weston 下窗口没有标题栏，拖不动边）。
# 用法: ./scripts/window-size.sh [宽] [高]   默认 1280 880
set -euo pipefail
W=${1:-1280}
H=${2:-880}
best=""
best_area=0
for id in $(sudo -u flclash env DISPLAY=:0 xdotool search --class FlClash 2>/dev/null); do
  geo=$(sudo -u flclash env DISPLAY=:0 xdotool getwindowgeometry "$id" 2>/dev/null | awk '/Geometry/{print $2}')
  [ -z "$geo" ] && continue
  w=${geo%x*}; h=${geo#*x}
  area=$((w * h))
  if [ "$area" -gt "$best_area" ]; then best="$id"; best_area=$area; fi
done
if [ -z "$best" ]; then
  echo "没有找到 FlClash 窗口" >&2
  exit 1
fi
sudo -u flclash env DISPLAY=:0 xdotool windowsize "$best" "$W" "$H"
sleep 0.3
sudo -u flclash env DISPLAY=:0 xdotool getwindowgeometry "$best" | tail -1
