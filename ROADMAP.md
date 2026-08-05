# OpenEmuARM64 Future Roadmap

This document outlines experimental features and community requests planned for future milestones.

## 1. Wii Remote Support (Issue #18)
Currently, OpenEmu ARM64 lacks complete support for Wii Remotes due to Bluetooth HID and CoreBluetooth changes on Apple Silicon.
- **Goal:** Implement a new `OEWiimoteHIDDeviceHandler` leveraging modern macOS Bluetooth APIs or IOKit directly on ARM64.
- **Status:** Investigating API changes in macOS Tahoe / ARM64.

## 2. Lua Scripting & Tool-Assisted Speedruns (TAS) (Issue #19)
Some users have requested Lua scripting capabilities for macros and TAS features similar to BizHawk.
- **Goal:** Integrate a Lua engine (e.g., LuaJIT) into the GameCore wrapper to allow scripts to intercept input and read memory.
- **Status:** Experimental. Requires modifying `OEGameCoreHelper` to safely inject scripts.

