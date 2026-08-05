#!/bin/bash
set -e

# Configuration
BUILD_DIR="/Users/barriesanders/OpenEmuFinalBuild"
FINAL_APP_DIR="/Users/barriesanders/OpenEmuComplete"
ZIP_ARCHIVE="/Users/barriesanders/.gemini/antigravity/scratch/OpenEmuARM64/OpenEmuARM64_v1.0.0.zip"

echo "--- Recovering C64 Core and Finalizing Assembly ---"

# 1. Extract VICE Core from ZIP (verified arm64)
echo "--- Extracting VICE Core from Archive ---"
mkdir -p "$BUILD_DIR/extracted_cores"
unzip -o "$ZIP_ARCHIVE" "OpenEmuARM64.app/Contents/PlugIns/Cores/VICE.oecoreplugin/*" -d "$BUILD_DIR/extracted_cores"
if [ -d "$BUILD_DIR/extracted_cores/OpenEmuARM64.app/Contents/PlugIns/Cores/VICE.oecoreplugin" ]; then
    cp -R "$BUILD_DIR/extracted_cores/OpenEmuARM64.app/Contents/PlugIns/Cores/VICE.oecoreplugin" "$BUILD_DIR/"
    echo "Successfully recovered VICE.oecoreplugin"
else
    echo "ERROR: Failed to recover VICE core from archive"
fi
rm -rf "$BUILD_DIR/extracted_cores"

# 2. Assemble Final Bundle (assuming components are already in BUILD_DIR)
echo "--- Assembling Final Bundle ---"

if [ -d "$BUILD_DIR/OpenEmuARM64.app" ]; then
    rm -rf "$FINAL_APP_DIR/OpenEmu.app"
    cp -R "$BUILD_DIR/OpenEmuARM64.app" "$FINAL_APP_DIR/OpenEmu.app"
    MAIN_BINARY="OpenEmuARM64"
elif [ -d "$BUILD_DIR/OpenEmu.app" ]; then
    rm -rf "$FINAL_APP_DIR/OpenEmu.app"
    cp -R "$BUILD_DIR/OpenEmu.app" "$FINAL_APP_DIR/"
    MAIN_BINARY="OpenEmu"
else
    echo "ERROR: Could not find OpenEmu.app or OpenEmuARM64.app in $BUILD_DIR"
    exit 1
fi

# 3. Create and Populate Correct Plugin Structure
mkdir -p "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores"
mkdir -p "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Systems"

echo "--- Copying Discovery Cores from DerivedData ---"
DISCOVERY_CORES_DIR="/Users/barriesanders/Library/Developer/Xcode/DerivedData/OpenEmu-gidpwsdhoaovzlaqvhozvdjdlkoo/Build/Products/Release/OpenEmuARM64.app/Contents/PlugIns/Cores"
if [ -d "$DISCOVERY_CORES_DIR" ]; then
    cp -R "$DISCOVERY_CORES_DIR"/*.oecoreplugin "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/" 2>/dev/null || true
fi

echo "---# 4. Pull Custom Built Cores (Mupen64Plus, VICE, PPSSPP, Flycast)"
echo "Overwriting with custom optimized cores..."
cp -Rf "$BUILD_DIR/Mupen64Plus.oecoreplugin" "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/"
cp -Rf "$BUILD_DIR/VICE.oecoreplugin" "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/"
cp -Rf "/Users/barriesanders/Library/Developer/Xcode/DerivedData/PPSSPP-ftazockjzfvepdeltawyuzbjjufi/Build/Products/Release/PPSSPP.oecoreplugin" "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/" 2>/dev/null || true
cp -Rf "/Users/barriesanders/Library/Developer/Xcode/DerivedData/Flycast-gshnwqrpxzibbjdpsbctgdfqdfot/Build/Products/Release/Flycast.oecoreplugin" "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/" 2>/dev/null || true

echo "--- Fixing PPSSPP/Flycast RPATH and Codesign ---"
# Fix PPSSPP
install_name_tool -add_rpath "@loader_path/../../../../../Frameworks" "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/PPSSPP.oecoreplugin/Contents/MacOS/PPSSPP" 2>/dev/null || true
codesign -f -s - "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/PPSSPP.oecoreplugin/Contents/MacOS/PPSSPP" 2>/dev/null || true
# Fix Flycast
install_name_tool -add_rpath "@loader_path/../../../../../Frameworks" "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/Flycast.oecoreplugin/Contents/MacOS/Flycast" 2>/dev/null || true
codesign -f -s - "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/Flycast.oecoreplugin/Contents/MacOS/Flycast" 2>/dev/null || true

echo "--- Moving Systems to PlugIns/Systems ---"
cp -R "$BUILD_DIR"/*.oesystemplugin "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Systems/" 2>/dev/null || true
# Pull newly built Dreamcast system plugin
cp -R "/Users/barriesanders/.gemini/antigravity/scratch/OpenEmuARM64/OpenEmu/build/Release/Dreamcast.oesystemplugin" "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Systems/" 2>/dev/null || true

# 4. Copy Frameworks
echo "--- Ensuring Frameworks are present ---"
mkdir -p "$FINAL_APP_DIR/OpenEmu.app/Contents/Frameworks"
cp -R "$BUILD_DIR"/OpenEmu*.framework "$FINAL_APP_DIR/OpenEmu.app/Contents/Frameworks/" 2>/dev/null || true
cp -R "$BUILD_DIR"/Sparkle.framework "$FINAL_APP_DIR/OpenEmu.app/Contents/Frameworks/" 2>/dev/null || true

# 5. Fix permissions
chmod +x "$FINAL_APP_DIR/OpenEmu.app/Contents/MacOS/$MAIN_BINARY"

echo "=== Assembly Finalized! ==="
echo "Final App location: $FINAL_APP_DIR/OpenEmu.app"
