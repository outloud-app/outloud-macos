#!/bin/bash
# Inspect the extracted candidate before publishing a ZIP or updating Sparkle.
set -eu
app=${1:?Pass the path of the extracted outloud.app}
plist="$app/Contents/Info.plist"
[[ -f "$plist" ]] || { echo "Missing Info.plist" >&2; exit 1; }
failed=0
reject() { echo "BLOCKED — $1" >&2; failed=1; }
read_value() { /usr/bin/plutil -extract "$1" raw -o - "$plist" 2>/dev/null || true; }
[[ $(read_value CFBundleShortVersionString) == 1.0 ]] || reject "Wrong version"
[[ $(read_value CFBundleVersion) == "${OUTLOUD_BUILD_DATE:-$(date +%Y%m%d)}" ]] || reject "Wrong build"
[[ $(read_value LSMinimumSystemVersion) == 14.0 ]] || reject "Check deployment target"
[[ $(read_value OutloudLicenseEnvironment) == live ]] || reject "Wrong license environment"
for name in OutloudLicenseServerURL OutloudResearchServerURL SUFeedURL; do
    url=$(read_value "$name")
    [[ "$url" =~ ^https://[a-zA-Z0-9.-]+\.[a-zA-Z]+(/[^[:space:]]*)?$ && "$url" != *'.local/'* && "$url" != *'.local' && "$url" != *sandbox* ]] || reject "Verify $name"
done
archs=" $(/usr/bin/lipo -archs "$app/Contents/MacOS/outloud") "
[[ "$archs" == *" arm64 "* && "$archs" == *" x86_64 "* ]] || reject "Missing universal executable"
signature=$(/usr/bin/codesign -dv --verbose=4 "$app" 2>&1 || true)
[[ "$signature" == *"Authority=Developer ID Application:"* && "$signature" == *"(runtime)"* && "$signature" == *"Timestamp="* ]] || reject "Developer ID, hardened runtime and secure timestamp required"
/usr/bin/codesign --verify --deep --strict "$app" || reject "Invalid signature"
[[ $failed == 0 ]] || exit 1
/usr/bin/xcrun stapler validate "$app"
/usr/sbin/spctl --assess --type execute --verbose=4 "$app"
echo 'Pass. Separately verify the signer, approved service hosts, Sparkle feed and actual install.'
