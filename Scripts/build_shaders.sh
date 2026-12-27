#!/bin/bash
# Compiles Shaders/*.metal into the app's resources. Needs Xcode's Metal Toolchain:
#   xcodebuild -downloadComponent MetalToolchain
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
xcrun metal -c -O2 -mmacosx-version-min=14.0 Shaders/Ripple.metal -o "${WORK}/Ripple.air"
xcrun metallib "${WORK}/Ripple.air" -o Sources/S99StudioApp/Resources/Ripple.metallib
echo "Sources/S99StudioApp/Resources/Ripple.metallib"
