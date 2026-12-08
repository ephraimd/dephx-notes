#!/bin/sh
# Rebuilds the logo files and the app's icon and logo images from scripts/brand/make_logo.py.
# Run from anywhere; needs only macOS's own python3 and swift.
set -eu
root="$(cd "$(dirname "$0")/../.." && pwd)"
brand="$root/design/brand"
assets="$root/apple/DephxNotes/Assets.xcassets"
render="$root/scripts/brand/render_png.swift"

python3 "$root/scripts/brand/make_logo.py"

swift "$render" "$brand/app-icon.svg" "$assets/AppIcon.appiconset/AppIcon.png" 1024 opaque
swift "$render" "$brand/logo-mark-white.svg" "$assets/AppIcon.appiconset/AppIcon-Dark.png" 1024
swift "$render" "$brand/logo-mark-tinted.svg" "$assets/AppIcon.appiconset/AppIcon-Tinted.png" 1024
swift "$render" "$brand/app-icon.svg" "$brand/app-icon.png" 1024 opaque
cp "$brand/logo-mark.svg" "$assets/LogoMark.imageset/LogoMark.svg"
echo "Updated $assets"
