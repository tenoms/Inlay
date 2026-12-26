#!/bin/zsh
# Runs the app in an iPhone simulator with a made-up chip. Pass a device name or UDID, or use whichever is booted.
# What the chip meets: xcrun simctl spawn <device> notifyutil -p inlay.tag, inlay.reader, or inlay.pass for a reader that only looks at the UID
set -eu
cd "$(dirname "$0")/.."
device="${1:-booted}" app=.build/preview/Inlay.app target="$(uname -m)-apple-ios16.0-simulator" sdk=iphonesimulator
rm -rf "$app"; mkdir -p "$app"
xcrun -sdk $sdk clang -target $target -fobjc-arc -c Tests/Driver.m -o .build/preview/Driver.o
OPTIMIZE=-Onone KEEPER='-DNFCD="none"' Tools/bundle.sh "$app" $sdk $target .build/preview/Driver.o
codesign -s - --force "$app"/Runner.app/PlugIns/*.appex "$app/Runner.app" "$app" 2>/dev/null
xcrun simctl install "$device" "$app"
chmod +x "$(xcrun simctl get_app_container "$device" io.github.tenoms.inlay)"/{keeper,gap}  # which the simulator takes away
xcrun simctl launch --terminate-running-process "$device" io.github.tenoms.inlay
