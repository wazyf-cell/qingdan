#!/usr/bin/env bash
# HONOR MAG-AN00 验收：只允许 adb install -r 原地升级，禁止 pm clear / uninstall。
#
# 为什么单列成脚本：这台机上有主人的真实清单与课表数据，规矩是「不许清数据」，
# 每次靠手敲命令容易漏掉 firstInstallTime 的前后对比。脚本把「装之前记一次、
# 装之后再记一次、两次必须相同」固化成断言，装不上或数据被动过就直接退出非零。
#
# 用法：
#   bash tool/verify_honor.sh                       # 用默认 APK 路径
#   bash tool/verify_honor.sh path/to/app-release.apk
#
# 前置：HONOR 已插上并授权 USB 调试（adb devices 里能看到 MAG-AN00 或它的序列号）。

set -euo pipefail

PKG="com.qingdan.qingdan"
APK="${1:-build/app/outputs/flutter-apk/app-release.apk}"

if [ ! -f "$APK" ]; then
  echo "找不到 APK：$APK" >&2
  # 版本号必须显式给且高于设备已装版本：不带 --build-number 会从 pubspec.yaml 的
  # `1.0.20+22` 取 versionCode=22，装到已是 2058/2059 的手机上直接被
  # INSTALL_FAILED_VERSION_DOWNGRADE 拒掉。
  echo "先构建：flutter build apk --release --target-platform android-arm64 --build-number=<当前设备 versionCode + 1> --no-pub" >&2
  exit 2
fi

# 1) 找到 HONOR：按型号 MAG-AN00 认；认不到就报错退出（绝不退而求其次去装 Redmi）。
SERIAL=""
while read -r s; do
  [ -z "$s" ] && continue
  if adb -s "$s" shell getprop ro.product.model 2>/dev/null | tr -d '\r' | grep -q "MAG-AN00"; then
    SERIAL="$s"
    break
  fi
done < <(adb devices | awk '/\tdevice$/{print $1}')

if [ -z "$SERIAL" ]; then
  echo "HONOR MAG-AN00 未连接。当前设备：" >&2
  adb devices -l >&2
  exit 3
fi

echo "== 目标设备：$SERIAL =="

# 2) 装之前：记版本与首装时间（首装时间就是「数据是哪天开始的」的锚点）。
BEFORE="$(adb -s "$SERIAL" shell dumpsys package "$PKG" 2>/dev/null || true)"
BEFORE_CODE="$(printf '%s' "$BEFORE" | grep -oE 'versionCode=[0-9]+' | head -1 || true)"
BEFORE_FIRST="$(printf '%s' "$BEFORE" | grep -oE 'firstInstallTime=[0-9-]+ [0-9:]+' | head -1 || true)"
echo "装前：$BEFORE_CODE  $BEFORE_FIRST"

# 3) 原地升级。禁止出现 pm clear / uninstall——本脚本里根本没有这两条。
adb -s "$SERIAL" install -r "$APK"

# 4) 装之后：首装时间必须一字不差，否则说明数据被动过，立刻报错。
AFTER="$(adb -s "$SERIAL" shell dumpsys package "$PKG" 2>/dev/null || true)"
AFTER_CODE="$(printf '%s' "$AFTER" | grep -oE 'versionCode=[0-9]+' | head -1 || true)"
AFTER_FIRST="$(printf '%s' "$AFTER" | grep -oE 'firstInstallTime=[0-9-]+ [0-9:]+' | head -1 || true)"
echo "装后：$AFTER_CODE  $AFTER_FIRST"

if [ -n "$BEFORE_FIRST" ] && [ "$BEFORE_FIRST" != "$AFTER_FIRST" ]; then
  echo "FAIL：firstInstallTime 变了，数据可能被清过（$BEFORE_FIRST -> $AFTER_FIRST）" >&2
  exit 4
fi
echo "PASS：原地升级，firstInstallTime 未变，数据保留。"

# 5) 拉起应用，确认能正常启动（不要求做题，只要不崩）。
adb -s "$SERIAL" shell am start -n "$PKG/com.qingdan.qingdan.MainActivity" >/dev/null 2>&1 || true
sleep 5
adb -s "$SERIAL" shell dumpsys window 2>/dev/null | grep -q "mCurrentFocus.*$PKG" \
  && echo "PASS：应用已在前台。" \
  || echo "WARN：没确认到前台焦点，手动看一眼是否启动成功。"

echo
echo "下一步（10 库链真机验收，需先在手机上 adb reverse）："
echo "  adb -s $SERIAL reverse tcp:18080 tcp:18080   # 本地试卷"
echo "  adb -s $SERIAL reverse tcp:18081 tcp:18081   # 夹具题库"
echo "  adb -s $SERIAL reverse tcp:3427 tcp:3427     # 假模型"
echo "  然后 设置 → AI 与题库 → 答题调试 → 打开答题页 → 开始答题。"
