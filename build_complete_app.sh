#!/bin/bash
set -e

# Configuration
WORKSPACE="/Users/barriesanders/.gemini/antigravity-ide/scratch/OpenEmuARM64/OpenEmu-metal.xcworkspace"
MAIN_PROJECT="/Users/barriesanders/.gemini/antigravity-ide/scratch/OpenEmuARM64/OpenEmu/OpenEmu.xcodeproj"
CORE_PROJECT="/Users/barriesanders/.gemini/antigravity-ide/scratch/OpenEmuARM64/Mupen64Plus/Mupen64Plus.xcodeproj"
BUILD_DIR="/Users/barriesanders/OpenEmuFinalBuild"
FINAL_APP_DIR="/Users/barriesanders/OpenEmuComplete"
ZIP_ARCHIVE="/Users/barriesanders/.gemini/antigravity-ide/scratch/OpenEmuARM64/OpenEmuARM64_v1.0.0.zip"
ARCH="arm64"
CONFIG="Debug"

echo "=== Starting Complete OpenEmu Build with C64 Support ==="

mkdir -p "$BUILD_DIR"
mkdir -p "$FINAL_APP_DIR"

# 1. Build Workspace Schemes (Core Frameworks and Main App)
SCHEMES=("OpenEmuBase" "OpenEmuSystem" "OpenEmuKit" "OpenEmuShaders" "OpenEmu")

for scheme in "${SCHEMES[@]}"; do
    echo "--- Building Scheme: $scheme ---"
    xcodebuild -workspace "$WORKSPACE" \
               -scheme "$scheme" \
               -configuration "$CONFIG" \
               -sdk macosx \
               ARCHS="$ARCH" \
               CODE_SIGNING_REQUIRED=NO \
               CODE_SIGN_IDENTITY="" \
               CODE_SIGNING_ALLOWED=NO \
               CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
               -quiet
done

# 2. Build All System Plugins (including Commodore 64)
echo "--- Building All System Plugins ---"
xcodebuild -project "$MAIN_PROJECT" \
           -scheme "Build SystemPlugins" \
           -configuration "$CONFIG" \
           -sdk macosx \
           ARCHS="$ARCH" \
           CODE_SIGNING_REQUIRED=NO \
           CODE_SIGN_IDENTITY="" \
           CODE_SIGNING_ALLOWED=NO \
           CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
           -quiet

# 3. Build Mupen64Plus Core
echo "--- Building Scheme: Mupen64Plus ---"
xcodebuild -project "$CORE_PROJECT" \
           -scheme "Mupen64Plus" \
           -configuration "$CONFIG" \
           -sdk macosx \
           ARCHS="$ARCH" \
           CODE_SIGNING_REQUIRED=NO \
           CODE_SIGN_IDENTITY="" \
           CODE_SIGNING_ALLOWED=NO \
           CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
           -quiet

# 4. Extract VICE Core from ZIP (since source is missing)
echo "--- Extracting VICE Core from Archive ---"
unzip -o "$ZIP_ARCHIVE" "OpenEmuARM64.app/Contents/PlugIns/Cores/VICE.oecoreplugin/*" -d "$BUILD_DIR/extracted_cores"
rm -rf "$BUILD_DIR/VICE.oecoreplugin"
mv "$BUILD_DIR/extracted_cores/OpenEmuARM64.app/Contents/PlugIns/Cores/VICE.oecoreplugin" "$BUILD_DIR/"
rm -rf "$BUILD_DIR/extracted_cores"

# 4.1 Build Flycast Core with Pure Metal Renderer
echo "--- Building Flycast Core (Dreamcast Metal) ---"
FLYCAST_DIR="/Users/barriesanders/.gemini/antigravity-ide/scratch/OpenEmuARM64/Flycast-Core"
if [ -f "$FLYCAST_DIR/auto_fix_and_run.sh" ]; then
    bash "$FLYCAST_DIR/auto_fix_and_run.sh"
    if [ -d "$FLYCAST_DIR/build/Build/Products/Release/Flycast.oecoreplugin" ]; then
        cp -Rf "$FLYCAST_DIR/build/Build/Products/Release/Flycast.oecoreplugin" "$BUILD_DIR/"
    fi
fi

echo "--- Assembling Final Bundle ---"

# 5. Copy the main App
echo "--- Copying Main App ---"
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

# 6. Ensure internal directory structure
mkdir -p "$FINAL_APP_DIR/OpenEmu.app/Contents/Frameworks"
mkdir -p "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores"
mkdir -p "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Systems"

# 7. Copy Frameworks
echo "--- Copying Frameworks ---"
cp -R "$BUILD_DIR"/OpenEmu*.framework "$FINAL_APP_DIR/OpenEmu.app/Contents/Frameworks/" 2>/dev/null || true
cp -R "$BUILD_DIR"/Sparkle.framework "$FINAL_APP_DIR/OpenEmu.app/Contents/Frameworks/" 2>/dev/null || true
cp -R "/Users/barriesanders/.gemini/antigravity-ide/scratch/OpenEmuARM64/OpenEmu/UniversalDetector.framework" "$FINAL_APP_DIR/OpenEmu.app/Contents/Frameworks/" 2>/dev/null || true
cp -R "/Users/barriesanders/.gemini/antigravity-ide/scratch/OpenEmuARM64/OpenEmu/XADMaster.framework" "$FINAL_APP_DIR/OpenEmu.app/Contents/Frameworks/" 2>/dev/null || true

# 8. Copy Cores
echo "--- Copying Discovery Cores from DerivedData ---"
DISCOVERY_CORES_DIR="/Users/barriesanders/Library/Developer/Xcode/DerivedData/OpenEmu-gidpwsdhoaovzlaqvhozvdjdlkoo/Build/Products/Release/OpenEmuARM64.app/Contents/PlugIns/Cores"
if [ -d "$DISCOVERY_CORES_DIR" ]; then
    cp -R "$DISCOVERY_CORES_DIR"/*.oecoreplugin "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/" 2>/dev/null || true
fi

echo "--- Moving Custom Cores (Flycast, N64, C64) to PlugIns/Cores (Overwriting) ---"
cp -Rf "$BUILD_DIR"/*.oecoreplugin "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/" 2>/dev/null || true
if [ -d "$FLYCAST_DIR/build/Build/Products/Release/Flycast.oecoreplugin" ]; then
    cp -Rf "$FLYCAST_DIR/build/Build/Products/Release/Flycast.oecoreplugin" "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Cores/"
fi

# 9. Copy Systems
echo "--- Copying Systems ---"
cp -R "$BUILD_DIR"/*.oesystemplugin "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns/Systems/" 2>/dev/null || true

# 10. Copy Helper processes
echo "--- Copying Helpers ---"
if [ -f "$BUILD_DIR/OpenEmuHelperApp" ]; then
    cp "$BUILD_DIR/OpenEmuHelperApp" "$FINAL_APP_DIR/OpenEmu.app/Contents/MacOS/"
fi

# 11. Set Permissions
chmod +x "$FINAL_APP_DIR/OpenEmu.app/Contents/MacOS/$MAIN_BINARY"
if [ -f "$FINAL_APP_DIR/OpenEmu.app/Contents/MacOS/OpenEmuHelperApp" ]; then
    chmod +x "$FINAL_APP_DIR/OpenEmu.app/Contents/MacOS/OpenEmuHelperApp"
fi

# 12. Deep Signing & Sanitization
echo "--- Deep Ad-Hoc Signing and Sanitizing Quarantine ---"
xattr -cr "$FINAL_APP_DIR/OpenEmu.app"
for fw in "$FINAL_APP_DIR/OpenEmu.app/Contents/Frameworks"/*.framework; do
    if [ -d "$fw" ]; then
        codesign -f -s - "$fw" 2>/dev/null || true
    fi
done
find "$FINAL_APP_DIR/OpenEmu.app/Contents/PlugIns" -name "*.oecoreplugin" -o -name "*.oesystemplugin" | while read -r plugin; do
    codesign -f -s - "$plugin" 2>/dev/null || true
done
if [ -f "$FINAL_APP_DIR/OpenEmu.app/Contents/MacOS/OpenEmuHelperApp" ]; then
    codesign -f -s - "$FINAL_APP_DIR/OpenEmu.app/Contents/MacOS/OpenEmuHelperApp" 2>/dev/null || true
fi
codesign -f -s - "$FINAL_APP_DIR/OpenEmu.app"


# 13. Create Distributable ZIP Archive
RELEASE_ZIP="/Users/barriesanders/.gemini/antigravity-ide/scratch/OpenEmuARM64/OpenEmuARM64_v1.1.0.zip"
echo "--- Creating Distributable Release ZIP ---"
rm -f "$RELEASE_ZIP"
(cd "$FINAL_APP_DIR" && zip -qry "$RELEASE_ZIP" "OpenEmu.app")
echo "Release archive created: $RELEASE_ZIP"

echo "=== Assembly Complete! ==="
echo "Final App location: $FINAL_APP_DIR/OpenEmu.app"

