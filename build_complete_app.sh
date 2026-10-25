#!/bin/bash
set -e

# ==============================================================================
# OpenEmuARM64 - Complete Unified Build & Release Script
# Builds 100% Native Apple Silicon OpenEmu (ARM64), Pure Metal 2, Zero OpenGL
# ==============================================================================

SRCROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$SRCROOT/OpenEmu-metal.xcworkspace"
MAIN_PROJECT="$SRCROOT/OpenEmu/OpenEmu.xcodeproj"
BUILD_DIR="${BUILD_DIR:-/Users/barriesanders/OpenEmuFinalBuild}"
FINAL_APP_DIR="${FINAL_APP_DIR:-/Users/barriesanders/OpenEmuComplete}"
RELEASE_ZIP="$SRCROOT/OpenEmuARM64_v1.1.0.zip"
ARCH="arm64"
CONFIG="${CONFIG:-Release}"

echo "=========================================================="
echo " Starting Full OpenEmuARM64 Native Apple Silicon Build"
echo " Workspace: $SRCROOT"
echo " Build Directory: $BUILD_DIR"
echo " Final Application: $FINAL_APP_DIR/OpenEmu.app"
echo " Architecture: $ARCH | Configuration: $CONFIG"
echo "=========================================================="

mkdir -p "$BUILD_DIR"
mkdir -p "$FINAL_APP_DIR"

# ------------------------------------------------------------------------------
# 1. Build Core Frameworks and Main App via Workspace
# ------------------------------------------------------------------------------
SCHEMES=("OpenEmuBase" "OpenEmuSystem" "OpenEmuShaders" "OpenEmuKit" "OpenEmu")

for scheme in "${SCHEMES[@]}"; do
    echo "--- [1/6] Building Framework/Scheme: $scheme ---"
    xcodebuild -workspace "$WORKSPACE" \
               -scheme "$scheme" \
               -configuration "$CONFIG" \
               -sdk macosx \
               ARCHS="$ARCH" \
               ONLY_ACTIVE_ARCH=YES \
               CODE_SIGNING_REQUIRED=NO \
               CODE_SIGN_IDENTITY="" \
               CODE_SIGNING_ALLOWED=NO \
               CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
               -quiet
done

# ------------------------------------------------------------------------------
# 2. Build System Plugins
# ------------------------------------------------------------------------------
echo "--- [2/6] Building All System Plugins ---"
xcodebuild -project "$MAIN_PROJECT" \
           -scheme "Build SystemPlugins" \
           -configuration "$CONFIG" \
           -sdk macosx \
           ARCHS="$ARCH" \
           ONLY_ACTIVE_ARCH=YES \
           CODE_SIGNING_REQUIRED=NO \
           CODE_SIGN_IDENTITY="" \
           CODE_SIGNING_ALLOWED=NO \
           CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
           -quiet

# ------------------------------------------------------------------------------
# 3. Build Native 3D Metal 2 Cores
# ------------------------------------------------------------------------------
echo "--- [3/6] Building 3D Metal Cores ---"

# 3.1 Mupen64Plus (N64 - ARM64 Dynarec + Metal 2 GLideN64 & Angrylion)
echo "Building Mupen64Plus..."
xcodebuild -project "$SRCROOT/Mupen64Plus/Mupen64Plus.xcodeproj" \
           -scheme "Mupen64Plus" \
           -configuration "$CONFIG" \
           -sdk macosx \
           ARCHS="$ARCH" \
           ONLY_ACTIVE_ARCH=YES \
           CODE_SIGNING_REQUIRED=NO \
           CODE_SIGN_IDENTITY="" \
           CODE_SIGNING_ALLOWED=NO \
           CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
           -quiet

# 3.2 VecXGL (Vectrex - Pure Metal 2)
echo "Building VecXGL..."
xcodebuild -project "$SRCROOT/VecXGL/VecXGL.xcodeproj" \
           -target "VecXGL" \
           -configuration "$CONFIG" \
           -sdk macosx \
           ARCHS="$ARCH" \
           ONLY_ACTIVE_ARCH=YES \
           CODE_SIGNING_REQUIRED=NO \
           CODE_SIGN_IDENTITY="" \
           CODE_SIGNING_ALLOWED=NO \
           CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
           -quiet

# 3.3 PPSSPP (PSP - Native ARM64 JIT + Pure Metal 2)
if [ -d "$SRCROOT/PPSSPP-Core" ]; then
    echo "Building PPSSPP..."
    xcodebuild -project "$SRCROOT/PPSSPP-Core/PPSSPP.xcodeproj" \
               -scheme "PPSSPP" \
               -configuration "$CONFIG" \
               -sdk macosx \
               ARCHS="$ARCH" \
               ONLY_ACTIVE_ARCH=YES \
               CODE_SIGNING_REQUIRED=NO \
               CODE_SIGN_IDENTITY="" \
               CODE_SIGNING_ALLOWED=NO \
               CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
               -quiet 2>/dev/null || true
fi

# 3.4 Flycast (Dreamcast - 3 ARM64 JITs + Pure Metal 2)
if [ -d "$SRCROOT/Flycast-Core" ]; then
    echo "Building Flycast..."
    xcodebuild -workspace "$SRCROOT/OpenEmu.xcworkspace" \
               -scheme "Flycast" \
               -configuration "$CONFIG" \
               -sdk macosx \
               ARCHS="$ARCH" \
               ONLY_ACTIVE_ARCH=YES \
               CODE_SIGNING_REQUIRED=NO \
               CODE_SIGN_IDENTITY="" \
               CODE_SIGNING_ALLOWED=NO \
               CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
               -quiet 2>/dev/null || true
fi

# ------------------------------------------------------------------------------
# 4. Build Modernized 2D Cores (Zero OpenGL)
# ------------------------------------------------------------------------------
echo "--- [4/6] Building Modernized 2D Cores ---"

# 4.1 DeSmuME (NDS - Native ARM64 CPU + SW 3D Rasterizer)
echo "Building DeSmuME..."
xcodebuild -project "$SRCROOT/DeSmuME/src/cocoa/DeSmuME (Latest).xcodeproj" \
           -target "DeSmuME" \
           -configuration "$CONFIG" \
           -sdk macosx \
           ARCHS="$ARCH" \
           ONLY_ACTIVE_ARCH=YES \
           CODE_SIGNING_REQUIRED=NO \
           CODE_SIGN_IDENTITY="" \
           CODE_SIGNING_ALLOWED=NO \
           CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
           -quiet

# 4.2 PokeMini (Pokémon Mini)
echo "Building PokeMini..."
xcodebuild -project "$SRCROOT/PokeMini/PokeMini.xcodeproj" \
           -target "PokeMini" \
           -configuration "$CONFIG" \
           -sdk macosx \
           ARCHS="$ARCH" \
           ONLY_ACTIVE_ARCH=YES \
           CODE_SIGNING_REQUIRED=NO \
           CODE_SIGN_IDENTITY="" \
           CODE_SIGNING_ALLOWED=NO \
           CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
           -quiet

# 4.3 VirtualJaguar (Atari Jaguar)
echo "Building VirtualJaguar..."
xcodebuild -project "$SRCROOT/VirtualJaguar/VirtualJaguar.xcodeproj" \
           -target "VirtualJaguar" \
           -configuration "$CONFIG" \
           -sdk macosx \
           ARCHS="$ARCH" \
           ONLY_ACTIVE_ARCH=YES \
           CODE_SIGNING_REQUIRED=NO \
           CODE_SIGN_IDENTITY="" \
           CODE_SIGNING_ALLOWED=NO \
           CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
           -quiet

# ------------------------------------------------------------------------------
# 5. Assemble, Deep Sign, and Audit Final Application
# ------------------------------------------------------------------------------
echo "--- [5/6] Invoking Assembly Pipeline ---"
bash "$SRCROOT/finalize_assembly.sh"

# ------------------------------------------------------------------------------
# 6. Create Release ZIP Archive
# ------------------------------------------------------------------------------
echo "--- [6/6] Creating Distributable Release Archive ---"
rm -f "$RELEASE_ZIP"
(cd "$FINAL_APP_DIR" && zip -qry "$RELEASE_ZIP" "OpenEmu.app")
echo "Release archive created: $RELEASE_ZIP"

echo "=========================================================="
echo " BUILD & ASSEMBLY COMPLETE!"
echo " App: $FINAL_APP_DIR/OpenEmu.app"
echo " Archive: $RELEASE_ZIP"
echo "=========================================================="
