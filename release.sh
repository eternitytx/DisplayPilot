#!/bin/sh
# Build a Finder-installable disk image. Pass --preview for an ad-hoc local build.
set -eu
cd "$(dirname "$0")"
case "${1:-}" in
  --preview) preview=yes ;;
  "") preview=no
      : "${DISPLAYPILOT_SIGN_IDENTITY:?Set your Developer ID Application identity}"
      : "${DISPLAYPILOT_NOTARY_PROFILE:?Set your notarytool keychain profile}" ;;
  *) echo 'Usage: sh release.sh [--preview]' >&2; exit 2 ;;
esac
mkdir -p dist
work=$(mktemp -d "$PWD/dist/.release.XXXXXX")
trap 'rm -rf "$work"' EXIT
folder="$work/image"
app="$folder/DisplayPilot.app"
mkdir "$folder"
sh package-app.sh "$app"
name=DisplayPilot-macOS-arm64
if [ "$preview" = no ]; then
  for target in "$app/Contents/Helpers/displaypilot-probe" "$app/Contents/Helpers/displaypilot" "$app"; do
    codesign --force --options runtime --timestamp --sign "$DISPLAYPILOT_SIGN_IDENTITY" "$target"
  done
else
  name="$name-preview"
fi
codesign --verify --deep --strict "$app"
minimum=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$app/Contents/Info.plist")
for exe in "$app/Contents/Helpers/displaypilot-probe" "$app/Contents/MacOS/DisplayPilot" "$app/Contents/Helpers/displaypilot"; do
  [ "$(lipo -archs "$exe")" = arm64 ] || { echo "Expected arm64: $exe" >&2; exit 1; }
  xcrun vtool -show-build "$exe" > "$work/build-version.txt"
  awk -v minimum="$minimum" '$1=="platform" && $2=="MACOS" {mac=1} $1=="minos" && $2==minimum {version=1} END {exit !(mac && version)}' \
    "$work/build-version.txt" || { echo "Deployment target mismatch: $exe" >&2; exit 1; }
  otool -L "$exe" > "$work/dependencies.txt"
  awk 'NR>1 && $1 !~ /^\/System\/Library\/|^\/usr\/lib\// { print "Unexpected dependency: " $0; bad=1 } END {exit bad}' \
    "$work/dependencies.txt"
done
ln -s /Applications "$folder/Applications"
image="$work/$name.dmg"
hdiutil create -quiet -volname DisplayPilot -fs HFS+ -format UDZO -srcfolder "$folder" "$image"
if [ "$preview" = no ]; then
  codesign --force --timestamp --sign "$DISPLAYPILOT_SIGN_IDENTITY" "$image"
  xcrun notarytool submit "$image" --keychain-profile "$DISPLAYPILOT_NOTARY_PROFILE" --wait
  xcrun stapler staple "$image"
  xcrun stapler validate "$image"
  spctl --assess --type open --context context:primary-signature "$image"
fi
hdiutil verify "$image" >/dev/null
(cd "$work" && shasum -a 256 "$name.dmg" > "$name.dmg.sha256")
mv "$image" "$work/$name.dmg.sha256" dist/
echo "$PWD/dist/$name.dmg"
