unit uMain;

{==============================================================================*
 *  uMain - VCL demo form for 'sherpa_tts_bridge.dll' (sherpa-onnx / Piper TTS)
 *------------------------------------------------------------------------------
 *  Part of the Delphi-SherpaONNX-Piper-TTS sample repository.
 *
 *  Author : Lara Miriam Tamy Reschke / LamitaOne
 *
 *  This demo talks to the ultralight FreePascal bridge DLL through five flat
 *  C functions - no sherpa_onnx.pas, no audio engine, no third-party units
 *  needed on the Delphi side. All bridge imports are declared 'delayed', so
 *  the EXE compiles and starts even when the DLL is missing; EnsureBridgeReady
 *  registers the 'sherpa\' subfolder (SetDllDirectoryW) and probes the bridge
 *  BEFORE the first call. Playback goes through Winapi.MMSystem / sndPlaySound
 *  with a 16-bit PCM WAV built in a TMemoryStream - zero audio engine
 *  dependencies, compiles out of the box.
 *
 *  Expected layout on disk (next to the EXE):
 *
 *    SherpaPiperTtsDemo.exe
 *    sherpa\
 *      sherpa_tts_bridge.dll      (the FPC bridge, see bridge\ in this repo)
 *      sherpa-onnx-c-api.dll      (from the sherpa-onnx releases)
 *      onnxruntime.dll            (from the sherpa-onnx releases)
 *      vits-piper-en_US-amy-low\  (one folder per downloaded voice)
 *        en_US-amy-low.onnx
 *        tokens.txt
 *        espeak-ng-data\...
 *
 *  Contract of the bridge (see bridge\sherpa_tts_bridge.lpr):
 *    SherpaBridge_Init     returns the model sample rate (> 0) on success
 *    SherpaBridge_Generate returns 1 on success and hands out DLL-owned
 *                          float32 samples (-1.0..+1.0) which the caller MUST
 *                          release with SherpaBridge_FreeSamples
 *
 *  Target: Delphi XE2+ out of the box (delayed imports need 2010+), Win32
 *  and Win64. Generation runs on the UI thread on purpose - keep it simple.
 *==============================================================================}

interface

uses
  System.SysUtils, System.Classes, System.Diagnostics,
  Winapi.Windows, Winapi.Messages, Winapi.MMSystem, Winapi.ShellAPI,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls,
  Vcl.ExtCtrls, Vcl.ComCtrls, Vcl.Samples.Spin;

const
  { Ultralight FreePascal bridge DLL; lives in the 'sherpa\' subfolder next to
    the EXE, together with sherpa-onnx-c-api.dll and onnxruntime.dll. }
  SHERPA_BRIDGE_DLL = 'sherpa_tts_bridge.dll';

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
{# FPC bridge DLL imports (flat C API, cdecl, delayed)                        #}
{#                                                                            #}
{# All imports are 'delayed': the EXE starts even when the bridge is not      #}
{# installed; the error surfaces at the first call and is caught there.       #}
{##############################################################################}

function SherpaBridge_Version: PAnsiChar; cdecl; external SHERPA_BRIDGE_DLL delayed;
function SherpaBridge_Init(ModelPath, TokensPath, DataDir, LexiconPath, DictDir: PAnsiChar;
  NoiseScale, NoiseScaleW, LengthScale, SilenceScale: Single;
  NumThreads, MaxNumSentences, Debug: Integer): Integer; cdecl; external SHERPA_BRIDGE_DLL delayed;
function SherpaBridge_Generate(Text: PAnsiChar; SpeakerId: Integer; Speed: Single;
  out OutSamples: PSingle; out NumSamples: Integer; out SampleRate: Integer): Integer; cdecl; external SHERPA_BRIDGE_DLL delayed;
procedure SherpaBridge_FreeSamples(Samples: PSingle); cdecl; external SHERPA_BRIDGE_DLL delayed;
procedure SherpaBridge_Shutdown; cdecl; external SHERPA_BRIDGE_DLL delayed;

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
    FBridgeChecked: Boolean;    // EnsureBridgeReady has run
    FBridgeAvailable: Boolean;  // bridge DLL (+ runtime chain) is loadable
    FBridgeVersion: string;     // version reported by SherpaBridge_Version
    FVoiceReady: Boolean;       // a model is initialized inside the bridge
    FLoadedModelPath: string;   // .onnx currently loaded in the bridge
    FSampleRate: Integer;       // sample rate of the loaded voice
    FModelPath: string;         // selected .onnx file
    FTokensPath: string;        // tokens.txt next to the model ('' = missing)
    FEspeakDataDir: string;     // espeak-ng-data\ next to the model
    FLexiconPath: string;       // lexicon.txt next to the model (optional)
    FDictDir: string;           // dict\ next to the model (optional)
    FModelFiles: TStringList;   // full .onnx paths, parallel to cboModel.Items
    FWaveStream: TMemoryStream; // last rendered WAV; must stay alive for playback
    FLastGenMs: Int64;          // duration of the last SherpaBridge_Generate
    FGenerating: Boolean;       // reentrancy guard (ProcessMessages below re-pumps the queue)
    function GetExeDir: string;
    function GetSherpaDir: string;
    procedure Log(const AMsg: string);
    procedure LogFmt(const AMsg: string; const AArgs: array of const);
    function EnsureBridgeReady: Boolean;
    function EnsureVoiceReady: Boolean;
    procedure ScanModels;
    procedure AddModelsFromDir(const ADir: string);
    procedure ResolveSelectedModel;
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
  FModelFiles := TStringList.Create;
  FWaveStream := TMemoryStream.Create;
  FLastGenMs := 0;
  FGenerating := False;
  FBridgeChecked := False;
  FBridgeAvailable := False;
  FVoiceReady := False;
  FLoadedModelPath := '';
  FSampleRate := 0;

  Log('Delphi-SherpaONNX-Piper-TTS demo starting.');
  LogFmt('EXE folder: %s', [GetExeDir]);

  EnsureBridgeReady; // registers sherpa\ in the DLL search path + probes the DLL
  ScanModels;        // fills the model dropdown from sherpa\<voice>\*.onnx
  UpdateStatus;
end;

procedure TMainForm.FormDestroy(Sender: TObject);
begin
  // stop async playback BEFORE the WAV stream goes away
  sndPlaySound(nil, 0);

  { Release the model inside the bridge. try..except: with 'delayed' imports
    the call raises when the bridge DLL was never loaded - then there is
    simply nothing to shut down. }
  if FVoiceReady then
  begin
    try
      SherpaBridge_Shutdown;
    except
      // bridge DLL never loaded (delayed import) - nothing to shut down
    end;
  end;

  FreeAndNil(FWaveStream);
  FreeAndNil(FModelFiles);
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

procedure TMainForm.UpdateStatus;
begin
  // panel 0: bridge / sherpa-onnx version
  if FBridgeAvailable then
  begin
    if FBridgeVersion <> '' then
      sbMain.Panels[0].Text := 'sherpa-onnx ' + FBridgeVersion
    else
      sbMain.Panels[0].Text := 'sherpa_tts_bridge.dll loaded';
  end
  else
    sbMain.Panels[0].Text := 'bridge DLL not found';

  // panel 1: voice state / sample rate
  if FVoiceReady then
    sbMain.Panels[1].Text := Format('%d Hz', [FSampleRate])
  else if FModelPath <> '' then
    sbMain.Panels[1].Text := 'model selected'
  else
    sbMain.Panels[1].Text := 'no model';

  // panel 2: duration of the last generation
  if FLastGenMs > 0 then
    sbMain.Panels[2].Text := Format('last: %d ms', [FLastGenMs])
  else
    sbMain.Panels[2].Text := 'ready';
end;

{##############################################################################}
{# Bridge / model handling                                                    #}
{##############################################################################}

function TMainForm.EnsureBridgeReady: Boolean;
var
  OldMode: Cardinal;
  Module: THandle;
  Err: Cardinal;
begin
  if FBridgeChecked then
    Exit(FBridgeAvailable);

  FBridgeChecked := True;
  FBridgeAvailable := False;
  FBridgeVersion := '';

  if not DirectoryExists(GetSherpaDir) then
  begin
    LogFmt('Folder "%s" not found - create it and place sherpa_tts_bridge.dll, ' +
      'sherpa-onnx-c-api.dll, onnxruntime.dll and your voice folders there.',
      [GetSherpaDir]);
    Exit(False);
  end;

  { Register 'sherpa\' in the DLL search path BEFORE the first bridge call.
    All bridge imports are 'delayed', so the OS loader resolves
    sherpa_tts_bridge.dll on the first call - with the folder registered, the
    bridge AND its dependencies (sherpa-onnx-c-api.dll and onnxruntime.dll,
    which sit next to it in sherpa\) resolve. SetDllDirectoryW replaces the
    previous entry, so the folder stays registered for the process lifetime
    and is NEVER reset to nil afterwards. }
  if not SetDllDirectoryW(PChar(GetSherpaDir)) then
    LogFmt('SetDllDirectoryW("%s") failed.', [GetSherpaDir]);

  { Availability probe: a plain LoadLibrary of the BRIDGE. Loading it also
    pulls in sherpa-onnx-c-api.dll and onnxruntime.dll through its static
    imports, so a successful probe proves the WHOLE chain resolves. The
    handle is intentionally NOT freed - the delayed imports resolve against
    this very module. }
  OldMode := SetErrorMode(SEM_FAILCRITICALERRORS);
  try
    Module := LoadLibrary(SHERPA_BRIDGE_DLL);
    Err := GetLastError;
  finally
    SetErrorMode(OldMode);
  end;

  if Module = 0 then
  begin
    LogFmt('"%s" not found or not loadable (Win32 error %d). Place the bridge ' +
      'and its runtime DLLs in the sherpa\ subfolder.', [SHERPA_BRIDGE_DLL, Integer(Err)]);
    Exit(False);
  end;

  FBridgeAvailable := True;

  { Version through our own delayed import - the module is loaded now, so
    SherpaBridge_Version resolves fine. The returned string stays DLL-owned;
    copy it to a Delphi string immediately. }
  try
    FBridgeVersion := string(AnsiString(SherpaBridge_Version));
  except
    FBridgeVersion := 'unknown';
  end;
  LogFmt('sherpa_tts_bridge.dll loaded - sherpa-onnx version: %s', [FBridgeVersion]);
  Result := True;
end;

function TMainForm.EnsureVoiceReady: Boolean;
var
  SampleRate: Integer;
  ModelBuf, TokensBuf, DataBuf, LexBuf, DictBuf: UTF8String;
  OldDir: string;
begin
  Result := False;

  if not EnsureBridgeReady then
    Exit;
  if FModelPath = '' then
  begin
    Log('No model selected - pick one in the dropdown or use Browse...');
    Exit;
  end;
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

  if FVoiceReady and (FLoadedModelPath = FModelPath) then
    Exit(True); // the selected model is already initialized

  if FVoiceReady then
  begin
    try
      SherpaBridge_Shutdown; // release the old model inside the bridge
    except
      // bridge DLL never loaded - nothing to shut down
    end;
    FVoiceReady := False;
    FLoadedModelPath := '';
    FSampleRate := 0;
  end;

  LogFmt('Loading model (can take a few seconds): %s', [FModelPath]);
  Application.ProcessMessages; // let the log paint before the blocking init

  { The bridge does its own file IO relative to the current directory, so we
    switch to the model folder around the call, like the reference unit does. }
  OldDir := GetCurrentDir;
  if DirectoryExists(ExtractFileDir(FModelPath)) then
    SetCurrentDir(ExtractFileDir(FModelPath));
  try
    try
      SampleRate := SherpaBridge_Init(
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
  FLoadedModelPath := FModelPath;
  FSampleRate := SampleRate;
  LogFmt('Voice ready - sample rate: %d Hz', [FSampleRate]);
  Result := True;
end;

{##############################################################################}
{# Model discovery                                                            #}
{##############################################################################}

procedure TMainForm.ScanModels;
var
  Root: string;
  SR: TSearchRec;
  I: Integer;
begin
  Root := GetSherpaDir;

  cboModel.Items.BeginUpdate;
  try
    cboModel.Items.Clear;
    FModelFiles.Clear;

    if DirectoryExists(Root) then
    begin
      AddModelsFromDir(Root); // models directly in sherpa\
      if FindFirst(Root + '*.*', faDirectory, SR) = 0 then
      try
        repeat
          if ((SR.Attr and faDirectory) <> 0) and (SR.Name <> '.') and
            (SR.Name <> '..') then
            AddModelsFromDir(Root + SR.Name + '\');
        until FindNext(SR) <> 0;
      finally
        System.SysUtils.FindClose(SR);
      end;

      FModelFiles.Sort;
      for I := 0 to FModelFiles.Count - 1 do
        cboModel.Items.Add(Copy(FModelFiles[I], Length(Root) + 1, MaxInt));
    end;
  finally
    cboModel.Items.EndUpdate;
  end;

  if cboModel.Items.Count > 0 then
  begin
    cboModel.ItemIndex := 0;
    LogFmt('%d model(s) found in sherpa\.', [cboModel.Items.Count]);
  end
  else
    Log('No .onnx models found in sherpa\ - use "Browse..." or click ' +
      '"Download Piper Voices (GitHub)" to get one.');

  ResolveSelectedModel; // logs the selected model + detected companion files
  UpdateStatus;
end;

procedure TMainForm.AddModelsFromDir(const ADir: string);
var
  SR: TSearchRec;
begin
  if FindFirst(ADir + '*.onnx', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Attr and faDirectory) = 0 then
        FModelFiles.Add(ADir + SR.Name);
    until FindNext(SR) <> 0;
  finally
    System.SysUtils.FindClose(SR);
  end;
end;

{ Takes the selected .onnx and resolves the companion files sherpa-onnx
  expects in the SAME folder: tokens.txt (required), espeak-ng-data\,
  lexicon.txt and dict\ (optional, language dependent). }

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

  Idx := cboModel.ItemIndex;
  if (Idx >= 0) and (Idx < FModelFiles.Count) then
    FModelPath := FModelFiles[Idx]
  else
  begin
    UpdateStatus;
    Exit;
  end;

  { A new model invalidates the engine state in the bridge - it gets
    re-initialized lazily by the next Speak / Save WAV. }
  FVoiceReady := False;
  FLoadedModelPath := '';
  FSampleRate := 0;

  Dir := IncludeTrailingPathDelimiter(ExtractFileDir(FModelPath));
  if FileExists(Dir + 'tokens.txt') then
    FTokensPath := Dir + 'tokens.txt';
  if DirectoryExists(Dir + 'espeak-ng-data') then
    FEspeakDataDir := Dir + 'espeak-ng-data';
  if FileExists(Dir + 'lexicon.txt') then
    FLexiconPath := Dir + 'lexicon.txt';
  if DirectoryExists(Dir + 'dict') then
    FDictDir := Dir + 'dict';

  LogFmt('Model: %s', [FModelPath]);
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
  UpdateStatus;
end;

{##############################################################################}
{# Generation, WAV rendering, playback                                        #}
{##############################################################################}

{ Core action shared by "Speak" and "Save WAV...": runs TTS for the memo text
  with the current speed / speaker settings and renders the returned float32
  samples into FWaveStream as a 16-bit PCM mono WAV. }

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
      { Bridge call: returns 1 on success and hands out DLL-owned float32
        samples which MUST be released with SherpaBridge_FreeSamples below. }
      GenResult := SherpaBridge_Generate(PAnsiChar(Utf8), speSpeaker.Value,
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
        SherpaBridge_FreeSamples(Samples);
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

procedure TMainForm.btnBrowseClick(Sender: TObject);
begin
  if DirectoryExists(GetSherpaDir) then
    dlgOpenModel.InitialDir := GetSherpaDir
  else
    dlgOpenModel.InitialDir := GetExeDir;
  if not dlgOpenModel.Execute then
    Exit;

  // remember + select the browsed model (index 0 in both parallel lists)
  FModelFiles.Insert(0, dlgOpenModel.FileName);
  cboModel.Items.Insert(0, dlgOpenModel.FileName);
  cboModel.ItemIndex := 0;
  LogFmt('Browsed model added: %s', [dlgOpenModel.FileName]);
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
