#!/bin/zsh
# Makes Inlay.tipa.
set -eu
cd "$(dirname "$0")"
Tests/run.sh
mkdir -p .build
stage=$(mktemp -d .build/pack.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Payload/Inlay.app"
# What the linker has to know of Apple's libraries, from the functions in the header.
for library in PN548_API:NFDriver 'nfshared:NF(Data|Log)' NFC_Comet:phLibNfc; do
  symbols=$(grep -oE "\b${library#*:}\w*\(" Sources/Radio/NFC.h | sort -u | sed 's/^/_/; s/($/, /' | tr -d '\n')
  print -r -- "--- !tapi-tbd
tbd-version: 4
targets: [ arm64-ios ]
install-name: '/usr/lib/lib${library%:*}.dylib'
exports: [ { targets: [ arm64-ios ], symbols: [ $symbols ] } ]
..." > "$stage/lib${library%:*}.tbd"
done
Tools/bundle.sh "$app" iphoneos arm64-apple-ios16.0 "$stage"/*.tbd
extensions=("$app"/Runner.app/PlugIns/{Cards.appex/Cards,Picker.appex/Picker})
strip -x "$app"/{Inlay,keeper,gap,Runner.app/Runner} $extensions
ldid -SWidgets/entitlements.plist $extensions
ldid -SResources/entitlements.plist "$app"/{Inlay,keeper,gap,Runner.app/Runner}
rm -f Inlay.tipa
(cd "$stage" && zip -qr "$OLDPWD/Inlay.tipa" Payload)
ls -lh Inlay.tipa
