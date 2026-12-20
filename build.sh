#!/bin/bash
# 久坐提醒 · 构建脚本（通用二进制：Apple Silicon + Intel）
# 用法：cd 到本目录后执行 ./build.sh
set -euo pipefail
cd "$(dirname "$0")"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
SPARKLE="$PWD/.build/sparkle-2.11.0"
FRAMEWORKS="$SPARKLE/Sparkle.xcframework/macos-arm64_x86_64"
if [[ ! -d "$FRAMEWORKS/Sparkle.framework" ]]; then
  mkdir -p .build
  curl -fLsS --retry 2 https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip -o .build/sparkle.zip
  echo "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15  .build/sparkle.zip" | shasum -a 256 -c -
  ditto -xk .build/sparkle.zip "$SPARKLE"
fi
FLAGS=(-F "$FRAMEWORKS" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)

APP="$STAGE/久坐提醒.app/Contents"
echo "生成图标..."
mkdir -p Assets/AppIcon.iconset
swift scripts/Icon.swift "$STAGE/Icon.png"
for spec in "16:16" "32:16x16@2x" "32:32" "64:32x32@2x" "128:128" "256:128x128@2x" "256:256" "512:256x256@2x" "512:512"; do
  size="${spec%%:*}"; name="${spec##*:}"
  sips -z "$size" "$size" "$STAGE/Icon.png" --out "Assets/AppIcon.iconset/icon_${name}.png" >/dev/null
done
cp "$STAGE/Icon.png" Assets/AppIcon.iconset/icon_512x512@2x.png
iconutil -c icns Assets/AppIcon.iconset -o Assets/AppIcon.icns

echo "编译 arm64..."
echo '["AppIntent","AppShortcutsProvider","AppEntity","AppEnum"]' > "$STAGE/protocols"
swiftc "${FLAGS[@]}" -O -swift-version 5 -module-name UsageReminder -whole-module-optimization -emit-const-values-path "$STAGE/actions.swiftconstvalues" -Xfrontend -const-gather-protocols-file -Xfrontend "$STAGE/protocols" -target arm64-apple-macos14.0 "$PWD"/Sources/*.swift \
  -o "$STAGE/UsageReminder-arm64" -framework Cocoa -framework IOKit

echo "编译 x86_64..."
swiftc "${FLAGS[@]}" -O -swift-version 5 -module-name UsageReminder -target x86_64-apple-macos14.0 Sources/*.swift \
  -o "$STAGE/UsageReminder-x86_64" -framework Cocoa -framework IOKit

echo "合并通用二进制并打包..."
mkdir -p "$APP/MacOS" "$APP/Resources"
lipo -create "$STAGE/UsageReminder-arm64" "$STAGE/UsageReminder-x86_64" \
  -output "$APP/MacOS/UsageReminder"
mkdir -p "$APP/Frameworks"
ditto "$FRAMEWORKS/Sparkle.framework" "$APP/Frameworks/Sparkle.framework"
cp "$SPARKLE/LICENSE" "$APP/Resources/Sparkle-LICENSE"
cp Info.plist "$APP/Info.plist"
cp Assets/AppIcon.icns "$APP/Resources/AppIcon.icns"
# 应用名多语言（英文系统显示 UsageReminder）
ditto Resources/en.lproj "$APP/Resources/en.lproj"
ditto Resources/zh-Hans.lproj "$APP/Resources/zh-Hans.lproj"

python3 scripts/ambience.py "$APP/Resources"
source scripts/intents.sh
source scripts/widgets.sh
echo "签名..."
xattr -cr "$STAGE/久坐提醒.app"
if [[ -n "${REMINDER_IDENTITY:-}" ]]; then
  codesign --force --options runtime --sign "$REMINDER_IDENTITY" --entitlements "$REMINDER_ENTITLEMENTS" "$STAGE/久坐提醒.app"
else
  codesign --force --deep --sign - "$STAGE/久坐提醒.app"
fi
codesign --verify --strict --deep "$STAGE/久坐提醒.app"

echo "打包 DMG（拖动安装盘）..."
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
DMG="久坐提醒-$VERSION.dmg"
mkdir "$STAGE/dmg"
mv "$STAGE/久坐提醒.app" "$STAGE/dmg/久坐提醒.app"
xattr -cr "$STAGE/dmg/久坐提醒.app"
codesign --verify --strict --deep "$STAGE/dmg/久坐提醒.app"
ln -s /Applications "$STAGE/dmg/Applications"
hdiutil create -volname "久坐提醒" -srcfolder "$STAGE/dmg" -ov -format UDZO "$DMG" >/dev/null

rm -rf "久坐提醒.app"
mv "$STAGE/dmg/久坐提醒.app" "久坐提醒.app"
xattr -cr "久坐提醒.app"
codesign --verify --strict --deep "久坐提醒.app"
file "久坐提醒.app/Contents/MacOS/UsageReminder"
echo "Built $DMG"
