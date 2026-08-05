#!/bin/bash

# Configuration
WORKSPACE="OpenEmu.xcworkspace"
SCHEME="Flycast"
HELPER_PATH="$HOME/OpenEmuComplete/OpenEmu.app/Contents/MacOS/OpenEmuHelperApp"
APP_PATH="$HOME/OpenEmuComplete/OpenEmu.app/Contents/MacOS/OpenEmuARM64"
ENTITLEMENTS="$HOME/jit.entitlements"

echo "------------------------------------------------"
echo "Step 1: Rebuilding Flycast core..."
echo "------------------------------------------------"
xcodebuild -workspace "$WORKSPACE" -scheme "$SCHEME" -configuration Debug ARCHS=arm64 ONLY_ACTIVE_ARCH=NO HEADER_SEARCH_PATHS="$(pwd)/Flycast-Core/flycast/core $(pwd)/Flycast-Core/flycast/core/rend $(pwd)/Flycast-Core/flycast/core/deps/nowide/include $(pwd)/Flycast-Core/flycast/core/deps/glm"

if [ $? -ne 0 ]; then
    echo "ERROR: Build failed!"
    exit 1
fi

echo "------------------------------------------------"
echo "Step 2: Re-signing HelperApp with JIT entitlements..."
echo "------------------------------------------------"
codesign --force --sign - --entitlements "$ENTITLEMENTS" --options runtime "$HELPER_PATH"

if [ $? -ne 0 ]; then
    echo "ERROR: Code signing failed!"
    exit 1
fi

echo "------------------------------------------------"
echo "Step 3: Launching OpenEmu..."
echo "------------------------------------------------"
"$APP_PATH"
