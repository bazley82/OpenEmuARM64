#!/bin/bash
set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"
WORKSPACE="$( cd "$DIR/.." && pwd )"
PCSX2_SRC="$DIR/pcsx2"
BUILD_DIR="$DIR/build"
PLUGIN_OUT="$BUILD_DIR/Release/PCSX2.oecoreplugin"
SDK_PATH="$(xcrun --show-sdk-path)"
OPENEMU_FW="/Users/barriesanders/OpenEmuComplete/OpenEmu.app/Contents/Frameworks"
PS2_SYS_DIR="$WORKSPACE/OpenEmu/SystemPlugins/PlayStation 2"

echo "=== 1. Ensuring libPCSX2.a is up to date ==="
cmake --build "$BUILD_DIR" --target PCSX2 -j$(sysctl -n hw.ncpu)

echo "=== 2. Compiling PCSX2GameCore.mm (arm64 Objective-C++20) ==="
mkdir -p "$BUILD_DIR/oe_obj"
clang++ -arch arm64 -c -fobjc-arc -std=gnu++20 -O2 -DNDEBUG \
    -DFMT_USE_EXCEPTIONS=0 -DFMT_USE_RTTI=0 -fno-exceptions -fPIC \
    -mmacosx-version-min=12.0 -isysroot "$SDK_PATH" \
    -I"$DIR" \
    -I"$PS2_SYS_DIR" \
    -I"$PCSX2_SRC" \
    -I"$PCSX2_SRC/pcsx2" \
    -I"$PCSX2_SRC/3rdparty/include" \
    -I"$PCSX2_SRC/3rdparty/fmt/include" \
    -I"$PCSX2_SRC/3rdparty/fast_float/include" \
    -I"$PCSX2_SRC/3rdparty/simpleini/include" \
    -I"$PCSX2_SRC/3rdparty/imgui/include" \
    -I"$BUILD_DIR/common/include" \
    -F"$OPENEMU_FW" \
    -o "$BUILD_DIR/oe_obj/PCSX2GameCore.o" \
    "$DIR/PCSX2GameCore.mm"

echo "=== 3. Linking PCSX2.oecoreplugin Mach-O Bundle ==="
rm -rf "$PLUGIN_OUT"
mkdir -p "$PLUGIN_OUT/Contents/MacOS"
mkdir -p "$PLUGIN_OUT/Contents/Resources"
mkdir -p "$PLUGIN_OUT/Contents/Frameworks"

clang++ -arch arm64 -bundle -mmacosx-version-min=12.0 -isysroot "$SDK_PATH" \
    -Wl,-headerpad_max_install_names -Wl,-dead_strip \
    -rpath "@loader_path/../Frameworks" \
    -rpath "@loader_path/../../../../Frameworks" \
    -rpath "@loader_path/../../../../../Frameworks" \
    -F"$OPENEMU_FW" \
    -o "$PLUGIN_OUT/Contents/MacOS/PCSX2" \
    "$BUILD_DIR/oe_obj/PCSX2GameCore.o" \
    "$BUILD_DIR/pcsx2/libPCSX2.a" \
    "$BUILD_DIR/3rdparty/vixl/libvixl.a" \
    "$BUILD_DIR/common/libcommon.a" \
    "$BUILD_DIR/3rdparty/imgui/libimgui.a" \
    "$BUILD_DIR/3rdparty/fmt/libfmt.a" \
    "$BUILD_DIR/3rdparty/libchdr/liblibchdr.a" \
    "$BUILD_DIR/3rdparty/libzip/libzip.a" \
    "$BUILD_DIR/3rdparty/cpuinfo/libcpuinfo.a" \
    "$BUILD_DIR/3rdparty/cubeb/libcubeb.a" \
    "$BUILD_DIR/3rdparty/rcheevos/librcheevos.a" \
    "$BUILD_DIR/3rdparty/discord-rpc/libdiscord-rpc.a" \
    "$BUILD_DIR/3rdparty/simpleini/libsimpleini.a" \
    "$BUILD_DIR/3rdparty/freesurround/libfreesurround.a" \
    "$BUILD_DIR/3rdparty/soundtouch/libpcsx2-soundtouch.a" \
    "$BUILD_DIR/3rdparty/lzma/libpcsx2-lzma.a" \
    "$BUILD_DIR/3rdparty/demangler/libdemanglegnu.a" \
    "$BUILD_DIR/3rdparty/ccc/libccc.a" \
    /opt/homebrew/lib/libplutosvg.a \
    "$DIR/deps/lib/libplutovg.a" \
    /opt/homebrew/lib/libjpeg.dylib \
    /opt/homebrew/lib/libwebp.dylib \
    /opt/homebrew/lib/libryml.0.16.0.dylib \
    /opt/homebrew/lib/libfreetype.dylib \
    /opt/homebrew/lib/libSDL3.0.dylib \
    /opt/homebrew/lib/liblz4.dylib \
    /opt/homebrew/lib/libpng.dylib \
    /opt/homebrew/lib/libzstd.dylib \
    -lcurl -lz -lpcap -lm \
    -framework OpenEmuBase \
    -framework Cocoa \
    -framework Foundation \
    -framework AppKit \
    -framework IOKit \
    -framework Metal \
    -framework QuartzCore \
    -framework AudioUnit \
    -framework CoreAudio \
    -framework CoreServices \
    -framework AVFoundation \
    -framework CoreMedia

echo "=== 4. Installing Native Metal Shaders (.metallib) ==="
METAL_DIR="$PCSX2_SRC/pcsx2/GS/Renderers/Metal"
SHADERS=(cas.metal convert.metal fxaa.metal interlace.metal merge.metal misc.metal present.metal tfx.metal)

compile_metallib() {
    local std="$1"
    local triple="$2"
    local outname="$3"
    local air_dir="$BUILD_DIR/metallib_$outname"
    mkdir -p "$air_dir"
    local airs=()
    for s in "${SHADERS[@]}"; do
        local air="$air_dir/${s}.air"
        xcrun metal -ffast-math -std="$std" -target "$triple" -I"$METAL_DIR" -o "$air" -c "$METAL_DIR/$s"
        airs+=("$air")
    done
    xcrun metallib -o "$PLUGIN_OUT/Contents/Resources/${outname}.metallib" "${airs[@]}"
}

if xcrun -f metal >/dev/null 2>&1 && xcrun metal --version >/dev/null 2>&1; then
    compile_metallib "macos-metal2.0" "air64-apple-macos10.13" "default"
    compile_metallib "macos-metal2.2" "air64-apple-macos10.15" "Metal22"
    compile_metallib "macos-metal2.3" "air64-apple-macos11.0"  "Metal23"
else
    echo "Using precompiled native Metal shader libraries from $DIR/metallibs/"
    cp "$DIR/metallibs/"*.metallib "$PLUGIN_OUT/Contents/Resources/"
fi

echo "=== 5. Copying Resources & Info.plist ==="
cp "$DIR/Info.plist" "$PLUGIN_OUT/Contents/Info.plist"
cp -R "$PCSX2_SRC/bin/resources/"* "$PLUGIN_OUT/Contents/Resources/"

echo "=== 6. Bundling Homebrew Dynamic Libraries into Contents/Frameworks ==="
python3 - "$PLUGIN_OUT/Contents/MacOS/PCSX2" "$PLUGIN_OUT/Contents/Frameworks" << 'PYEOF'
import os, sys, shutil, subprocess

main_bin = sys.argv[1]
fw_dir = sys.argv[2]
visited = set()

def get_deps(path):
    out = subprocess.check_output(["otool", "-L", path]).decode()
    deps = []
    for line in out.splitlines()[1:]:
        dep = line.strip().split(" ")[0]
        if dep.startswith("/opt/homebrew/") or dep.startswith("/usr/local/"):
            deps.append((dep, dep))
        elif dep.startswith("@rpath/") and not dep.startswith("@rpath/OpenEmu"):
            base = os.path.basename(dep)
            cand = os.path.join("/opt/homebrew/lib", base)
            if os.path.exists(cand):
                deps.append((dep, cand))
    return deps

def process(binary_path, is_main=False):
    if binary_path in visited:
        return
    visited.add(binary_path)
    for orig_ref, resolved_path in get_deps(binary_path):
        real_dep = os.path.realpath(resolved_path)
        base = os.path.basename(orig_ref)
        dst = os.path.join(fw_dir, base)
        if not os.path.exists(dst):
            shutil.copy2(real_dep, dst)
            os.chmod(dst, 0o755)
            subprocess.check_call(["install_name_tool", "-id", f"@loader_path/{base}", dst])
        new_ref = f"@loader_path/../Frameworks/{base}" if is_main else f"@loader_path/{base}"
        subprocess.check_call(["install_name_tool", "-change", orig_ref, new_ref, binary_path])
        process(dst, is_main=False)

process(main_bin, is_main=True)
print(f"Bundled {len(os.listdir(fw_dir))} dylibs into {fw_dir}")
PYEOF

echo "=== 7. Code Signing & Deploying PCSX2.oecoreplugin ==="
codesign --force --deep --sign - "$PLUGIN_OUT"

mkdir -p "$HOME/Library/Application Support/OpenEmu/Cores"
rm -rf "$HOME/Library/Application Support/OpenEmu/Cores/PCSX2.oecoreplugin"
cp -R "$PLUGIN_OUT" "$HOME/Library/Application Support/OpenEmu/Cores/"

if [ -d "/Users/barriesanders/OpenEmuComplete/OpenEmu.app/Contents/PlugIns/Cores" ]; then
    rm -rf "/Users/barriesanders/OpenEmuComplete/OpenEmu.app/Contents/PlugIns/Cores/PCSX2.oecoreplugin"
    cp -R "$PLUGIN_OUT" "/Users/barriesanders/OpenEmuComplete/OpenEmu.app/Contents/PlugIns/Cores/"
fi

codesign --force --deep --sign - "$HOME/Library/Application Support/OpenEmu/Cores/PCSX2.oecoreplugin"
if [ -d "/Users/barriesanders/OpenEmuComplete/OpenEmu.app/Contents/PlugIns/Cores/PCSX2.oecoreplugin" ]; then
    codesign --force --deep --sign - "/Users/barriesanders/OpenEmuComplete/OpenEmu.app/Contents/PlugIns/Cores/PCSX2.oecoreplugin"
fi

echo "=== PCSX2.oecoreplugin Build & Deploy Complete! ==="
