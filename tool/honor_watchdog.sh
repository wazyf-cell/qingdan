#!/usr/bin/env bash
# HONOR MAG-AN00 验收看门狗：设备一插上就自动跑完整套批 4 验收，不用人守着。
#
# 为什么用看门狗而不是反复手敲：主人在忙，要求全自动。设备不在时轮询等待，
# 一旦 `ro.product.model` 出现 MAG-AN00，立即执行 install -r + firstInstallTime
# 比对 + reverse + 拉起，把结果落盘。全程只有 `adb install -r`，绝不 pm clear /
# uninstall（这台机上有主人的真实清单与课表）。
#
# 用法：
#   bash tool/honor_watchdog.sh                       # 用默认 APK
#   bash tool/honor_watchdog.sh path/to/app-release.apk
#   bash tool/honor_watchdog.sh --once               # 只查一次、不轮询（适合配合外部循环）
#
# 输出：结果同时打到 stdout 并写进 .tmp/logs/honor_accept.log。

set -uo pipefail

PKG="com.qingdan.qingdan"
LOG=".tmp/logs/honor_accept.log"
POLL=10
APK=""

for arg in "$@"; do
  case "$arg" in
    --once) POLL=-1 ;;
    -*) continue ;;
    *) APK="$arg" ;;
  esac
done
[ -z "$APK" ] && APK="build/app/outputs/flutter-apk/app-release.apk"

log() { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*" | tee -a "$LOG"; }

find_honor() {
  local s
  while read -r s; do
    [ -z "$s" ] && continue
    if adb -s "$s" shell getprop ro.product.model 2>/dev/null | tr -d '\r' | grep -q 'MAG-AN00'; then
      printf '%s' "$s"
      return 0
    fi
  done < <(adb devices | awk '/\tdevice$/{print $1}')
  return 1
}

run_acceptance() {
  local serial="$1"
  log "== 目标设备：$serial =="

  [ -f "$APK" ] || { log "FAIL：找不到 APK $APK，先构建 2038"; return 2; }

  local before code first
  before="$(adb -s "$serial" shell dumpsys package "$PKG" 2>/dev/null || true)"
  code="$(printf '%s' "$before" | grep -oE 'versionCode=[0-9]+' | head -1 || true)"
  first="$(printf '%s' "$before" | grep -oE 'firstInstallTime=[0-9-]+ [0-9:]+' | head -1 || true)"
  log "装前：${code:-无}  ${first:-无}"

  adb -s "$serial" install -r "$APK"
  local rc=$?
  if [ $rc -ne 0 ]; then log "FAIL：install -r 退出码 $rc"; return 3; fi

  local after code2 first2
  after="$(adb -s "$serial" shell dumpsys package "$PKG" 2>/dev/null || true)"
  code2="$(printf '%s' "$after" | grep -oE 'versionCode=[0-9]+' | head -1 || true)"
  first2="$(printf '%s' "$after" | grep -oE 'firstInstallTime=[0-9-]+ [0-9:]+' | head -1 || true)"
  log "装后：${code2:-无}  ${first2:-无}"

  if [ -n "$first" ] && [ "$first" != "$first2" ]; then
    log "FAIL：firstInstallTime 变了（$first -> $first2），数据可能被动过"; return 4
  fi
  log "PASS：原地升级，firstInstallTime 未变，数据保留。"

  # 10 库链验收要的三条 reverse + 拉起。reverse 已存在时返回非零，忽略即可。
  for p in 18080 18081 3427; do
    adb -s "$serial" reverse "tcp:$p" "tcp:$p" >/dev/null 2>&1 || true
  done
  log "reverse 就绪：18080(试卷) 18081(题库) 3427(假模型)"

  adb -s "$serial" shell am start -n "$PKG/com.qingdan.qingdan.MainActivity" >/dev/null 2>&1 || true
  sleep 5
  if adb -s "$serial" shell dumpsys window 2>/dev/null | grep -q "mCurrentFocus.*$PKG"; then
    log "PASS：应用已在前台。请在设备上走：设置 → AI 与题库 → 答题调试 → 打开答题页 → 开始答题。"
  else
    log "WARN：没确认到前台焦点，手动看一眼是否启动成功。"
  fi
  log "验收已执行完毕。"
  return 0
}

if [ ! -f "$APK" ]; then
  log "WARN：APK 尚未构建（$APK），看门狗会等设备，但执行前需先构建。"
fi

if [ "$POLL" -lt 0 ]; then
  serial="$(find_honor)" && run_acceptance "$serial" || log "本轮仍未检测到 HONOR MAG-AN00。"
  exit $?
fi

log "看门狗启动：每 ${POLL}s 轮询一次 HONOR MAG-AN00（Ctrl+C 停止）。"
while true; do
  if serial="$(find_honor)"; then
    run_acceptance "$serial"
    log "本轮验收结束。如需重跑，请再次执行看门狗。"
    break
  fi
  sleep "$POLL"
done
