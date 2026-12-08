unit uMain;

{==============================================================================*
 *  uMain - VCL demo form for the sherpa-onnx TTS bridge DLLs
 *------------------------------------------------------------------------------
 *  Part of the Delphi-SherpaONNX-Piper-TTS sample repository.
 *
 *  Author : Lara Miriam Tamy Reschke / LamitaOne
 *
 *  This demo talks to the ultralight FreePascal bridge DLLs through flat C
 *  functions - no sherpa_onnx.pas, no audio engine, no third-party units
 *  needed on the Delphi side. The bridges are loaded dynamically
 *  (LoadLibraryExW + GetProcAddress), so the EXE compiles and starts even
 *  when the DLLs are missing.
 *
 *  TWO bridge generations live side by side and can BOTH be active in the
 *  same process - each in its own folder with its own sherpa-onnx runtime:
 *
 *    sherpa\sherpa_tts_bridge.dll        (v1: Piper/VITS, sherpa-onnx
 *                                         v1.13.8 runtime DLLs in sherpa\)
 *    sherpa_v2\sherpa_tts_bridge_v2.dll  (v2: Supertonic / Matcha / Kokoro /
 *                                         KittenTTS, sherpa-onnx v2.0.3
 *                                         runtime DLLs in sherpa_v2\)
 *
 *  Both DLLs export the IDENTICAL 5-parameter SherpaBridge_Init - there is
 *  no InitV2; the v2 bridge auto-detects the model architecture internally
 *  from ModelPath.
 *
 *  Expected layout on disk (next to the EXE):
 *
 *    SherpaPiperTtsDemo.exe
 *    sherpa\
 *      sherpa_tts_bridge.dll      (v1 bridge, see bridge\ in this repo)
 *      sherpa-onnx-c-api.dll      (v1.13.8, from the sherpa-onnx releases)
 *      onnxruntime.dll            (v1.13.8, from the sherpa-onnx releases)
 *      vits-piper-en_US-amy-low\  (one folder per downloaded Piper voice)
 *        en_US-amy-low.onnx
 *        tokens.txt
 *        espeak-ng-data\...
 *    sherpa_v2\
 *      sherpa_tts_bridge_v2.dll   (v2 bridge)
 *      sherpa-onnx-c-api.dll      (v2.0.3)
 *      onnxruntime.dll            (v2.0.3)
 *      kokoro-en-v0_19\           (Kokoro: model.onnx + tokens.txt +
 *                                 voices.bin; no espeak-ng-data needed)
 *      sherpa-onnx-supertonic-3-tts-int8-en\
 *                                (Supertonic bundle: duration_predictor*.onnx,
 *                                 text_encoder*.onnx, vector_estimator*.onnx,
 *                                 vocoder*.onnx, tts.json, unicode_indexer.bin,
 *                                 voice.bin - ONE dropdown entry per folder)
 *      matcha-...\                (Matcha: model.onnx + tokens.txt + espeak-ng-data
 *                                 or lexicon; vocos*.onnx ignored in the scan)
 *
 *  Contract of both bridges (bridge\sherpa_tts_bridge.lpr):
 *    SherpaBridge_Init     returns the model sample rate (> 0) on success
 *    SherpaBridge_Generate returns 1 on success and hands out DLL-owned
 *                          float32 samples (-1.0..+1.0) which the caller MUST
 *                          release with SherpaBridge_FreeSamples
 *
 *  Target: Delphi XE2+ out of the box, Win32 and Win64. Generation runs on
 *  the UI thread on purpose - keep it simple.
 *==============================================================================}

interface

uses
  System.SysUtils, System.Classes, System.Diagnostics,
  Winapi.Windows, Winapi.Messages, Winapi.MMSystem, Winapi.ShellAPI,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls,
  Vcl.ExtCtrls, Vcl.ComCtrls, Vcl.Samples.Spin;

const
  { Bridge generations. BOTH DLLs export the IDENTICAL 5-function flat C
    API (same 5-parameter SherpaBridge_Init - no InitV2; the v2 bridge
    auto-detects the model architecture internally from ModelPath).
      v1: sherpa\sherpa_tts_bridge.dll       (Piper/VITS, sherpa-onnx v1.13.8)
      v2: sherpa_v2\sherpa_tts_bridge_v2.dll (Supertonic/Matcha/Kokoro/
          KittenTTS, sherpa-onnx v2.0.3) }
  SHERPA_BRIDGE_DLL_V1 = 'sherpa_tts_bridge.dll';
  SHERPA_BRIDGE_DLL_V2 = 'sherpa_tts_bridge_v2.dll';
  SHERPA_DIR_V1 = 'sherpa';
  SHERPA_DIR_V2 = 'sherpa_v2';

  { Ready-to-use Piper voices for sherpa-onnx (tar.bz2 archives containing
    the .onnx model, tokens.txt and espeak-ng-data\). }
  PIPER_VOICES_URL = 'https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models';

  { Piper default VITS parameters (see the sherpa-onnx piper examples); the
    demo keeps them fixed - speed and speaker are Generate-time parameters. }
  PIPER_NOISE_SCALE   = 0.667;
  PIPER_NOISE_SCALE_W = 0.8;
  PIPER_LENGTH_SCALE  = 1.0;
  PIPER_SILENCE_SCALE = 0.2;

{##############################################################################}
{# FPC bridge DLLs - DYNAMIC dual loading (LoadLibraryExW + GetProcAddress)   #}
{#                                                                            #}
{# TWO bridge generations, loaded independently by full path so both can be   #}
{# active in the same process:                                                #}
{#   v1: <EXE>\sherpa\sherpa_tts_bridge.dll      (sherpa-onnx v1.13.8)       #}
{#   v2: <EXE>\sherpa_v2\sherpa_tts_bridge_v2.dll (sherpa-onnx v2.0.3)       #}
{# Both export the IDENTICAL flat C API - no InitV2! The v2 bridge            #}
{# auto-detects the model architecture (Supertonic / Matcha / Kokoro /        #}
{# KittenTTS) internally from ModelPath.                                      #}
{##############################################################################}

type
  TSherpaBridgeVersionProc = function: PAnsiChar; cdecl;

  TSherpaBridgeInitProc = function(ModelPath, TokensPath, DataDir, LexiconPath, DictDir: PAnsiChar;
    NoiseScale, NoiseScaleW, LengthScale, SilenceScale: Single;
    NumThreads, MaxNumSentences, Debug: Integer): Integer; cdecl;

  TSherpaBridgeGenerateProc = function(Text: PAnsiChar; SpeakerId: Integer; Speed: Single;
    out OutSamples: PSingle; out NumSamples: Integer; out SampleRate: Integer): Integer; cdecl;

  TSherpaBridgeFreeSamplesProc = procedure(Samples: PSingle); cdecl;

  TSherpaBridgeShutdownProc = procedure; cdecl;

  { Which bridge generation serves a voice / is loaded. }
  TBridgeGen = (bgNone, bgV1, bgV2);

  { State of ONE loaded bridge. }
  TBridgeState = record
    Module: THandle;
    Available: Boolean;
    Version: string;
    Status: string;
    Init: TSherpaBridgeInitProc;
    Generate: TSherpaBridgeGenerateProc;
    FreeSamples: TSherpaBridgeFreeSamplesProc;
    Shutdown: TSherpaBridgeShutdownProc;
  end;

  { One dropdown entry. Keeping kind + paths + bridge in ONE record makes
    the list impossible to desynchronize (no parallel TStringLists that
    would need to be sorted in lockstep). }
  TVoiceKind = (vkPiper, vkSupertonic, vkKokoro, vkMatcha);

  TVoiceEntry = record
    Kind: TVoiceKind;
    Bridge: TBridgeGen;      // which bridge generation runs this voice
    Path: string;            // model file (Piper/Kokoro/Matcha) or bundle folder/file (Supertonic)
    Display: string;         // dropdown text: relative path incl. root folder
  end;

type
  TMainForm = class(TForm)
    pnlHeader: TPanel;
    lblModel: TLabel;
    cboModel: TComboBox;
    btnBrowse: TButton;
    btnRescan: TButton;
    btnVoices: TButton;
    lblSpeed: TLabel;
    trkSpeed: TTrackBar;
    lblSpeedValue: TLabel;
    lblSpeaker: TLabel;
    speSpeaker: TSpinEdit;
    btnSpeak: TButton;
    btnSaveWav: TButton;
    sbMain: TStatusBar;
    pnlBody: TPanel;
    pnlLog: TPanel;
    lblLog: TLabel;
    memLog: TMemo;
    pnlText: TPanel;
    lblText: TLabel;
    memText: TMemo;
    dlgOpenModel: TOpenDialog;
    dlgSaveWav: TSaveDialog;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnRescanClick(Sender: TObject);
    procedure btnBrowseClick(Sender: TObject);
    procedure cboModelChange(Sender: TObject);
    procedure btnVoicesClick(Sender: TObject);
    procedure trkSpeedChange(Sender: TObject);
    procedure btnSpeakClick(Sender: TObject);
    procedure btnSaveWavClick(Sender: TObject);
  private
    FBridgesChecked: Boolean;   // LoadBridges has run
    FBrV1: TBridgeState;        // v1: sherpa\sherpa_tts_bridge.dll (Piper/VITS)
    FBrV2: TBridgeState;        // v2: sherpa_v2\sherpa_tts_bridge_v2.dll (Supertonic/Matcha/Kokoro/Kitten)
    FVoiceReady: Boolean;       // a model is initialized inside the ACTIVE bridge
    FActiveGen: TBridgeGen;     // which bridge generation holds the loaded voice
    FLoadedModelPath: string;   // model path currently loaded in the active bridge
    FSampleRate: Integer;       // sample rate of the loaded voice
    FModelPath: string;         // selected model file / Supertonic bundle path
    FSelectedKind: TVoiceKind;  // kind of the selected dropdown entry
    FSelectedGen: TBridgeGen;   // bridge generation for the selected entry
    FTokensPath: string;        // tokens.txt next to the model ('' = missing)
    FEspeakDataDir: string;     // espeak-ng-data\ next to the model
    FLexiconPath: string;       // lexicon.txt next to the model (optional)
    FDictDir: string;           // dict\ next to the model (optional)
    FVoices: TArray<TVoiceEntry>; // ALL dropdown entries (single source of truth)
    FWaveStream: TMemoryStream; // last rendered WAV; must stay alive for playback
    FLastGenMs: Int64;          // duration of the last SherpaBridge_Generate
    FGenerating: Boolean;       // reentrancy guard (ProcessMessages below re-pumps the queue)
    function GetExeDir: string;
    function GetSherpaDir: string;   // <EXE>\sherpa\
    function GetSherpaV2Dir: string; // <EXE>\sherpa_v2\
    procedure Log(const AMsg: string);
    procedure LogFmt(const AMsg: string; const AArgs: array of const);
    procedure LoadBridges;           // loads BOTH bridge DLLs independently
    procedure LoadBridgeState(var ABridge: TBridgeState; const ADllRelPath: string);
    function EnsureVoiceReady: Boolean;
    procedure ScanModels;
    procedure AddPiperModelsFromDir(const ADir: string; AGen: TBridgeGen);
    procedure AddV2VoicesFromDir(const ADir: string);
    function AddVoice(AKind: TVoiceKind; AGen: TBridgeGen; const APath, ADisplay: string): Integer;
    procedure ResolveSelectedModel;
    function ActiveBridgeGenerate: TSherpaBridgeGenerateProc;
    function ActiveBridgeFreeSamples: TSherpaBridgeFreeSamplesProc;
    function GenerateAudio: Boolean;
    procedure BuildWav(const ASamples: PSingle; ANumSamples, ASampleRate: Integer);
    procedure PlayWave;
    procedure UpdateStatus;
  end;

var
  MainForm: TMainForm;

implementation

{$R *.dfm}

{##############################################################################}
{# Small helpers                                                              #}
{##############################################################################}

{ Converts a path for the bridge: onnxruntime prefers forward slashes and the
  C API expects UTF-8. Returns nil for '' so we can pass clean NULL pointers;
  ABuf must stay alive while the caller uses the result. }

function BridgePath(const S: string; out ABuf: UTF8String): PAnsiChar;
begin
  if S = '' then
  begin
    ABuf := '';
    Result := nil;
  end
  else
  begin
    ABuf := UTF8String(StringReplace(S, '\', '/', [rfReplaceAll]));
    Result := PAnsiChar(ABuf);
  end;
end;

{ Typographic characters are poison for espeak-ng inside sherpa-onnx: en/em
  dashes, German low/high quotes, the curly apostrophe and the ellipsis
  frequently make the tokenizer bail out. Normalize to plain ASCII BEFORE the
  text reaches the C API. }

function NormalizeText(const AText: string): string;
begin
  Result := AText;
  Result := StringReplace(Result, #$2013, '-', [rfReplaceAll]);   // en dash
  Result := StringReplace(Result, #$2014, '-', [rfReplaceAll]);   // em dash
  Result := StringReplace(Result, #$201E, '"', [rfReplaceAll]);   // German low quote
  Result := StringReplace(Result, #$201C, '"', [rfReplaceAll]);   // left double quote
  Result := StringReplace(Result, #$201D, '"', [rfReplaceAll]);   // right double quote
  Result := StringReplace(Result, #$2019, '''', [rfReplaceAll]);  // curly apostrophe
  Result := StringReplace(Result, #$2026, '...', [rfReplaceAll]); // ellipsis
end;

{##############################################################################}
{# Form lifecycle / logging                                                   #}
{##############################################################################}

procedure TMainForm.FormCreate(Sender: TObject);
begin
  FWaveStream := TMemoryStream.Create;
  FLastGenMs := 0;
  FGenerating := False;
  FBridgesChecked := False;
  FillChar(FBrV1, SizeOf(FBrV1), 0);
  FillChar(FBrV2, SizeOf(FBrV2), 0);
  FVoiceReady := False;
  FActiveGen := bgNone;
  FLoadedModelPath := '';
  FSampleRate := 0;
  FModelPath := '';
  FSelectedKind := vkPiper;
  FSelectedGen := bgNone;
  FTokensPath := '';
  FEspeakDataDir := '';
  FLexiconPath := '';
  FDictDir := '';
  SetLength(FVoices, 0);

  Log('Delphi-SherpaONNX-TTS demo starting (dual bridge: Piper + Supertonic/Matcha/Kokoro).');
  LogFmt('EXE folder: %s', [GetExeDir]);

  LoadBridges;       // loads sherpa\sherpa_tts_bridge.dll AND sherpa_v2\sherpa_tts_bridge_v2.dll
  ScanModels;        // fills the dropdown from sherpa\*.onnx + sherpa_v2\ voices
  UpdateStatus;
end;
procedure TMainForm.FormDestroy(Sender: TObject);
begin
  // stop async playback BEFORE the WAV stream goes away
  sndPlaySound(nil, 0);

  { Release the model inside the ACTIVE bridge (if any). Shutdown is nil
    when its bridge DLL was never loaded - then there is nothing to shut
    down. try..except guards against a bridge-internal error. }
  if FVoiceReady then
  begin
    if FActiveGen = bgV1 then
    begin
      if Assigned(FBrV1.Shutdown) then
      begin
        try
          FBrV1.Shutdown();
        except
          // bridge vanished - nothing more to free
        end;
      end;
    end
    else if FActiveGen = bgV2 then
    begin
      if Assigned(FBrV2.Shutdown) then
      begin
        try
          FBrV2.Shutdown();
        except
          // bridge vanished - nothing more to free
        end;
      end;
    end;
  end;

  // The LoadLibraryExW handles stay loaded (the function pointers point
  // into the modules); Windows frees them at process exit.
  FreeAndNil(FWaveStream);
  SetLength(FVoices, 0);
end;
procedure TMainForm.Log(const AMsg: string);
begin
  memLog.Lines.Add(FormatDateTime('hh:nn:ss  ', Now) + AMsg);
  SendMessage(memLog.Handle, EM_LINESCROLL, 0, memLog.Lines.Count); // stick to the bottom
end;

procedure TMainForm.LogFmt(const AMsg: string; const AArgs: array of const);
begin
  Log(Format(AMsg, AArgs));
end;

function TMainForm.GetExeDir: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
end;

function TMainForm.GetSherpaDir: string;
begin
  Result := GetExeDir + 'sherpa\';
end;

function TMainForm.GetSherpaV2Dir: string;
begin
  Result := GetExeDir + 'sherpa_v2\';
end;

procedure TMainForm.UpdateStatus;
begin
  // panel 0: bridge generations + sherpa-onnx versions
  if FBrV1.Available or FBrV2.Available then
  begin
    if FBrV1.Available and FBrV2.Available then
      sbMain.Panels[0].Text := 'v1 ' + FBrV1.Version + ' / v2 ' + FBrV2.Version
    else if FBrV1.Available then
      sbMain.Panels[0].Text := 'sherpa-onnx v1 ' + FBrV1.Version
    else
      sbMain.Panels[0].Text := 'sherpa-onnx v2 ' + FBrV2.Version;
  end
  else
    sbMain.Panels[0].Text := 'no bridge DLL found';

  // panel 1: voice state / sample rate
  if FVoiceReady then
  begin
    if FActiveGen = bgV2 then
      sbMain.Panels[1].Text := Format('%d Hz (v2)', [FSampleRate])
    else
      sbMain.Panels[1].Text := Format('%d Hz (v1)', [FSampleRate])
  end
  else if FModelPath <> '' then
    sbMain.Panels[1].Text := 'voice selected'
  else
    sbMain.Panels[1].Text := 'no voice';

  // panel 2: duration of the last generation
  if FLastGenMs > 0 then
    sbMain.Panels[2].Text := Format('last: %d ms', [FLastGenMs])
  else
    sbMain.Panels[2].Text := 'ready';
end;

{##############################################################################}
{# Bridge / model handling                                                    #}
{##############################################################################}

{ Loads ONE bridge generation from a full DLL path with LoadLibraryExW +
  LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR: the DLL's own folder is the FIRST
  search location for its dependencies, so the v1 bridge resolves its
  sherpa-onnx-c-api.dll / onnxruntime.dll v1.13.8 from sherpa\ and the
  v2 bridge resolves its v2.0.3 runtime from sherpa_v2\ - both bridge
  generations can be active in the same process without version
  collisions, independent of the current directory. }

procedure TMainForm.LoadBridgeState(var ABridge: TBridgeState;
  const ADllRelPath: string);
const
  LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR = $00000100;
  LOAD_LIBRARY_SEARCH_DEFAULT_DIRS = $00001000;
var
  FullPath: string;
  OldMode: Cardinal;
begin
  ABridge.Available := False;
  ABridge.Module := 0;
  ABridge.Init := nil;
  ABridge.Generate := nil;
  ABridge.FreeSamples := nil;
  ABridge.Shutdown := nil;
  ABridge.Version := '';
  ABridge.Status := '';

  FullPath := GetExeDir + ADllRelPath;

  if not FileExists(FullPath) then
  begin
    ABridge.Status := Format('"%s" not found in %s.', [ExtractFileName(ADllRelPath),
      ExtractFileDir(ADllRelPath)]);
    Exit;
  end;

  OldMode := SetErrorMode(SEM_FAILCRITICALERRORS);
  try
    ABridge.Module := LoadLibraryExW(PChar(FullPath), 0,
      LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR or LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
  finally
    SetErrorMode(OldMode);
  end;

  if ABridge.Module = 0 then
  begin
    ABridge.Status := Format('"%s" not loadable (Win32 error %d) - check that ' +
      'sherpa-onnx-c-api.dll and onnxruntime.dll sit NEXT TO IT in the same ' +
      'folder and match its version.', [ExtractFileName(ADllRelPath), GetLastError]);
    Exit;
  end;

  { Both generations export the IDENTICAL 5 symbols (no InitV2 - the v2
    bridge auto-detects the model architecture from ModelPath). }
  ABridge.Init := TSherpaBridgeInitProc(GetProcAddress(ABridge.Module, 'SherpaBridge_Init'));
  ABridge.Generate := TSherpaBridgeGenerateProc(GetProcAddress(ABridge.Module, 'SherpaBridge_Generate'));
  ABridge.FreeSamples := TSherpaBridgeFreeSamplesProc(GetProcAddress(ABridge.Module, 'SherpaBridge_FreeSamples'));
  ABridge.Shutdown := TSherpaBridgeShutdownProc(GetProcAddress(ABridge.Module, 'SherpaBridge_Shutdown'));

  if (not Assigned(ABridge.Init)) or (not Assigned(ABridge.Generate)) or
     (not Assigned(ABridge.FreeSamples)) or (not Assigned(ABridge.Shutdown)) then
  begin
    ABridge.Status := Format('"%s" does not export the full bridge API.',
      [ExtractFileName(ADllRelPath)]);
    ABridge.Module := 0;
    Exit;
  end;

  try
    ABridge.Version := string(AnsiString(TSherpaBridgeVersionProc(
      GetProcAddress(ABridge.Module, 'SherpaBridge_Version'))()));
  except
    ABridge.Version := 'unknown';
  end;
  ABridge.Available := True;
end;

procedure TMainForm.LoadBridges;
begin
  if FBridgesChecked then
    Exit;
  FBridgesChecked := True;

  // Both bridges load INDEPENDENTLY - a missing/broken v2 does not stop v1.
  LoadBridgeState(FBrV1, SHERPA_DIR_V1 + '\' + SHERPA_BRIDGE_DLL_V1);
  LoadBridgeState(FBrV2, SHERPA_DIR_V2 + '\' + SHERPA_BRIDGE_DLL_V2);

  if FBrV1.Available then
    LogFmt('sherpa\%s loaded (v1, Piper/VITS) - sherpa-onnx version: %s',
      [SHERPA_BRIDGE_DLL_V1, FBrV1.Version])
  else
    LogFmt('v1 bridge not available: %s', [FBrV1.Status]);

  if FBrV2.Available then
    LogFmt('sherpa_v2\%s loaded (v2, Supertonic/Matcha/Kokoro/Kitten) - sherpa-onnx version: %s',
      [SHERPA_BRIDGE_DLL_V2, FBrV2.Version])
  else
    LogFmt('v2 bridge not available: %s', [FBrV2.Status]);
end;


function TMainForm.EnsureVoiceReady: Boolean;
var
  SampleRate: Integer;
  ModelBuf, TokensBuf, DataBuf, LexBuf, DictBuf: UTF8String;
  OldDir: string;
  Br: ^TBridgeState;
  BrName: string;
begin
  Result := False;

  LoadBridges;
  if FModelPath = '' then
  begin
    Log('No voice selected - pick one in the dropdown or use Browse...');
    Exit;
  end;

  // ---- pick the bridge generation for the selected voice ----
  if FSelectedGen = bgV2 then
  begin
    Br := @FBrV2;
    BrName := 'sherpa_v2\' + SHERPA_BRIDGE_DLL_V2;
  end
  else if FSelectedGen = bgV1 then
  begin
    Br := @FBrV1;
    BrName := 'sherpa\' + SHERPA_BRIDGE_DLL_V1;
  end
  else
  begin
    Log('No bridge for this voice - is the bridge DLL installed?');
    Exit;
  end;
  if not Br.Available then
  begin
    LogFmt('%s is not loaded: %s', [BrName, Br.Status]);
    Exit;
  end;

  // ---- kind-specific companion checks (ScanModels already validated,
  //      this re-checks so browsed voices get the same guard) ----
  case FSelectedKind of
    vkSupertonic:
      ; // the v2 bridge discovers the bundle files itself (tts.json
        // sanity-check happened in ResolveSelectedModel)
    vkKokoro:
      if (FTokensPath = '') or (not FileExists(FTokensPath)) then
      begin
        Log('tokens.txt not found next to the Kokoro/Kitten model - cannot init the voice.');
        Exit;
      end;
    vkPiper, vkMatcha:
    begin
      if FTokensPath = '' then
      begin
        Log('tokens.txt not found next to the model - cannot init the voice.');
        Exit;
      end;
      if (FEspeakDataDir = '') and (FLexiconPath = '') then
      begin
        Log('Neither espeak-ng-data\ nor lexicon.txt found next to the model - ' +
          'cannot init the voice.');
        Exit;
      end;
    end;
  end;

  if FVoiceReady and (FLoadedModelPath = FModelPath) then
    Exit(True); // the selected voice is already initialized

  // ---- release the old model in ITS bridge (v1 and v2 are independent) ----
  if FVoiceReady then
  begin
    if (FActiveGen = bgV1) and Assigned(FBrV1.Shutdown) then
    begin
      try
        FBrV1.Shutdown();
      except
        // bridge never had a model - nothing to shut down
      end;
    end
    else if (FActiveGen = bgV2) and Assigned(FBrV2.Shutdown) then
    begin
      try
        FBrV2.Shutdown();
      except
        // bridge never had a model - nothing to shut down
      end;
    end;
    FVoiceReady := False;
    FActiveGen := bgNone;
    FLoadedModelPath := '';
    FSampleRate := 0;
  end;

  LogFmt('Loading voice via %s (can take a few seconds): %s', [BrName, FModelPath]);
  Application.ProcessMessages; // let the log paint before the blocking init

  { The bridge does its own file IO relative to the current directory, so we
    switch to the model folder around the call, like the reference unit does. }
  OldDir := GetCurrentDir;
  if (FSelectedKind <> vkSupertonic) and DirectoryExists(ExtractFileDir(FModelPath)) then
    SetCurrentDir(ExtractFileDir(FModelPath))
  else if (FSelectedKind = vkSupertonic) and DirectoryExists(ExtractFileDir(ExcludeTrailingPathDelimiter(FModelPath))) then
    SetCurrentDir(ExtractFileDir(ExcludeTrailingPathDelimiter(FModelPath)));
  try
    try
      SampleRate := Br.Init(
        BridgePath(FModelPath, ModelBuf),
        BridgePath(FTokensPath, TokensBuf),
        BridgePath(FEspeakDataDir, DataBuf),
        BridgePath(FLexiconPath, LexBuf),
        BridgePath(FDictDir, DictBuf),
        PIPER_NOISE_SCALE, PIPER_NOISE_SCALE_W, PIPER_LENGTH_SCALE,
        PIPER_SILENCE_SCALE, 1 {NumThreads}, 1 {MaxNumSentences}, 0 {Debug});
    except
      on E: Exception do
      begin
        SampleRate := 0;
        LogFmt('SherpaBridge_Init raised: %s', [E.Message]);
      end;
    end;
  finally
    SetCurrentDir(OldDir);
  end;

  if SampleRate <= 0 then
  begin
    Log('SherpaBridge_Init failed (returned <= 0) - check the model files and ' +
      'the onnxruntime DLL version.');
    Exit(False);
  end;

  FVoiceReady := True;
  FActiveGen := FSelectedGen;
  FLoadedModelPath := FModelPath;
  FSampleRate := SampleRate;
  LogFmt('Voice ready (%s) - sample rate: %d Hz', [BrName, FSampleRate]);
  Result := True;
end;

{##############################################################################}
{# Model discovery                                                            #}
{##############################################################################}

{ Appends one voice entry; returns its index. Display text comes
  pre-built (relative path INCLUDING the root folder). }

function TMainForm.AddVoice(AKind: TVoiceKind; AGen: TBridgeGen;
  const APath, ADisplay: string): Integer;
begin
  SetLength(FVoices, Length(FVoices) + 1);
  FVoices[High(FVoices)].Kind := AKind;
  FVoices[High(FVoices)].Bridge := AGen;
  FVoices[High(FVoices)].Path := APath;
  FVoices[High(FVoices)].Display := ADisplay;
  Result := High(FVoices);
end;

{ v1 scan (sherpa\): every *.onnx EXCEPT Supertonic bundle files (a
  bundle never belongs in sherpa\, but be defensive - if someone drops
  one there it still must not appear as four broken Piper models). }

procedure TMainForm.AddPiperModelsFromDir(const ADir: string; AGen: TBridgeGen);
var
  SR: TSearchRec;
  Lower: string;
begin
  if FindFirst(ADir + '*.onnx', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Attr and faDirectory) = 0 then
      begin
        Lower := LowerCase(SR.Name);
        if (Lower = 'tts.json') or (Pos('duration_predictor', Lower) = 1) or
           (Pos('text_encoder', Lower) = 1) or (Pos('vector_estimator', Lower) = 1) or
           (Pos('vocoder', Lower) = 1) or (Pos('vocos', Lower) = 1) then
          Continue; // Supertonic/Matcha companion files are not standalone models
        AddVoice(vkPiper, AGen, ADir + SR.Name, '');
      end;
    until FindNext(SR) <> 0;
  finally
    System.SysUtils.FindClose(SR);
  end;
end;

{ v2 scan (sherpa_v2\<voice>\): classifies each subfolder and adds
  - ONE Supertonic entry per bundle folder (tts.json or
    duration_predictor*.onnx present; text_encoder*, vector_estimator*,
    vocoder* files are ignored),
  - ONE model entry per Kokoro/Kitten folder (voices.bin present),
  - ONE model entry per Matcha folder (vocos*.onnx present; the vocos
    file itself is ignored in the listing),
  - every other *.onnx as a plain v2 model. }

procedure TMainForm.AddV2VoicesFromDir(const ADir: string);
var
  SR: TSearchRec;
  Dir, Lower: string;
  IsSupertonic, HasVoicesBin, HasVocos: Boolean;
begin
  Dir := IncludeTrailingPathDelimiter(ADir);
  Lower := LowerCase(ADir);

  // classify the folder by its marker files / name
  IsSupertonic := FileExists(Dir + 'tts.json') or
    FileExists(Dir + 'duration_predictor.onnx');
  HasVoicesBin := FileExists(Dir + 'voices.bin');
  HasVocos := False;
  if FindFirst(Dir + 'vocos*.onnx', faAnyFile, SR) = 0 then
  begin
    HasVocos := True;
    System.SysUtils.FindClose(SR);
  end;

  // 1) Supertonic bundle -> exactly ONE entry for the whole folder
  if IsSupertonic then
  begin
    AddVoice(vkSupertonic, bgV2, ExcludeTrailingPathDelimiter(Dir), '');
    Exit;
  end;

  // 2) Kokoro / KittenTTS -> one entry per model .onnx (voices.bin is
  //    detected by the bridge; tokens.txt required)
  if HasVoicesBin or (Pos('kokoro', Lower) > 0) or (Pos('kitten', Lower) > 0) then
  begin
    if FindFirst(Dir + '*.onnx', faAnyFile, SR) = 0 then
    try
      repeat
        if (SR.Attr and faDirectory) = 0 then
        begin
          Lower := LowerCase(SR.Name);
          if (Pos('duration_predictor', Lower) = 1) or (Pos('text_encoder', Lower) = 1) or
             (Pos('vector_estimator', Lower) = 1) or (Pos('vocoder', Lower) = 1) or
             (Pos('vocos', Lower) = 1) then
            Continue;
          AddVoice(vkKokoro, bgV2, Dir + SR.Name, '');
        end;
      until FindNext(SR) <> 0;
    finally
      System.SysUtils.FindClose(SR);
    end;
    Exit;
  end;

  // 3) Matcha -> the main model .onnx only (vocos*.onnx ignored);
  //    needs tokens.txt + espeak-ng-data or lexicon (checked at load)
  if HasVocos or (Pos('matcha', Lower) > 0) then
  begin
    if FindFirst(Dir + '*.onnx', faAnyFile, SR) = 0 then
    try
      repeat
        if (SR.Attr and faDirectory) = 0 then
        begin
          Lower := LowerCase(SR.Name);
          if Pos('vocos', Lower) = 1 then
            Continue; // vocos vocoder is a companion file
          AddVoice(vkMatcha, bgV2, Dir + SR.Name, '');
        end;
      until FindNext(SR) <> 0;
    finally
      System.SysUtils.FindClose(SR);
    end;
    Exit;
  end;

  // 4) anything else with a .onnx -> plain v2 model (same companion
  //    contract as v1: tokens.txt + espeak-ng-data or lexicon)
  AddPiperModelsFromDir(Dir, bgV2);
end;

procedure TMainForm.ScanModels;
var
  Root: string;
  SR: TSearchRec;
  I, FirstV2: Integer;
  ExeDir: string;

  { Sorts FVoices by Display within a range - the record array keeps
    kind/bridge/path locked to their entry, so nothing can scramble. }

  procedure SortVoices(FromIdx, ToIdx: Integer);
  var
    A, B: Integer;
    Tmp: TVoiceEntry;
  begin
    for A := FromIdx to ToIdx - 1 do
      for B := A + 1 to ToIdx do
        if CompareText(FVoices[A].Display, FVoices[B].Display) > 0 then
        begin
          Tmp := FVoices[A];
          FVoices[A] := FVoices[B];
          FVoices[B] := Tmp;
        end;
  end;

begin
  ExeDir := GetExeDir;

  cboModel.Items.BeginUpdate;
  try
    cboModel.Items.Clear;
    SetLength(FVoices, 0);

    // ---- sherpa\ (v1: Piper/VITS) ----
    Root := GetSherpaDir;
    if DirectoryExists(Root) then
    begin
      AddPiperModelsFromDir(Root, bgV1); // models directly in sherpa\
      if FindFirst(Root + '*.*', faDirectory, SR) = 0 then
      try
        repeat
          if ((SR.Attr and faDirectory) <> 0) and (SR.Name <> '.') and
            (SR.Name <> '..') then
            AddPiperModelsFromDir(Root + SR.Name + '\', bgV1);
        until FindNext(SR) <> 0;
      finally
        System.SysUtils.FindClose(SR);
      end;
    end;

    // build v1 display texts: 'sherpa\<voice>\<model>.onnx'
    for I := 0 to High(FVoices) do
      if FVoices[I].Bridge = bgV1 then
        FVoices[I].Display := SHERPA_DIR_V1 + '\' +
          Copy(FVoices[I].Path, Length(ExeDir) + Length(SHERPA_DIR_V1) + 2, MaxInt);

    // ---- sherpa_v2\ (v2: Supertonic / Matcha / Kokoro / Kitten) ----
    FirstV2 := Length(FVoices);
    Root := GetSherpaV2Dir;
    if DirectoryExists(Root) then
    begin
      if FindFirst(Root + '*.*', faDirectory, SR) = 0 then
      try
        repeat
          if ((SR.Attr and faDirectory) <> 0) and (SR.Name <> '.') and
            (SR.Name <> '..') then
            AddV2VoicesFromDir(Root + SR.Name + '\');
        until FindNext(SR) <> 0;
      finally
        System.SysUtils.FindClose(SR);
      end;
    end;

    // build v2 display texts: 'sherpa_v2\<voice>\<file>' or
    // 'sherpa_v2\<bundle-folder> [Supertonic]'
    for I := FirstV2 to High(FVoices) do
      if FVoices[I].Kind = vkSupertonic then
        FVoices[I].Display := SHERPA_DIR_V2 + '\' +
          Copy(FVoices[I].Path, Length(ExeDir) + Length(SHERPA_DIR_V2) + 2, MaxInt) +
          ' [Supertonic]'
      else
        FVoices[I].Display := SHERPA_DIR_V2 + '\' +
          Copy(FVoices[I].Path, Length(ExeDir) + Length(SHERPA_DIR_V2) + 2, MaxInt);

    // deterministic order: v1 block, then v2 block (each alphabetical)
    SortVoices(0, FirstV2 - 1);
    if FirstV2 <= High(FVoices) then
      SortVoices(FirstV2, High(FVoices));

    // fill the dropdown from the ONE record array
    for I := 0 to High(FVoices) do
      cboModel.Items.Add(FVoices[I].Display);
  finally
    cboModel.Items.EndUpdate;
  end;

  if cboModel.Items.Count > 0 then
  begin
    cboModel.ItemIndex := 0;
    LogFmt('%d voice(s) found (sherpa\: %d, sherpa_v2\: %d).',
      [cboModel.Items.Count, FirstV2, cboModel.Items.Count - FirstV2]);
  end
  else
    Log('No voices found in sherpa\ or sherpa_v2\ - use "Browse..." or click ' +
      '"Download Piper Voices (GitHub)" to get one.');

  ResolveSelectedModel; // logs the selected voice + detected companion files
  UpdateStatus;
end;

{ Takes the selected dropdown entry (TVoiceEntry) and resolves the
  companion files the chosen bridge expects - kind dependent:

    Piper (v1) / Matcha (v2): tokens.txt (required), espeak-ng-data\ or
      lexicon.txt (required), dict\ (optional).
    Kokoro / Kitten (v2): tokens.txt (required); voices.bin is detected
      by the bridge; NO espeak-ng-data / lexicon needed.
    Supertonic (v2): nothing to resolve - the v2 bridge derives the
      bundle folder itself and discovers all companion files. }

procedure TMainForm.ResolveSelectedModel;
var
  Idx: Integer;
  Dir: string;
begin
  FModelPath := '';
  FTokensPath := '';
  FEspeakDataDir := '';
  FLexiconPath := '';
  FDictDir := '';
  FSelectedKind := vkPiper;
  FSelectedGen := bgNone;

  Idx := cboModel.ItemIndex;
  if (Idx >= 0) and (Idx <= High(FVoices)) then
  begin
    FSelectedKind := FVoices[Idx].Kind;
    FSelectedGen := FVoices[Idx].Bridge;
    FModelPath := FVoices[Idx].Path;
  end
  else
  begin
    UpdateStatus;
    Exit;
  end;

  { A new voice invalidates the engine state in the bridge - it gets
    re-initialized lazily by the next Speak / Save WAV. }
  FVoiceReady := False;
  FActiveGen := bgNone;
  FLoadedModelPath := '';
  FSampleRate := 0;

  // ---- Supertonic: one bundle entry, nothing to resolve ----
  if FSelectedKind = vkSupertonic then
  begin
    Dir := IncludeTrailingPathDelimiter(FModelPath);
    LogFmt('Supertonic bundle: %s', [FModelPath]);
    if FileExists(Dir + 'tts.json') then
      Log('  tts.json: found')
    else
      Log('  tts.json: MISSING (required!)');
    if FileExists(Dir + 'duration_predictor.onnx') then
      Log('  duration_predictor.onnx: found')
    else
      Log('  duration_predictor.onnx: not found (checking *.onnx pattern)');
    if FileExists(Dir + 'text_encoder.onnx') then
      Log('  text_encoder.onnx: found');
    if FileExists(Dir + 'vector_estimator.onnx') then
      Log('  vector_estimator.onnx: found');
    if FileExists(Dir + 'vocoder.onnx') then
      Log('  vocoder.onnx: found');
    if FileExists(Dir + 'unicode_indexer.bin') then
      Log('  unicode_indexer.bin: found');
    if FileExists(Dir + 'voice.bin') then
      Log('  voice.bin: found');
    if not FBrV2.Available then
      Log('  NOTE: the v2 bridge is not loaded - speaking will fail until ' +
        'sherpa_v2\sherpa_tts_bridge_v2.dll (with its v2.0.3 runtime DLLs) is installed.');
    UpdateStatus;
    Exit;
  end;

  // ---- Kokoro / Kitten: tokens.txt required, no espeak-ng-data ----
  if FSelectedKind = vkKokoro then
  begin
    Dir := IncludeTrailingPathDelimiter(ExtractFileDir(FModelPath));
    if FileExists(Dir + 'tokens.txt') then
      FTokensPath := Dir + 'tokens.txt';
    LogFmt('Kokoro/Kitten model: %s', [FModelPath]);
    if FTokensPath <> '' then
      Log('  tokens.txt: found')
    else
      Log('  tokens.txt: MISSING (required!)');
    if FileExists(Dir + 'voices.bin') then
      Log('  voices.bin: found (handed to the bridge automatically)')
    else
      Log('  voices.bin: not found (the bridge needs it next to the model)');
    if not FBrV2.Available then
      Log('  NOTE: the v2 bridge is not loaded - speaking will fail until ' +
        'sherpa_v2\sherpa_tts_bridge_v2.dll (with its v2.0.3 runtime DLLs) is installed.');
    UpdateStatus;
    Exit;
  end;

  // ---- Piper (v1) / Matcha (v2): full companion resolution ----
  Dir := IncludeTrailingPathDelimiter(ExtractFileDir(FModelPath));
  if FileExists(Dir + 'tokens.txt') then
    FTokensPath := Dir + 'tokens.txt';
  if DirectoryExists(Dir + 'espeak-ng-data') then
    FEspeakDataDir := Dir + 'espeak-ng-data';
  if FileExists(Dir + 'lexicon.txt') then
    FLexiconPath := Dir + 'lexicon.txt';
  if DirectoryExists(Dir + 'dict') then
    FDictDir := Dir + 'dict';

  if FSelectedKind = vkMatcha then
    LogFmt('Matcha model: %s', [FModelPath])
  else
    LogFmt('Piper model: %s', [FModelPath]);
  if FTokensPath <> '' then
    Log('  tokens.txt: found')
  else
    Log('  tokens.txt: MISSING (required!)');
  if FEspeakDataDir <> '' then
    Log('  espeak-ng-data: found')
  else if FLexiconPath = '' then
    Log('  espeak-ng-data: MISSING (needed unless a lexicon is present)');
  if FLexiconPath <> '' then
    Log('  lexicon.txt: found');
  if FDictDir <> '' then
    Log('  dict: found');
  if (FSelectedKind = vkMatcha) and (not FBrV2.Available) then
    Log('  NOTE: the v2 bridge is not loaded - Matcha needs sherpa_v2\sherpa_tts_bridge_v2.dll.');
  UpdateStatus;
end;

{##############################################################################}
{# Generation, WAV rendering, playback                                        #}
{##############################################################################}

{ Core action shared by "Speak" and "Save WAV...": runs TTS for the memo text
  with the current speed / speaker settings and renders the returned float32
  samples into FWaveStream as a 16-bit PCM mono WAV. }

{ Returns the Generate entry point of the ACTIVE bridge (the one that
  holds the loaded voice). Called only when FVoiceReady = True. }

function TMainForm.ActiveBridgeGenerate: TSherpaBridgeGenerateProc;
begin
  if FActiveGen = bgV2 then
    Result := FBrV2.Generate
  else
    Result := FBrV1.Generate;
end;

{ Returns the FreeSamples entry point of the ACTIVE bridge. }

function TMainForm.ActiveBridgeFreeSamples: TSherpaBridgeFreeSamplesProc;
begin
  if FActiveGen = bgV2 then
    Result := FBrV2.FreeSamples
  else
    Result := FBrV1.FreeSamples;
end;


function TMainForm.GenerateAudio: Boolean;
var
  Utf8: UTF8String;
  Samples: PSingle;
  NumSamples, OutRate, GenResult: Integer;
  Sw: TStopwatch;
begin
  Result := False;

  if Trim(memText.Text) = '' then
  begin
    Log('Nothing to speak - the text box is empty.');
    Exit;
  end;

  if FGenerating then
    Exit; // reentrancy guard (ProcessMessages below re-pumps the queue)

  FGenerating := True;
  btnSpeak.Enabled := False;
  btnSaveWav.Enabled := False;
  Screen.Cursor := crHourGlass;
  try
    if not EnsureVoiceReady then
      Exit;

    Log('Generating audio (the UI pauses while the model runs)...');
    Application.ProcessMessages;

    Utf8 := UTF8String(NormalizeText(Trim(memText.Text)));
    Samples := nil;
    NumSamples := 0;
    OutRate := 0;

    Sw := TStopwatch.StartNew;
    try
      { Bridge call via the ACTIVE generation's resolved pointer:
        returns 1 on success and hands out DLL-owned float32 samples
        which MUST be released with ActiveBridgeFreeSamples below. }
      GenResult := ActiveBridgeGenerate()(PAnsiChar(Utf8), speSpeaker.Value,
        trkSpeed.Position / 10, Samples, NumSamples, OutRate);
    except
      on E: Exception do
      begin
        LogFmt('SherpaBridge_Generate raised: %s', [E.Message]);
        Exit;
      end;
    end;
    FLastGenMs := Sw.ElapsedMilliseconds;

    if (GenResult <= 0) or (Samples = nil) or (NumSamples <= 0) then
    begin
      LogFmt('SherpaBridge_Generate failed (result %d, %d samples, %d Hz).',
        [GenResult, NumSamples, OutRate]);
      Exit;
    end;

    try
      if OutRate <= 0 then
        OutRate := FSampleRate; // defensive: bridge always reports a rate
      BuildWav(Samples, NumSamples, OutRate);
    finally
      // ALWAYS release the DLL-owned sample buffer, success or failure
      try
        ActiveBridgeFreeSamples()(Samples);
      except
        // bridge DLL vanished - nothing we can free then
      end;
    end;

    LogFmt('Generated %d samples (%.1f s) at %d Hz in %d ms.',
      [NumSamples, NumSamples / OutRate, OutRate, FLastGenMs]);
    Result := True;
  finally
    FGenerating := False;
    Screen.Cursor := crDefault;
    btnSpeak.Enabled := True;
    btnSaveWav.Enabled := True;
    UpdateStatus;
  end;
end;

{ Renders the bridge's float32 mono buffer (-1.0..+1.0) into a clean
  16-bit PCM WAV file image inside FWaveStream. }

procedure TMainForm.BuildWav(const ASamples: PSingle; ANumSamples, ASampleRate: Integer);
type
  TWavHeader = packed record
    Riff: array [0..3] of AnsiChar;
    RiffSize: Cardinal;
    Wave: array [0..3] of AnsiChar;
    Fmt: array [0..3] of AnsiChar;
    FmtSize: Cardinal;
    FormatTag: Word;
    Channels: Word;
    SampleRate: Cardinal;
    BytesPerSec: Cardinal;
    BlockAlign: Word;
    BitsPerSample: Word;
    Data: array [0..3] of AnsiChar;
    DataSize: Cardinal;
  end;
var
  H: TWavHeader;
  Buf: TBytes;
  I: Integer;
  V: Single;
  Src: PSingle;
begin
  if (ASamples = nil) or (ANumSamples <= 0) or (ASampleRate <= 0) then
    Exit;

  // float32 -> int16 with hard clipping at -1.0 / +1.0
  SetLength(Buf, ANumSamples * SizeOf(SmallInt));
  Src := ASamples;
  for I := 0 to ANumSamples - 1 do
  begin
    V := Src^;
    Inc(Src);
    if V > 1.0 then
      V := 1.0
    else if V < -1.0 then
      V := -1.0;
    PSmallInt(@Buf[I * SizeOf(SmallInt)])^ := SmallInt(Round(V * 32767));
  end;

  FillChar(H, SizeOf(H), 0);
  H.Riff := 'RIFF';
  H.RiffSize := 36 + Cardinal(ANumSamples) * SizeOf(SmallInt);
  H.Wave := 'WAVE';
  H.Fmt := 'fmt ';
  H.FmtSize := 16;                 // PCM fmt chunk
  H.FormatTag := 1;                // WAVE_FORMAT_PCM
  H.Channels := 1;                 // mono
  H.SampleRate := Cardinal(ASampleRate);
  H.BytesPerSec := Cardinal(ASampleRate) * 2;
  H.BlockAlign := 2;
  H.BitsPerSample := 16;
  H.Data := 'data';
  H.DataSize := Cardinal(ANumSamples) * SizeOf(SmallInt);

  FWaveStream.Clear;
  FWaveStream.WriteBuffer(H, SizeOf(H));
  if Length(Buf) > 0 then
    FWaveStream.WriteBuffer(Buf[0], Length(Buf));
  FWaveStream.Position := 0;
end;

procedure TMainForm.PlayWave;
begin
  if (FWaveStream = nil) or (FWaveStream.Size = 0) then
    Exit;
  { sndPlaySound with SND_MEMORY plays the WAV file image directly from RAM.
    The stream must stay alive for the whole (async) playback, so FWaveStream
    is a form field and is only refilled on the next generation. }
  sndPlaySound(PChar(FWaveStream.Memory), SND_MEMORY or SND_ASYNC);
end;

{##############################################################################}
{# UI events                                                                  #}
{##############################################################################}

procedure TMainForm.btnSpeakClick(Sender: TObject);
begin
  if GenerateAudio then
    PlayWave;
end;

procedure TMainForm.btnSaveWavClick(Sender: TObject);
begin
  if not GenerateAudio then
    Exit;

  if FModelPath <> '' then
    dlgSaveWav.FileName := ChangeFileExt(ExtractFileName(FModelPath), '.wav')
  else
    dlgSaveWav.FileName := 'output.wav';

  if not dlgSaveWav.Execute then
    Exit;
  try
    FWaveStream.SaveToFile(dlgSaveWav.FileName);
    LogFmt('WAV saved: %s (%d bytes).', [dlgSaveWav.FileName, FWaveStream.Size]);
  except
    on E: Exception do
      LogFmt('Saving failed: %s', [E.Message]);
  end;
end;

{ Short lowercase name of a voice kind, for log lines. }

function KindText(AKind: TVoiceKind): string;
begin
  case AKind of
    vkSupertonic: Result := 'Supertonic';
    vkKokoro:     Result := 'Kokoro/Kitten';
    vkMatcha:     Result := 'Matcha';
  else
    Result := 'Piper';
  end;
end;

procedure TMainForm.btnBrowseClick(Sender: TObject);
var
  Kind: TVoiceKind;
  Gen: TBridgeGen;
  EntryPath, Display: string;
  Dir: string;
  SRIdx: Integer;
begin
  if DirectoryExists(GetSherpaV2Dir) then
    dlgOpenModel.InitialDir := GetSherpaV2Dir
  else if DirectoryExists(GetSherpaDir) then
    dlgOpenModel.InitialDir := GetSherpaDir
  else
    dlgOpenModel.InitialDir := GetExeDir;
  if not dlgOpenModel.Execute then
    Exit;

  // classify the browsed file (see AddV2VoicesFromDir for the rules)
  Dir := IncludeTrailingPathDelimiter(ExtractFileDir(dlgOpenModel.FileName));
  Kind := vkPiper;
  Gen := bgV1;
  if SameText(ExtractFileName(dlgOpenModel.FileName), 'tts.json') or
     (Pos('duration_predictor', LowerCase(ExtractFileName(dlgOpenModel.FileName))) = 1) then
  begin
    // a Supertonic bundle file -> one entry for the whole FOLDER
    Kind := vkSupertonic;
    Gen := bgV2;
    EntryPath := ExcludeTrailingPathDelimiter(Dir);
    Display := ExtractFileName(Dir) + ' [Supertonic]';
  end
  else
  begin
    EntryPath := dlgOpenModel.FileName;
    Display := ExtractFileName(dlgOpenModel.FileName);
    if FileExists(Dir + 'voices.bin') or
       (Pos('kokoro', LowerCase(dlgOpenModel.FileName)) > 0) or
       (Pos('kitten', LowerCase(dlgOpenModel.FileName)) > 0) then
    begin
      Kind := vkKokoro;
      Gen := bgV2;
    end
    else if (Pos('matcha', LowerCase(dlgOpenModel.FileName)) > 0) then
    begin
      Kind := vkMatcha;
      Gen := bgV2;
    end
    else if (Pos('vocos', LowerCase(ExtractFileName(dlgOpenModel.FileName))) = 1) then
    begin
      Log('vocos*.onnx is a Matcha vocoder companion file - select the main model .onnx instead.');
      Exit;
    end
    else
    begin
      // v2 markers in the folder? -> v2 model
      if FileExists(Dir + 'tts.json') or FileExists(Dir + 'voices.bin') or
         (Pos('\sherpa_v2\', LowerCase(dlgOpenModel.FileName)) > 0) then
        Gen := bgV2;
    end;
  end;

  // prepend to the single record array + dropdown (index 0)
  SetLength(FVoices, Length(FVoices) + 1);
  for SRIdx := High(FVoices) downto 1 do
    FVoices[SRIdx] := FVoices[SRIdx - 1];
  FVoices[0].Kind := Kind;
  FVoices[0].Bridge := Gen;
  FVoices[0].Path := EntryPath;
  FVoices[0].Display := Display;
  cboModel.Items.Insert(0, Display);
  cboModel.ItemIndex := 0;
  LogFmt('Browsed voice added (%s): %s', [KindText(Kind), EntryPath]);
  ResolveSelectedModel;
end;


procedure TMainForm.btnRescanClick(Sender: TObject);
begin
  ScanModels;
end;

procedure TMainForm.cboModelChange(Sender: TObject);
begin
  ResolveSelectedModel;
end;

procedure TMainForm.trkSpeedChange(Sender: TObject);
begin
  lblSpeedValue.Caption := Format('%.1f x', [trkSpeed.Position / 10]);
end;

procedure TMainForm.btnVoicesClick(Sender: TObject);
var
  H: HINST;
begin
  H := ShellExecute(Handle, 'open', PChar(PIPER_VOICES_URL), nil, nil, SW_SHOWNORMAL);
  if H <= 32 then
    LogFmt('Could not open the downloads page (ShellExecute error %d) - URL: %s',
      [Integer(H), PIPER_VOICES_URL]);
end;

end.
