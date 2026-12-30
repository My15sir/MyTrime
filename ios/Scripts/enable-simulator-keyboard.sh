#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# 在模拟器里把 MyTrime 设为唯一启用的键盘（仅供 UI 测试，会重启该模拟器）。
# 用法：enable-simulator-keyboard.sh <udid>；调用前需已安装 MyTrime.app。

set -euo pipefail
UDID="${1:?用法: $0 <udid>}"

xcrun simctl spawn "${UDID}" defaults write -g AppleKeyboards -array "com.my15sir.mytrime.keyboard"
xcrun simctl spawn "${UDID}" defaults write -g AppleKeyboardsExpanded -int 1
xcrun simctl spawn "${UDID}" defaults write com.apple.keyboard.preferences KeyboardLastUsed \
  -string "com.my15sir.mytrime.keyboard"
for key in DidShowContinuousPathIntroduction DidShowGestureKeyboardIntroduction \
  KeyboardDidShowProductivityTutorial DidShowInternationalInfoIntroduction; do
  xcrun simctl spawn "${UDID}" defaults write -g "${key}" -bool true
done
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false

xcrun simctl shutdown "${UDID}"
xcrun simctl boot "${UDID}"
xcrun simctl bootstatus "${UDID}" -b >/dev/null
xcrun simctl spawn "${UDID}" defaults read -g AppleKeyboards
