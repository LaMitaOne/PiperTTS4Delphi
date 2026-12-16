# PiperTTS4Delphi (`Yutani.Audio.PiperTTS`)

Fast, **100% offline neural Text-to-Speech (Piper, Kokoro, KittenTTS, Supertonic & Matcha via Sherpa-ONNX)** for **Delphi 11 / 12 / 13 (Win64)** — zero C-header hassle via lightweight **FreePascal/Lazarus dual-bridge DLLs** (`sherpa_tts_bridge.dll` + `sherpa_tts_bridge_v2.dll`) + automatic **Windows SAPI fallback**.       

L**ooking for offline Speech-to-Text to pair with Piper/Sherpa-ONNX?** Check out  **[Vosk4Delphi](https://github.com/LaMitaOne/Vosk4Delphi)** or **[Whisper4Delphi](https://github.com/LaMitaOne/Whisper4Delphi)**  for a complete offline voice assistant pipeline!    
— together they give your Delphi apps 100% local speech recognition and voice output.
                  
[![Ask DeepWiki](https://deepwiki.com/badge.svg)](https://deepwiki.com/LaMitaOne/PiperTTS4Delphi)    

PiperTTS4Delphi talking with GLaDOS voice - Yutani C.H.A.O.S. https://github.com/LaMitaOne/Yutani.CHAOS    
      
https://github.com/user-attachments/assets/ea00aa21-54c7-4403-a10e-86d1bb049e98    
             
<img height="350" alt="Unbenannt" src="https://github.com/user-attachments/assets/a8081a6a-d425-4eb5-aa77-cc1fd2cf0c48" />


Instead of wrestling with hundreds of C macros, struct alignments, and cross-compiler ABI quirks in Delphi, `PiperTTS4Delphi` compiles the official FreePascal `sherpa_onnx` units into lightweight 5-function C bridge DLLs (`sherpa_tts_bridge.lpr` for v1.13.8 Piper voices and `sherpa_tts_bridge_v2.lpr` for v2.0.3+ Kokoro, KittenTTS, Supertonic & Matcha models) and gives you both a minimal VCL demo (`uMain.pas`) and a full threaded engine wrapper (`Yutani.Audio.PiperTTS.pas`).   
  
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
  
1. **Sherpa-ONNX Runtime DLLs (`v1.13.8` and/or `v2.0.3+`):**  
   - **Classic Piper Voices (`sherpa\`):** Download [`sherpa-onnx-v1.13.8-win-x64-shared-MD-Release-lib.tar.bz2`](https://github.com/k2-fsa/sherpa-onnx/releases#release-v1.13.8) and place the DLLs (`sherpa-onnx-c-api.dll`, `onnxruntime.dll`) into a `sherpa\` subfolder next to your `.exe` — together with `sherpa_tts_bridge.dll`.  
     > **Important:** Use **`v1.13.8`** (not `v2.0.x`) for Piper voices that rely on `espeak-ng-data` (such as `de_DE-glados-medium` or `en_US-amy-medium`), because upstream removed `espeak-ng` starting in `sherpa-onnx 2.0.0`.    
   - **Next-Gen Models (`sherpa_v2\` — Optional):** Download [`sherpa-onnx-v2.0.3-win-x64-shared-MD-Release-lib.tar.bz2`](https://github.com/k2-fsa/sherpa-onnx/releases) and place its DLLs (`sherpa-onnx-c-api.dll`, `onnxruntime.dll`) into a separate `sherpa_v2\` subfolder next to your `.exe` — together with `sherpa_tts_bridge_v2.dll`.  
2. **Download Voice Models:**  
   Download any archive from the [Sherpa-ONNX TTS Models Release](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models) and extract it into the matching folder:  
   - Extract `vits-piper-*` models (e.g., `vits-piper-de_DE-glados-medium.tar.bz2`, `vits-piper-en_US-amy-medium.tar.bz2`) into `sherpa\`.    
   - Extract **Supertonic-3**, **Kokoro (multi-lang)**, **Matcha (lexicon-based)**, **ZipVoice**, or **PocketTTS** models (e.g., `sherpa-onnx-supertonic-3-tts-int8-*.tar.bz2`, `kokoro-multi-lang-v1_0.tar.bz2`, `matcha-icefall-zh-en.tar.bz2` + `vocos-22khz-univ.onnx`) into `sherpa_v2\`.   
   - *(Note: Because `sherpa-onnx v2.0.0+` removed `espeak-ng` upstream, `sherpa_v2\` requires self-contained or lexicon-based models — classic `espeak-ng-data` models belong in `sherpa\` v1.13.8.)*   
    
   
Your runtime folder structure should look like this:  
  
```text
YourApp.exe
├── sherpa\                                  # v1.13.8 runtime (Piper + espeak-ng)
│   ├── sherpa_tts_bridge.dll
│   ├── sherpa-onnx-c-api.dll
│   ├── onnxruntime.dll
│   └── vits-piper-de_DE-glados-medium\
│       ├── de_DE-glados-medium.onnx
│       ├── tokens.txt
│       └── espeak-ng-data\
│
└── sherpa_v2\                               # v2.0.3+ runtime (Kokoro, KittenTTS, Supertonic, Matcha)
    ├── sherpa_tts_bridge_v2.dll
    ├── sherpa-onnx-c-api.dll
    ├── onnxruntime.dll
    └── kokoro-en-v0_19\
        ├── model.onnx
        ├── voices.bin
        ├── tokens.txt
        └── lexicon-us-en.txt
``````  
  
---    
    
### 2. Minimal Usage (Direct Bridge Calls)  
  
Both bridge DLLs (`sherpa\sherpa_tts_bridge.dll` for v1.13.8 and `sherpa_v2\sherpa_tts_bridge_v2.dll` for v2.0.3+) export the exact same 5-function C ABI:  
  
```Pascal  
type  
  TSherpaBridgeInit = function(ModelPath, TokensPath, DataDir, LexiconPath, DictDir: PAnsiChar;  
    NoiseScale, NoiseScaleW, LengthScale, SilenceScale: Single;  
    NumThreads, MaxNumSentences, Debug: Integer): Integer; cdecl;  
  TSherpaBridgeGenerate = function(Text: PAnsiChar; SpeakerId: Integer; Speed: Single;  
    out OutSamples: PSingle; out OutNumSamples: Integer; out OutSampleRate: Integer): Integer; cdecl;  
  TSherpaBridgeFreeSamples = procedure(Samples: PSingle); cdecl;  
  TSherpaBridgeShutdown = procedure; cdecl;  
```   
   
To allow `sherpa\` (v1.13.8) and `sherpa_v2\` (v2.0.3+) to coexist in the same process without DLL name collisions, load the chosen bridge via `LoadLibraryEx` with `LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR` and resolve the function pointers with `GetProcAddress`.   
   
See `Demo\uMain.pas` for the complete VCL example including dual-folder scanning (`sherpa\` + `sherpa_v2\`), automatic v1/v2 bridge selection, speed/speaker controls, live playback via `sndPlaySound`, and `.wav` export.   
   
---   

### 3. Threaded Engine Wrapper (`Yutani.Audio.PiperTTS.pas`)

For real-time applications, games, or desktop avatars (such as [Yutani.CHAOS](https://github.com/LaMitaOne/Yutani.CHAOS)), `Yutani.Audio.PiperTTS.pas` wraps synthesis in a background worker thread, streams decoded PCM chunks via callback, and falls back to Windows SAPI if no Piper model is found.
    
---   
   
## License 
    
- **`Yutani.Audio.PiperTTS`, Demo & Bridge:** MIT License    
- **Sherpa-ONNX:** Apache-2.0 License https://github.com/k2-fsa/sherpa-onnx/     
