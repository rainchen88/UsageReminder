#!/bin/bash
# Source from build.sh. Always compile the extension. Embed only with a provisioned app.
WIDGET="$STAGE/UsageWidget.appex"
mkdir -p "$WIDGET/Contents/MacOS"
cp Widget/Info.plist "$WIDGET/Contents/"
for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -swift-version 5 -application-extension -target "$arch-apple-macos14.0" \
    Widget/UsageWidget.swift -o "$STAGE/widget-$arch"
done
lipo -create "$STAGE/widget-arm64" "$STAGE/widget-x86_64" -output "$WIDGET/Contents/MacOS/UsageWidget"
if [[ -n "${REMINDER_IDENTITY:-}" ]]; then
  : "${REMINDER_APP_PROFILE:?}" "${REMINDER_WIDGET_PROFILE:?}" "${REMINDER_ENTITLEMENTS:?}" "${REMINDER_WIDGET_ENTITLEMENTS:?}"
  cp "$REMINDER_APP_PROFILE" "$APP/embedded.provisionprofile"
  cp "$REMINDER_WIDGET_PROFILE" "$WIDGET/Contents/embedded.provisionprofile"
  mkdir -p "$APP/PlugIns"
  codesign --force --options runtime --sign "$REMINDER_IDENTITY" --entitlements "$REMINDER_WIDGET_ENTITLEMENTS" "$WIDGET"
  mv "$WIDGET" "$APP/PlugIns/"
fi
