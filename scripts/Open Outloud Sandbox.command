#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
scripts/start-sandbox.sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export OUTLOUD_CUSTOMER_LAB=1 OUTLOUD_TEST_LICENSING=1
export OUTLOUD_RESEARCH_API_URL=http://127.0.0.1:48735 OUTLOUD_LICENSE_API_URL=http://127.0.0.1:48734
output="$HOME/Library/Developer/OutloudSandbox/Debug"
xcodebuild -quiet -project outloud.xcodeproj -scheme 'Outloud Sandbox' -configuration Debug -destination 'platform=macOS,arch=arm64' -disableAutomaticPackageResolution CONFIGURATION_BUILD_DIR="$output" build
exec "$output/outloud.app/Contents/MacOS/outloud"
