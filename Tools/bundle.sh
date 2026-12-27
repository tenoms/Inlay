#!/bin/zsh
# Puts the app together. bundle.sh <app> <sdk> <target> [more for the app's swiftc]
set -eu
app=$1 sdk=$2 target=$3 runner="$1/Runner.app" id=io.github.tenoms.inlay version=1.2.1; shift 3
work=$(mktemp -d /tmp/inlay-bundle.XXXXXX)
trap 'rm -rf "$work"' EXIT
swift() { xcrun -sdk $sdk swiftc ${OPTIMIZE:--O} -wmo -swift-version 5 -parse-as-library -target $target -Xlinker -dead_strip "$@" }
# extension <name> <sources>
extension() { swift -application-extension -module-name $1 -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker Widgets/entitlements.plist "${@:2}" -o "$runner/PlugIns/$1.appex/$1" }
# bundle <folder> <id> <type> <keys as JSON>. The program is called like the folder.
bundle() {
  mkdir -p "$1"/{Base,en,zh-Hans}.lproj
  cp Resources/*.png "$1"
  jq --arg id $2 --arg bin ${1:t:r} --arg type $3 --arg version $version --argjson more "$4" '. + {CFBundleIdentifier: $id, CFBundleExecutable: $bin, CFBundlePackageType: $type, CFBundleShortVersionString: $version, CFBundleVersion: $version} + $more' \
    Resources/info.json | plutil -convert binary1 -o "$1/Info.plist" -
  # The sources are in Chinese, so the English table has all there is to say.
  for table in Localizable AppShortcuts; do
    cp Resources/$table.strings "$1/en.lproj"
    plutil -convert json -o - Resources/$table.strings | jq 'with_entries(.value = .key)' | plutil -convert binary1 -o "$1/zh-Hans.lproj/$table.strings" -
  done
  plutil -convert binary1 -o "$1/Base.lproj/Cards.intentdefinition" Widgets/Cards.intentdefinition
  for language in en zh-Hans; do cp "$1/$language.lproj"/{Localizable,Cards}.strings; done
}

bundle "$app" $id APPL "$(<Resources/app.json)"
bundle "$runner" $id.runner APPL '{"SBAppTags": ["hidden"], "SBLaunchSuspendedAlways": true, "UIBackgroundModes": ["voip"], "CFBundleURLTypes": [{"CFBundleURLSchemes": ["'$id'.runner"]}]}'
bundle "$runner/PlugIns/Cards.appex" $id.runner.cards 'XPC!' '{"NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"}}'
bundle "$runner/PlugIns/Picker.appex" $id.runner.picker 'XPC!' '{"NSExtension": {"NSExtensionPointIdentifier": "com.apple.intents-service", "NSExtensionPrincipalClass": "Picker", "NSExtensionAttributes": {"IntentsSupported": ["PickCardsIntent"]}}}'

xcrun -sdk $sdk clang -target $target -Os ${=KEEPER:-} -Wall -Wextra -Werror Sources/Radio/keeper.c -o "$app/keeper" &
xcrun -sdk $sdk clang -target $target -Os -Wall -Wextra -Werror -fobjc-arc -framework QuartzCore -framework CoreGraphics Sources/App/gap.m -o "$app/gap" &
# SpringBoard starts apps for calls after a reboot only if they say that they were made for iOS 14 or older.
{ swift -module-name Runner Widgets/Runner.swift Sources/App/{System,Gap}.swift Sources/Radio/Desk.swift Sources/Core/*.swift -o "$runner/Runner"
  xcrun vtool -set-build-version ${${sdk/iphonesimulator/iossim}/iphoneos/ios} 16.0 14.0 -replace -output "$runner/Runner" "$runner/Runner"; } &
extension Cards Widgets/{Widgets,Intent}.swift Sources/App/Card.swift Sources/Core/*.swift &
extension Picker Widgets/{Picker,Intent}.swift Sources/Core/*.swift &

# Shortcuts reads about the actions in a file, made from what the compiler finds out about these types.
echo '["AppIntent", "AppEntity", "EntityQuery", "AppShortcutsProvider"]' > "$work/protocols"
swift -module-name Inlay -import-objc-header Sources/Radio/NFC.h -emit-const-values-path "$work/values" -Xfrontend -const-gather-protocols-file -Xfrontend "$work/protocols" Sources/*/*.swift "$@" -o "$app/Inlay"
print -l Sources/*/*.swift > "$work/sources"; echo "$work/values" > "$work/lists"
xcrun -sdk $sdk appintentsmetadataprocessor --output "$app" --module-name Inlay --target-triple $target --platform-family iOS --deployment-target 16.0 \
    --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" --sdk-root "$(xcrun -sdk $sdk --show-sdk-path)" --xcode-version "$(xcodebuild -version | sed -n 's/^Build version //p')" \
    --source-file-list "$work/sources" --swift-const-vals-list "$work/lists" --binary-file "$app/Inlay" --compile-time-extraction --force 2>/dev/null
wait
