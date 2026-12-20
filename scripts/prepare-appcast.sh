#!/bin/bash
# Generate a local candidate only. Publish after uploading the matching immutable DMG.
set -euo pipefail
cd "$(dirname "$0")/.."
tools=.build/sparkle-2.11.0/bin
read_key() { /usr/libexec/PlistBuddy -c "Print $1" Info.plist; }
version=$(read_key CFBundleShortVersionString)
build=$(read_key CFBundleVersion)
account=$(read_key CFBundleIdentifier)
dmg="久坐提醒-$version.dmg"
[[ -f "$dmg" && "$version" =~ ^[A-Za-z0-9.-]+$ && "$build" =~ ^[0-9]+$ ]]
[[ "$("$tools/generate_keys" --account "$account" -p)" == "$(read_key SUPublicEDKey)" ]] || {
    echo "Signing key does not match Info.plist" >&2
    exit 1
}
signature=$("$tools/sign_update" --account "$account" -p "$dmg")
"$tools/sign_update" --account "$account" --verify "$dmg" "$signature"
cat > .build/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>UsageReminder</title>
    <item>
      <title>UsageReminder $version</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(read_key LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
      <enclosure url="https://github.com/rainchen88/UsageReminder/releases/download/v$version/UsageReminder-$version.dmg"
        length="$(stat -f%z "$dmg")" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
xmllint --noout .build/appcast.xml
