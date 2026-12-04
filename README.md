# PiperTTS4Delphi (`Yutani.Audio.PiperTTS`)

Fast, **100% offline neural Text-to-Speech (Piper TTS via Sherpa-ONNX)** for **Delphi 11 / 12 / 13 (Win64)** — zero C-header hassle via a lightweight **FreePascal/Lazarus bridge DLL** (`sherpa_tts_bridge.dll`) + automatic **Windows SAPI fallback**.    

> **Pair it with Offline Text-to-Speech:** Looking for fast, natural-sounding offline voice synthesis in Delphi to go with Vosk? Check out my **[Delphi Piper TTS Wrapper](https://github.com/LaMitaOne/Vosk4Delphi)** — together they give your Delphi apps 100% local speech recognition and voice output.
                  
[![Ask DeepWiki](https://deepwiki.com/badge.svg)](https://deepwiki.com/LaMitaOne/PiperTTS4Delphi)    

PiperTTS4Delphi talking with GLaDOS voice - Yutani C.H.A.O.S. https://github.com/LaMitaOne/Yutani.CHAOS    
      
https://github.com/user-attachments/assets/ea00aa21-54c7-4403-a10e-86d1bb049e98    
             
<img width="719" height="573" alt="Unbenannt" src="https://github.com/user-attachments/assets/06d37a6e-73a7-4838-b1be-b732a555f52f" />


Instead of wrestling with hundreds of C macros, struct alignments, and cross-compiler ABI quirks in Delphi, `PiperTTS4Delphi` compiles the official FreePascal `sherpa_onnx` unit into a tiny 5-function C bridge DLL (`sherpa_tts_bridge.lpr`) and gives you both a minimal VCL demo (`uMain.pas`) and a full threaded engine wrapper (`Yutani.Audio.PiperTTS.pas`).

---

## Features

- **100% Offline & Local:** Runs completely on your CPU via ONNX Runtime — no cloud API, no API keys, no internet connection required.
- **High-Quality Neural Voices:** Supports official Piper VITS models (`de_DE-glados-medium`, `en_US-amy-medium`, `en_US-libritts_r-medium`, and 100+ voices across dozens of languages).
- **Two Ways to Integrate:**
  - **Minimal / Direct (`Demo\uMain.pas`):** Call the 5 `SherpaBridge_*` functions directly and play/save 16-bit PCM `.wav` audio with zero third-party audio dependencies.
  - **Full Engine Wrapper (`Yutani.Audio.PiperTTS.pas`):** Threaded non-blocking synthesis, sample-chunk streaming callback for custom audio engines (MiniAudio, Raylib, FMOD, etc.), and automatic **Windows SAPI fallback** if DLLs or models are missing.
- **Zero-Crash Delayed DLL Loading:** Uses Delphi `delayed` imports so your executable starts cleanly even when the `sherpa\` folder is absent.
- **Full Lazarus Bridge Source Included:** The `sherpa_tts_bridge/` folder contains the complete Lazarus project (`sherpa_tts_bridge.lpi` / `.lpr`) so you can inspect or rebuild the bridge DLL anytime.

---    

## Quick Start

### 1. Download Runtime DLLs & a Voice Model

1. **Sherpa-ONNX Runtime DLLs (`v1.13.8`):**
   Download [`sherpa-onnx-v1.13.8-win-x64-shared-MD-Release-lib.tar.bz2`]([https://github.com](https://github.com/k2-fsa/sherpa-onnx/releases#release-v1.13.8)) and place the DLLs (`sherpa-onnx-c-api.dll`, `sherpa-onnx-cxx-api.dll`, `onnxruntime.dll`, etc.) into a `sherpa\` subfolder next to your `.exe` — together with `sherpa_tts_bridge.dll`.
   > **Important:** Use **`v1.13.8`** (not `v2.0.x`) for Piper voices that rely on `espeak-ng-data` (such as `de_DE-glados-medium` or `en_US-amy-medium`), because upstream removed `espeak-ng` starting in `sherpa-onnx 2.0.0`.
2. **Download a Piper Voice Model:**
   Download any `vits-piper-*` archive from the [Sherpa-ONNX TTS Models Release]([https://github.com](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models)) (e.g., `vits-piper-de_DE-glados-medium.tar.bz2` or `vits-piper-en_US-amy-medium.tar.bz2`) and extract it into your `sherpa\` folder.

Your runtime folder structure should look like this:

```text
YourApp.exe
└── sherpa\
    ├── sherpa_tts_bridge.dll
    ├── sherpa-onnx-c-api.dll
    ├── sherpa-onnx-cxx-api.dll
    ├── onnxruntime.dll
    └── vits-piper-de_DE-glados-medium\
        ├── de_DE-glados-medium.onnx
        ├── tokens.txt
        └── espeak-ng-data\
```

---

### 2. Minimal Usage (Direct Bridge Calls)

```pascal
const
  SHERPA_BRIDGE_DLL = 'sherpa_tts_bridge.dll';

function SherpaBridge_Init(ModelPath, TokensPath, DataDir, LexiconPath, DictDir: PAnsiChar;
  NoiseScale, NoiseScaleW, LengthScale, SilenceScale: Single;
  NumThreads, MaxNumSentences, Debug: Integer): Integer; cdecl; external SHERPA_BRIDGE_DLL delayed;
function SherpaBridge_Generate(Text: PAnsiChar; SpeakerId: Integer; Speed: Single;
  out OutSamples: PSingle; out OutNumSamples: Integer; out OutSampleRate: Integer): Integer; cdecl; external SHERPA_BRIDGE_DLL delayed;
procedure SherpaBridge_FreeSamples(Samples: PSingle); cdecl; external SHERPA_BRIDGE_DLL delayed;
procedure SherpaBridge_Shutdown; cdecl; external SHERPA_BRIDGE_DLL delayed;
```

See `Demo\uMain.pas` for the complete VCL example including folder scanning, speed/speaker controls, live playback via `sndPlaySound`, and `.wav` export.

---

### 3. Threaded Engine Wrapper (`Yutani.Audio.PiperTTS.pas`)

For real-time applications, games, or desktop avatars (such as [Yutani.CHAOS](https://github.com/LaMitaOne/Yutani.CHAOS)), `Yutani.Audio.PiperTTS.pas` wraps synthesis in a background worker thread, streams decoded PCM chunks via callback, and falls back to Windows SAPI if no Piper model is found.
    
---   
   
## License 
    
- **`Yutani.Audio.PiperTTS`, Demo & Bridge:** MIT License    
- **Sherpa-ONNX:** Apache-2.0 License https://github.com/k2-fsa/sherpa-onnx/     
