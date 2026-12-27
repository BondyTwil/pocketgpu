# PocketGPU (Ethernet Fork — iPad ↔ Windows PC)

Minimal, stripped fork of [tsurutanmen/pocketgpu](https://github.com/tsurutanmen/pocketgpu) focused strictly on **Vulkan GPU RPC over direct Ethernet** between an **iPad** (running MoltenVK on Metal) and a **Windows PC**.

## What Was Changed

- **Direct Ethernet transport (no USB-C / `usbmuxd` required):**
  - The iPad receiver binds directly to `0.0.0.0:50060` (GPU RPC), `0.0.0.0:50058` (bandwidth probe), and `0.0.0.0:50059` (diagnostics log).
  - Wired Ethernet adapters (`en1`, `en2`, ...) and link-local addresses (`169.254.x.x`) are detected and prioritized automatically in the UI, with a one-tap copy button for `set IPHONE_VK=<ipad-ip>:50060`.
  - `NSLocalNetworkUsageDescription` is declared so iPadOS grants LAN/Ethernet socket access.
  - Supports both **portrait and landscape** on iPad.
  - The Windows Vulkan ICD (`vk/icd/icd.c`) natively connects over TCP via `IPHONE_VK=<ipad-ip>:50060` with `TCP_NODELAY` and 4 MiB socket buffers.
- **Non-essential components stripped cleanly (zero broken GPU dependencies):**
  - Removed Android app/NDK/ADB scripts (`android/`, `vk/build_android.sh`).
  - Removed Linux/WSL/Steam Deck scripts (`vk/build_linux.sh`, `iphone_icd_linux.json`).
  - Removed non-GPU mobile/AI extras (WhisperKit, TTSKit, Stable Diffusion, CoreML, OCR, Translate, Webcam, Audio, ScreenMirror, PhotoTransfer, PocketCam Lite, Minecraft/Pumpkin server, `llama.cpp` ggml-rpc).
  - Replaced the `llama.cpp` bridge with a tiny, thread-safe C++ log buffer (`Sources/rpc_bridge.cpp`) so `vk/remote/server.c` keeps full diagnostics logging over Ethernet without pulling `llama.cpp`.
  - Kept **100%** of the Vulkan RPC receiver (`vk/remote/`), MoltenVK v1.4.2 integration, MetalFX 1.5× upscaler (`FXUpscaler.swift`), live frame preview (`FramePreview.swift`), `vk/icd/` (DXVK / vkd3d / Zink compatibility), `vk/third_party/` (`lz4`, `stb`, `bcdec`), and `RpcServer.entitlements` (increased memory limit + extended virtual addressing).

## Quick Start

1. **Install the IPA** (`RpcServer-Ethernet.ipa` from GitHub Actions artifacts) onto your iPad using your preferred sideloading tool.
2. **Connect Ethernet directly** between your PC and iPad (USB-C to Ethernet adapter).
   - Both sides will auto-assign link-local IPv4 (`169.254.x.x`) or use your static Ethernet IPs (e.g. `10.10.10.1` / `10.10.10.2`).
3. **Open PocketGPU on the iPad**, accept the **Local Network** prompt, and note the Ethernet IP shown at the top.
4. **On your Windows PC**, run:
   ```bat
   ethernet\connect.cmd <ipad-ethernet-ip>
   ```
   Or set the environment variable manually:
   ```bat
   set IPHONE_VK=<ipad-ethernet-ip>:50060
   ```

## Building

- **iPad/iOS `.ipa` (automated on GitHub Actions `macos-15`):**
  Push to `master` or trigger the **build-ios-ethernet** workflow manually; download `RpcServer-Ethernet-ipa` from the run artifacts.
- **Windows Vulkan ICD (`zig cc`, no Visual Studio required):**
  ```bash
  bash vk/build_win.sh vkbuild icd tools
  ```
