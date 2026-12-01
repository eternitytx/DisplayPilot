#!/bin/sh
set -eu
cd "$(dirname "$0")"
test "$#" = 1 || { echo "Usage: sh package-app.sh /absolute/output/DisplayPilot.app" >&2; exit 1; }
dst="$1"
case "$dst" in /*/DisplayPilot.app) ;; *) echo "Expected absolute path ending in DisplayPilot.app" >&2; exit 1;; esac
test ! -e "$dst" || { echo "Destination exists: $dst" >&2; exit 1; }
sh build.sh
bin=$(sh build.sh --show-bin-path)
stage=$(mktemp -d "$bin/bundle.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/DisplayPilot.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
cp "$bin/PilotMenu" "$app/Contents/MacOS/DisplayPilot"
cp "$bin/displaypilot" "$app/Contents/Helpers/displaypilot"
cp "$bin/displaypilot-probe" "$app/Contents/Helpers/displaypilot-probe"
iconset="$stage/DisplayPilot.iconset"
mkdir "$iconset"
sips -s format png Resources/DisplayPilot.svg --out "$stage/icon.png" >/dev/null
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    pixels=$((size * scale))
    suffix=
    if [ "$scale" = 2 ]; then suffix=@2x; fi
    sips -z "$pixels" "$pixels" "$stage/icon.png" --out "$iconset/icon_${size}x${size}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/DisplayPilot.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.local.displaypilot</string>
<key>CFBundleIconFile</key><string>DisplayPilot.icns</string>
<key>CFBundleName</key><string>DisplayPilot</string>
<key>CFBundleDisplayName</key><string>DisplayPilot</string>
<key>CFBundleExecutable</key><string>DisplayPilot</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.3.7</string>
<key>CFBundleVersion</key><string>14</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
# SwiftPM can emit build-machine toolchain search paths even for system-only dependencies.
for exe in "$app/Contents/MacOS/DisplayPilot" "$app"/Contents/Helpers/*; do
  otool -l "$exe" > "$stage/load-commands.txt"
  awk '$1 == "cmd" && $2 == "LC_RPATH" {getline; getline; sub(/^ *path /, ""); sub(/ \(offset [0-9]+\)$/, ""); print}' \
    "$stage/load-commands.txt" > "$stage/rpaths.txt"
  while IFS= read -r rpath; do
    case "$rpath" in
      */Toolchains/*.xctoolchain/*|*/CommandLineTools/usr/lib/swift*)
        install_name_tool -delete_rpath "$rpath" "$exe" ;;
    esac
  done < "$stage/rpaths.txt"
done
codesign -f -s - --timestamp=none "$app/Contents/Helpers/displaypilot-probe"
codesign -f -s - --timestamp=none "$app/Contents/Helpers/displaypilot"
codesign -f -s - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
mkdir -p "$(dirname "$dst")"
ditto "$app" "$dst"
codesign --verify --deep --strict "$dst"
