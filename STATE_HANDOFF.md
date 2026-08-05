# STATE HANDOFF: Dreamcast Core Rendering & Stability (ARM64)

## Overarching Goal
Fixing the **OpenEmu Flycast core** to run natively on **Apple Silicon (ARM64)**. We have transitioned from fixing `mprotect` (errno 13) crashes to stabilizing the rendering pipeline.

## Phase 2 Completed (Current State)
- **JIT Status:** BOTH the main SH4 processor and the AICA (ARM) audio processor are now forced into **Interpreter mode**.
- **Fixes:**
  1. **`nullDC.cpp`**: Hardcoded sticky overrides for `config::DynarecEnabled = false` and `config::UseReios = true` in `dc_init` to guarantee stable boot regardless of external config files.
  2. **`arm7.cpp`**: Patched `aicaarm::init()` to wrap `recompiler::init()` in a check for `config::DynarecEnabled`. This eliminates the `mprotect` permission warnings and potential crashes in the audio core.
  3. **`FlycastGameCore.mm`**: Refactored lifecycle (Init in `setupGL`, Core in `emu_init`). Added `NSLog` diagnostics to `executeFrame` to track frame generation.

## Current Blocker
- **Issue:** Black Screen (Emulation is running, but frames may not be reaching the screen).
- **Target:** Verify `NSLog` output for "Flycast: Frame pending" and "Copying frame to CVPixelBuffer".

## Deployment Script
Run this script to build, dual-sync, and re-sign:
```bash
cd /Users/barriesanders/.gemini/antigravity/scratch/OpenEmuARM64/ && \
xcodebuild -workspace OpenEmu.xcworkspace -scheme Flycast -configuration Debug ARCHS=arm64 ONLY_ACTIVE_ARCH=NO && \
rm -rf "/Users/barriesanders/Library/Application Support/OpenEmu/Cores/Flycast.oecoreplugin" && \
cp -R ~/Library/Developer/Xcode/DerivedData/OpenEmu-*/Build/Products/Debug/Flycast.oecoreplugin "/Users/barriesanders/Library/Application Support/OpenEmu/Cores/" && \
cp -R ~/Library/Developer/Xcode/DerivedData/OpenEmu-*/Build/Products/Debug/Flycast.oecoreplugin /Users/barriesanders/OpenEmuComplete/OpenEmu.app/Contents/PlugIns/Cores/ && \
codesign --force --deep --sign - /Users/barriesanders/OpenEmuComplete/OpenEmu.app
```

## Key Files
- `FlycastGameCore.mm`: Context-aware initialization and rendering loop.
- `Compatibility/nullDC.cpp`: Forced Interpreter/Reios overrides.
- `flycast/core/hw/arm7/arm7.cpp`: Patched to disable AICA JIT.
