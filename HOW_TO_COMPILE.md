# How to Compile `PiperTTS4Delphi`

This guide explains how to build both the **Delphi Demo / Wrapper** and (optionally) the **FreePascal/Lazarus Bridge DLLs (`sherpa_tts_bridge.dll` & `sherpa_tts_bridge_v2.dll`)**.

`PiperTTS4Delphi` supports a **Dual-Bridge architecture**:
- **`sherpa\` (v1.13.8):** For classic Piper VITS voices relying on `espeak-ng-data` (e.g., `de_DE-glados-medium`, `en_US-amy-medium`).
- **`sherpa_v2\` (v2.0.3+):** Optional second bridge for newer architectures such as **Kokoro**, **KittenTTS**, **Supertonic**, **Matcha**, and lexicon-based **VITS/MMS** models.

---

## Part 1: Building the Delphi Demo (`Win64`)

1. Open `Demo\SherpaPiperTtsDemo.dproj` in **Delphi 11, 12, or 13**.
2. Select the **Windows 64-bit (`Win64`)** target platform.
3. Press **F9** (or `Ctrl + F9`) to compile.
4. Set up the runtime folders next to your compiled `SherpaPiperTtsDemo.exe` (you can use either `sherpa\`, `sherpa_v2\`, or both side by side):

### Option A: `sherpa\` (Classic Piper VITS Voices — `sherpa-onnx v1.13.8`)
- `sherpa_tts_bridge.dll` (precompiled in `sherpa_tts_bridge\` or built via Part 2)
- `sherpa-onnx-c-api.dll` and `onnxruntime.dll` from `sherpa-onnx-v1.13.8-win-x64-shared-MD-Release-lib.tar.bz2`
- At least one extracted `vits-piper-*` voice folder from the [Sherpa-ONNX Pretrained TTS Models](https://k2-fsa.github.io/sherpa/onnx/tts/pretrained_models/index.html)

### Option B: `sherpa_v2\` (Kokoro, KittenTTS, Supertonic, Matcha — `sherpa-onnx v2.0.3+`)
- `sherpa_tts_bridge_v2.dll` (precompiled in `sherpa_tts_bridge\` or built via Part 2)
- `sherpa-onnx-c-api.dll` and `onnxruntime.dll` from `sherpa-onnx-v2.0.3-win-x64-shared-MD-Release-lib.tar.bz2` (see [Releases](https://github.com/k2-fsa/sherpa-onnx/releases))
- One or more extracted v2 voice folders (e.g., `kokoro-en-v0_19`, `kitten-nano-en-v0_1-fp16`, `sherpa-onnx-supertonic-3-tts-int8-*`, `matcha-icefall-*`)

> **Note:** Both folders keep their own `sherpa-onnx-c-api.dll` and `onnxruntime.dll` isolated. `Yutani.Audio.PiperTTS` loads each bridge with its own DLL search directory (`LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR`) so v1 and v2 runtimes coexist safely in the same process without conflicts.

---

## Part 2: Building the Bridge DLLs in Lazarus (Optional)

If you want to compile or customize the bridge DLLs yourself:

1. Install **Lazarus (64-bit Windows)** with FreePascal 3.2.2+.
2. Open `sherpa_tts_bridge\sherpa_tts_bridge.lpi` (for v1.13.8) or `sherpa_tts_bridge\sherpa_tts_bridge_v2.lpi` (for v2.0.3+) in Lazarus.
3. Verify the target settings under **Project → Project Options (`Shift + Ctrl + F11`) → Compiler Options → Config and Target**:
   - **Target OS (`-T`):** `Win64`
   - **Target CPU family (`-P`):** `x86_64`
4. Press **Ctrl + F9** to compile `sherpa_tts_bridge.dll` / `sherpa_tts_bridge_v2.dll`.
5. Copy the resulting DLL into your application's `sherpa\` or `sherpa_v2\` directory accordingly.

---

## Why Dual Bridges (`v1.13.8` + `v2.0.3+`)?

Starting with **`sherpa-onnx v2.0.0`**, upstream removed `espeak-ng` and `piper-phonemize` due to GPL licensing changes. As a result, `v2.0.x` DLLs ignore `espeak-ng-data` and return `0 samples` for standard Piper VITS voices that rely on `espeak-ng` phonemization.

At the same time, newer model families (**Kokoro**, **KittenTTS**, **Supertonic**, **Matcha**) require the updated C-API structs introduced in **`v2.0.x`**. Running both bridges side by side gives you:
- **Full `espeak-ng` Piper compatibility** via `sherpa\` (`v1.13.8`)
- **Full next-gen multi-architecture support** via `sherpa_v2\` (`v2.0.3+`)