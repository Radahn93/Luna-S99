#!/bin/bash
# Packs build/Luna.app into a disk image. Run Scripts/build_app.sh first.
#   Scripts/build_dmg.sh [output folder] [app]
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="${2:-${PROJECT_DIR}/build/Luna.app}"
OUT="${1:-${PROJECT_DIR}/build}"
[ -d "${APP}" ] || { echo "No app at ${APP}. Run Scripts/build_app.sh first." >&2; exit 1; }
codesign --verify --deep --strict "${APP}"
VERSION="$(defaults read "${APP}/Contents/Info" CFBundleShortVersionString)"
DMG="${OUT}/Luna-${VERSION}.dmg"
VOLUME="Luna"

WORK="$(mktemp -d)"
DEVICE=""
cleanup() { [ -z "${DEVICE}" ] || hdiutil detach "${DEVICE}" -quiet -force || true; rm -rf "${WORK}"; }
trap cleanup EXIT

mkdir -p "${OUT}" "${WORK}/content/.background"
ditto "${APP}" "${WORK}/content/Luna.app"
ln -s /Applications "${WORK}/content/Applications"
cp "${PROJECT_DIR}/Scripts/dmg/首次打开.txt" "${WORK}/content/"
swift "${PROJECT_DIR}/Scripts/dmg/background.swift" "${WORK}/content/.background/background.tiff"

hdiutil create -quiet -volname "${VOLUME}" -srcfolder "${WORK}/content" -fs HFS+ -format UDRW -ov "${WORK}/draft.dmg"
MOUNTED="$(hdiutil attach -readwrite -noverify -noautoopen "${WORK}/draft.dmg")"
DEVICE="$(echo "${MOUNTED}" | awk 'NR == 1 { print $1 }')"
MOUNT="$(echo "${MOUNTED}" | sed -n 's|.*\(/Volumes/.*\)$|\1|p' | head -1)"

# Finder remembers where the icons lie. Without permission to control it the image still works, only plainer.
osascript >/dev/null <<EOF || echo "    Finder could not be asked to arrange the window; the image is plain."
tell application "Finder"
    tell disk "$(basename "${MOUNT}")"
        open
        set theWindow to container window
        set current view of theWindow to icon view
        set toolbar visible of theWindow to false
        set statusbar visible of theWindow to false
        set bounds of theWindow to {200, 160, 840, 608}
        set theOptions to icon view options of theWindow
        set arrangement of theOptions to not arranged
        set icon size of theOptions to 112
        set text size of theOptions to 13
        set background picture of theOptions to file ".background:background.tiff"
        set position of item "Luna.app" of theWindow to {160, 195}
        set position of item "Applications" of theWindow to {480, 195}
        set position of item "首次打开.txt" of theWindow to {320, 335}
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF
sync
hdiutil detach "${DEVICE}" -quiet
DEVICE=""
rm -f "${DMG}"
hdiutil convert -quiet "${WORK}/draft.dmg" -format UDZO -imagekey zlib-level=9 -o "${DMG}"
hdiutil verify -quiet "${DMG}"
( cd "${OUT}" && shasum -a 256 "$(basename "${DMG}")" > SHA256SUMS.txt )
echo "${DMG}"
