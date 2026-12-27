#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Luna"
# Kept from when the app was called S99 Studio: permissions and settings hang on it. So do the names of program and targets.
BUNDLE_ID="com.s99studio.app"
# Pass a folder to build somewhere other than ./build
BUILD_DIR="${1:-${PROJECT_DIR}/build}"
FINAL_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
STAGING_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGING_DIR}"' EXIT
APP_BUNDLE="${STAGING_DIR}/${APP_NAME}.app"
ARTWORK_SOURCE="${PROJECT_DIR}/S99ProRanni_HD_实拍配色.png"
ARTWORK="${PROJECT_DIR}/Sources/S99StudioApp/Resources/S99Keyboard.png"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

cd "${PROJECT_DIR}"

if pgrep -f "${FINAL_BUNDLE}/Contents/MacOS/" >/dev/null; then
    echo "${APP_NAME} is running from ${FINAL_BUNDLE}. Quit it first, then build again." >&2
    exit 1
fi

# The app needs the picture at half the size of the original artwork.
if [ "${ARTWORK_SOURCE}" -nt "${ARTWORK}" ]; then
    echo "==> Updating keyboard artwork..."
    sips -Z 3962 "${ARTWORK_SOURCE}" --out "${ARTWORK}" >/dev/null
fi

echo "==> Running unit tests..."
swift test

# One binary for Intel and Apple silicon. Built outside the home folder: the compiler writes the path into the
# program, and a published app should not tell the name of whoever built it.
SCRATCH="/private/tmp/s99-studio-release"
# Two builds at once would write into the same folder.
LOCK="${SCRATCH}.lock"
if ! (set -o noclobber; echo $$ > "${LOCK}") 2>/dev/null; then
    if kill -0 "$(cat "${LOCK}")" 2>/dev/null; then echo "Another build is running (process $(cat "${LOCK}"))." >&2; exit 1; fi
    echo $$ > "${LOCK}"
fi
trap 'rm -rf "${STAGING_DIR}" "${LOCK}"' EXIT
SLICES=()
for ARCH in x86_64 arm64; do
    echo "==> Building release binary for ${ARCH}..."
    swift build -c release --arch "${ARCH}" --scratch-path "${SCRATCH}" \
        -Xswiftc -file-prefix-map -Xswiftc "${PROJECT_DIR}=." -Xswiftc -debug-prefix-map -Xswiftc "${PROJECT_DIR}=."
    SLICES+=("${SCRATCH}/${ARCH}-apple-macosx/release/S99Studio")
done
BIN_PATH="${STAGING_DIR}/S99Studio"
lipo -create "${SLICES[@]}" -output "${BIN_PATH}"
lipo "${BIN_PATH}" -verify_arch x86_64 arm64
if strings -a "${BIN_PATH}" | grep -F "${HOME}" >/dev/null; then
    echo "The program still contains ${HOME}." >&2
    exit 1
fi

echo "==> Packaging ${APP_NAME}.app..."
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
cp "${BIN_PATH}" "${MACOS_DIR}/S99Studio"
chmod +x "${MACOS_DIR}/S99Studio"
if [ -d "${PROJECT_DIR}/Sources/S99StudioApp/Resources" ]; then
    cp -R "${PROJECT_DIR}/Sources/S99StudioApp/Resources/." "${RESOURCES_DIR}/"
fi

# Layered icon (edit it in Icon Composer). Xcode turns it into Liquid Glass for macOS 26 and a flat
# AppIcon.icns for older systems; without Xcode the flat copy next to it is used everywhere.
ICON_DIR="${PROJECT_DIR}/Icon"
if xcrun actool "${ICON_DIR}/AppIcon.icon" --compile "${RESOURCES_DIR}" --app-icon AppIcon \
    --platform macosx --target-device mac --minimum-deployment-target 14.0 \
    --output-partial-info-plist "${STAGING_DIR}/icon.plist" >"${STAGING_DIR}/actool.log" 2>&1 \
    && [ -f "${RESOURCES_DIR}/Assets.car" ] && [ -f "${RESOURCES_DIR}/AppIcon.icns" ]; then
    :
else
    echo "    Could not compile the layered icon (needs Xcode 26); using the flat one."
    rm -f "${RESOURCES_DIR}/Assets.car"
    cp "${ICON_DIR}/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi

# The build number only ever goes up, also where the version started again: 1.0.0 comes after the private 1.9.7.
cat << EOF > "${CONTENTS_DIR}/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>S99Studio</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.1</string>
    <key>CFBundleVersion</key>
    <string>30</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Liu。仅限非商业使用（PolyForm Noncommercial 1.0.0）</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSInputMonitoringUsageDescription</key>
    <string>Luna 需要「输入监控」权限以访问 VGN S99 键盘的 0xFF1C:0x0092 硬件 HID 控制接口（读取电量、修改灯光与按键配置）。</string>
</dict>
</plist>
EOF

# macOS ties permissions to the signature. With a fixed local certificate they survive updates; without
# one every build counts as a new app.
SIGN_NAME="S99 Studio Local Signing"
SIGN_ID="$(security find-identity -p codesigning | awk -v name="\"${SIGN_NAME}\"" 'index($0, name) { print $2; exit }')"
if [ -n "${SIGN_ID}" ]; then
    echo "==> Signing ${APP_NAME}.app with the local certificate..."
    codesign --force --deep --timestamp=none --sign "${SIGN_ID}" "${APP_BUNDLE}"
else
    echo "==> Ad-hoc code signing ${APP_NAME}.app..."
    codesign --force --deep --sign - "${APP_BUNDLE}"
fi

mkdir -p "${BUILD_DIR}"
rm -rf "${FINAL_BUNDLE}"
mv "${APP_BUNDLE}" "${FINAL_BUNDLE}"

echo "==> Done! App bundle created at:"
echo "    ${FINAL_BUNDLE}"
