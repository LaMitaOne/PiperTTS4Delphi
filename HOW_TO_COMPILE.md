# How to Compile `PiperTTS4Delphi`

This guide explains how to build both the **Delphi Demo / Wrapper** and (optionally) the **FreePascal/Lazarus Bridge DLL (`sherpa_tts_bridge.dll`)**.

---

## Part 1: Building the Delphi Demo (`Win64`)

1. Open `Demo\SherpaPiperTtsDemo.dproj` in **Delphi 11, 12, or 13**.
2. Select the **Windows 64-bit (`Win64`)** target platform.
3. Press **F9** (or `Ctrl + F9`) to compile.
4. Make sure the `sherpa\` folder next to the compiled `SherpaPiperTtsDemo.exe` contains:
   - `sherpa_tts_bridge.dll` (precompiled in `sherpa_tts_bridge\` or built via Part 2)
   - `sherpa-onnx-c-api.dll` and `onnxruntime.dll` from https://github.com/k2-fsa/sherpa-onnx/releases      
   - At least one extracted `vits-piper-*` voice folder from https://k2-fsa.github.io/sherpa/onnx/tts/pretrained_models/index.html         

---

## Part 2: Building `sherpa_tts_bridge.dll` in Lazarus (Optional)

If you want to compile or customize the bridge DLL yourself:

1. Install **Lazarus (64-bit Windows)** with FreePascal 3.2.2+.
2. Open `sherpa_tts_bridge\sherpa_tts_bridge.lpi` in Lazarus.
3. Verify the target settings under **Project → Project Options (`Shift + Ctrl + F11`) → Compiler Options → Config and Target**:
   - **Target OS (`-T`):** `Win64`
   - **Target CPU family (`-P`):** `x86_64`
4. Press **Ctrl + F9** to compile `sherpa_tts_bridge.dll`.
5. Copy the resulting `sherpa_tts_bridge.dll` into your application's `sherpa\` directory.

---

## Why `sherpa-onnx v1.13.8` instead of `v2.0.x`?

Starting with **`sherpa-onnx v2.0.0`**, upstream removed `espeak-ng` and `piper-phonemize` due to GPL licensing changes. As a result, `v2.0.x` DLLs ignore `espeak-ng-data` and return `0 samples` for standard Piper VITS voices that rely on `espeak-ng` phonemization.

Using **`sherpa-onnx v1.13.8`** keeps full `espeak-ng` support intact so all classic Piper voices (`de_DE-glados-medium`, `en_US-amy-medium`, etc.) work out of the box.
