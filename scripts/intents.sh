#!/bin/bash
printf '%s\n' "$PWD"/Sources/*.swift > "$STAGE/sources"
echo "$STAGE/actions.swiftconstvalues" > "$STAGE/constlist"
processor=$(xcrun --find appintentsmetadataprocessor)
"$processor" --output "$APP/Resources" --module-name UsageReminder \
  --toolchain-dir "$(dirname "$(dirname "$(dirname "$processor")")")" \
  --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
  --platform-family macOS --deployment-target 14.0 --target-triple arm64-apple-macos14.0 \
  --source-file-list "$STAGE/sources" --swift-const-vals-list "$STAGE/constlist" \
  --binary-file "$APP/MacOS/UsageReminder" --compile-time-extraction --deployment-aware-processing
test -d "$APP/Resources/Metadata.appintents"
