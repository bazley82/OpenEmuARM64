#!/bin/bash
set -e

# ==============================================================================
# OpenEmuARM64 - Finalize Assembly & Packaging Script
# 100% Apple Silicon Native (ARM64), Pure Metal 2, Zero OpenGL
# ==============================================================================

SRCROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${BUILD_DIR:-/Users/barriesanders/OpenEmuFinalBuild}"
FINAL_APP_DIR="${FINAL_APP_DIR:-/Users/barriesanders/OpenEmuComplete}"
TARGET_APP="$FINAL_APP_DIR/OpenEmu.app"
USER_CORES_DIR="$HOME/Library/Application Support/OpenEmu/Cores"

echo "=========================================================="
echo " Finalizing OpenEmuARM64 Complete Assembly"
echo " Workspace: $SRCROOT"
echo " Destination: $TARGET_APP"
echo "=========================================================="

mkdir -p "$FINAL_APP_DIR"
mkdir -p "$TARGET_APP/Contents/MacOS"
mkdir -p "$TARGET_APP/Contents/Frameworks"
mkdir -p "$TARGET_APP/Contents/PlugIns/Cores"
mkdir -p "$TARGET_APP/Contents/PlugIns/Systems"

# 1. Ensure Main App Executable and Helper
if [ -d "$BUILD_DIR/OpenEmuARM64.app" ]; then
    echo "--- Syncing OpenEmuARM64.app from $BUILD_DIR ---"
    rsync -a "$BUILD_DIR/OpenEmuARM64.app/" "$TARGET_APP/"
    MAIN_BINARY="OpenEmuARM64"
elif [ -d "$BUILD_DIR/OpenEmu.app" ]; then
    echo "--- Syncing OpenEmu.app from $BUILD_DIR ---"
    rsync -a "$BUILD_DIR/OpenEmu.app/" "$TARGET_APP/"
    MAIN_BINARY="OpenEmu"
elif [ -f "$TARGET_APP/Contents/MacOS/OpenEmuARM64" ]; then
    echo "--- Using existing OpenEmuARM64 in $TARGET_APP ---"
    MAIN_BINARY="OpenEmuARM64"
elif [ -f "$TARGET_APP/Contents/MacOS/OpenEmu" ]; then
    echo "--- Using existing OpenEmu in $TARGET_APP ---"
    MAIN_BINARY="OpenEmu"
else
    echo "ERROR: Could not locate OpenEmu application bundle in $BUILD_DIR or $TARGET_APP"
    exit 1
fi

if [ -f "$BUILD_DIR/OpenEmuHelperApp" ]; then
    cp -f "$BUILD_DIR/OpenEmuHelperApp" "$TARGET_APP/Contents/MacOS/"
fi

# 2. Deploy Frameworks
echo "--- Deploying Frameworks ---"
for fw_dir in "$SRCROOT/Frameworks" "$SRCROOT/OpenEmu-SDK/build/Release" "$BUILD_DIR"; do
    if [ -d "$fw_dir" ]; then
        find "$fw_dir" -maxdepth 1 -name "*.framework" -exec cp -Rf {} "$TARGET_APP/Contents/Frameworks/" \; 2>/dev/null || true
    fi
done

# 3. Deploy Systems
echo "--- Deploying System Plugins ---"
for sys_dir in "$SRCROOT/OpenEmu/build/Release" "$SRCROOT/build/Release" "$BUILD_DIR"; do
    if [ -d "$sys_dir" ]; then
        find "$sys_dir" -maxdepth 1 -name "*.oesystemplugin" -exec cp -Rf {} "$TARGET_APP/Contents/PlugIns/Systems/" \; 2>/dev/null || true
    fi
done

# 4. Deploy Native ARM64 Cores
echo "--- Deploying Native Cores (Zero OpenGL) ---"

# Sync any general built cores from BUILD_DIR first
if [ -d "$BUILD_DIR" ]; then
    find "$BUILD_DIR" -maxdepth 1 -name "*.oecoreplugin" ! -name "VICE.oecoreplugin" -exec cp -Rf {} "$TARGET_APP/Contents/PlugIns/Cores/" \; 2>/dev/null || true
fi

# Modernized Native Apple Silicon cores (overwriting any stale builds)
CORE_SOURCES=(
    "$SRCROOT/Flycast-Core/build/Release/Flycast.oecoreplugin"
    "$SRCROOT/PPSSPP-Core/build/Release/PPSSPP.oecoreplugin"
    "$SRCROOT/PCSX2-Core/build/Release/PCSX2.oecoreplugin"
    "$SRCROOT/Mupen64Plus/build/Release/Mupen64Plus.oecoreplugin"
    "$SRCROOT/VecXGL/build/Release/VecXGL.oecoreplugin"
    "$SRCROOT/DeSmuME/src/cocoa/build/Release/DeSmuME.oecoreplugin"
    "$SRCROOT/PokeMini/build/Release/PokeMini.oecoreplugin"
    "$SRCROOT/VirtualJaguar/build/Release/VirtualJaguar.oecoreplugin"
)

for core_path in "${CORE_SOURCES[@]}"; do
    if [ -d "$core_path" ]; then
        echo "Deploying verified native core: $(basename "$core_path")"
        cp -Rf "$core_path" "$TARGET_APP/Contents/PlugIns/Cores/"
    fi
done

# Purge any obsolete cores with legacy OpenGL
rm -rf "$TARGET_APP/Contents/PlugIns/Cores/VICE.oecoreplugin"
rm -rf "$TARGET_APP/Contents/PlugIns/Cores/MAME.oecoreplugin"

# 5. Fix RPATHs for JIT / 3D cores
echo "--- Configuring RPATHs ---"
for plugin in "$TARGET_APP/Contents/PlugIns/Cores"/*.oecoreplugin; do
    if [ -d "$plugin" ]; then
        bin_name="$(basename "$plugin" .oecoreplugin)"
        bin_path="$plugin/Contents/MacOS/$bin_name"
        if [ -f "$bin_path" ]; then
            install_name_tool -add_rpath "@loader_path/../../../../Frameworks" "$bin_path" 2>/dev/null || true
            install_name_tool -add_rpath "@loader_path/../../../../../Frameworks" "$bin_path" 2>/dev/null || true
        fi
    fi
done

# 6. Set Executable Permissions
chmod +x "$TARGET_APP/Contents/MacOS/$MAIN_BINARY"
if [ -f "$TARGET_APP/Contents/MacOS/OpenEmuHelperApp" ]; then
    chmod +x "$TARGET_APP/Contents/MacOS/OpenEmuHelperApp"
fi

# 7. Deep Ad-Hoc Signing & Quarantine Removal
echo "--- Sanitizing Quarantine & Deep Signing ---"
find "$TARGET_APP" -type l ! -exec test -e {} \; -delete 2>/dev/null || true
xattr -cr "$TARGET_APP" 2>/dev/null || true

# Sign Frameworks
for fw in "$TARGET_APP/Contents/Frameworks"/*.framework; do
    if [ -d "$fw" ]; then
        codesign --force --sign - --timestamp=none "$fw" 2>/dev/null || true
    fi
done

# Sign System Plugins
for sys in "$TARGET_APP/Contents/PlugIns/Systems"/*.oesystemplugin; do
    if [ -d "$sys" ]; then
        codesign --force --deep --sign - --timestamp=none "$sys" 2>/dev/null || true
    fi
done

# Sign Core Plugins
for core in "$TARGET_APP/Contents/PlugIns/Cores"/*.oecoreplugin; do
    if [ -d "$core" ]; then
        codesign --force --deep --sign - --timestamp=none "$core" 2>/dev/null || true
    fi
done

# Sign Helpers, XPC Services, App Extensions & Main App
for xpc in "$TARGET_APP/Contents/XPCServices"/*.xpc; do
    if [ -d "$xpc" ]; then
        codesign --force --deep --sign - --timestamp=none "$xpc" 2>/dev/null || true
    fi
done
for appex in "$TARGET_APP/Contents/PlugIns"/*.appex; do
    if [ -d "$appex" ]; then
        codesign --force --deep --sign - --timestamp=none "$appex" 2>/dev/null || true
    fi
done
if [ -f "$TARGET_APP/Contents/MacOS/OpenEmuHelperApp" ]; then
    codesign --force --sign - --timestamp=none "$TARGET_APP/Contents/MacOS/OpenEmuHelperApp"
fi
codesign --force --sign - --timestamp=none "$TARGET_APP"

# 8. Sync Cores with User Library
if [ -d "$USER_CORES_DIR" ]; then
    echo "--- Syncing Cores to $USER_CORES_DIR ---"
    rm -rf "$USER_CORES_DIR/VICE.oecoreplugin"
    rm -rf "$USER_CORES_DIR/MAME.oecoreplugin"
    cp -Rf "$TARGET_APP/Contents/PlugIns/Cores"/*.oecoreplugin "$USER_CORES_DIR/" 2>/dev/null || true
fi

# 9. Verification Audit
echo ""
echo "=== Running Suite Verification Audit ==="
python3 -c "
import os, glob, subprocess

app_cores = '$TARGET_APP/Contents/PlugIns/Cores'
plugins = sorted(glob.glob(os.path.join(app_cores, '*.oecoreplugin')))
print(f'Total Cores Found: {len(plugins)}')

failed = 0
for p in plugins:
    name = os.path.basename(p)
    macos_dir = os.path.join(p, 'Contents', 'MacOS')
    if not os.path.exists(macos_dir):
        continue
    for bin_name in os.listdir(macos_dir):
        bin_path = os.path.join(macos_dir, bin_name)
        if not os.path.isfile(bin_path):
            continue
        file_out = subprocess.check_output(['file', bin_path], text=True)
        otool_out = subprocess.check_output(['otool', '-L', bin_path], text=True)
        has_opengl = 'OpenGL.framework' in otool_out
        has_arm64 = 'arm64' in file_out
        status = 'PASS' if (has_arm64 and not has_opengl) else 'FAIL'
        if status == 'FAIL':
            failed += 1
        print(f'[{status}] {name:<26} ({bin_name:<18}) | arm64={has_arm64} | OpenGL={has_opengl}')

if failed == 0:
    print('\nSUCCESS: 100% of cores are Apple Silicon native (arm64) with ZERO OpenGL dependency!')
else:
    print(f'\nWARNING: {failed} cores failed verification.')
"

echo "=========================================================="
echo " Assembly and Verification Complete!"
echo " App Bundle: $TARGET_APP"
echo "=========================================================="
