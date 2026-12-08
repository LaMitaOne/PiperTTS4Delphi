library sherpa_tts_bridge_v2;

{ ============================================================================
  sherpa_tts_bridge_v2 - FreePascal / Lazarus DLL for Win64 (x86_64)

  Complete, self-contained cdecl bridge against the sherpa-onnx v2.x Pascal
  API (sherpa_onnx.pas, linked to sherpa-onnx-c-api-v2.dll). It exposes every
  offline TTS feature of sherpa-onnx v2.x through a stable export table that
  is 100% backwards compatible with the predecessor bridge: the six original
  exports keep their exact names, signatures and result codes; all new
  features are additive. Existing hosts keep working by exchanging the DLL,
  and the DLL never needs to be modified or recompiled again when new model
  archives arrive - all supported model families are auto-detected from the
  ModelPath layout, and every tunable is reachable through a setter.

  Exported ABI (all cdecl):

    --- Core ABI (unchanged, v1 compatible) -------------------------------
    SherpaBridge_Init            - load a model, returns sample rate or 0
    SherpaBridge_Generate        - synthesize text, returns GetMem'd buffer
    SherpaBridge_FreeSamples     - release that buffer (FreeMem)
    SherpaBridge_Shutdown        - unload the current model
    SherpaBridge_GetNumSpeakers  - number of voices of the loaded model
    SherpaBridge_Version         - sherpa-onnx runtime version string

    --- Inspection & diagnostics -------------------------------------------
    SherpaBridge_GetSampleRate   - sample rate of the loaded model (0 = none)
    SherpaBridge_GetDetectedArch - 'supertonic' / 'pocket' / 'zipvoice' /
                                   'kitten' / 'kokoro' / 'matcha' / 'vits' /
                                   'unknown'
    SherpaBridge_GetModelLang    - GTts.GetLang of the loaded model, e.g.
                                   'en-us' ('' if not available)
    SherpaBridge_GetLastError    - last human-readable error message

    --- Language, extra JSON & runtime options (used by Init and Generate) -
    SherpaBridge_SetProvider     - 'cpu' (default), 'cuda', 'directml', ...
    SherpaBridge_SetArchHint     - '' = auto-detect, or one of the arch names
    SherpaBridge_SetRuleFiles    - RuleFsts / RuleFars for Init
    SherpaBridge_SetLang         - default 'en'; Kokoro Model.Kokoro.Lang and
                                   automatic {"lang":"<Lang>"} injection into
                                   GenCfg.Extra for Supertonic
    SherpaBridge_SetExtraJson    - custom JSON for GenerationConfig.Extra,
                                   e.g. '{"lang":"de","num_steps":5}'
    SherpaBridge_SetNumSteps     - default 5, flow models (Supertonic /
                                   ZipVoice / PocketTTS) GenCfg.NumSteps

    --- Zero-shot voice cloning (ZipVoice & PocketTTS) ---------------------
    SherpaBridge_SetReferenceAudio - load a reference wave + transcript via
                                     SherpaOnnxReadWave (nil/empty clears)
    SherpaBridge_SetCloneParams    - override ZipVoice FeatScale / Tshift /
                                     TargetRms / GuidanceScale before Init

    --- All-in-one extended generate ----------------------------------------
    SherpaBridge_GenerateEx      - per-call SilenceScale, NumSteps, Lang and
                                   ExtraJson plus the active reference audio,
                                   same buffer contract as Generate

  Supported model families (auto-detection order, first match wins; an
  explicit SherpaBridge_SetArchHint overrides the detection):

    A) SUPERTONIC - duration_predictor*.onnx AND vector_estimator*.onnx.
       Fills DurationPredictor, TextEncoder, VectorEstimator, Vocoder,
       TtsJson, UnicodeIndexer, VoiceStyle (voice.bin / voice_style.bin,
       never voices.bin).

    B) POCKET (zero-shot voice cloning) - lm_flow*.onnx AND lm_main*.onnx
       (or text_conditioner*.onnx). Fills LmFlow, LmMain, Encoder, Decoder,
       TextConditioner, VocabJson, TokenScoresJson,
       VoiceEmbeddingCacheCapacity (default 50).

    C) ZIPVOICE (zero-shot voice cloning) - encoder*.onnx AND decoder*.onnx
       AND vocoder*.onnx, without lm_flow*.onnx. Fills Tokens, Encoder,
       Decoder, Vocoder, DataDir, Lexicon, FeatScale (0.1), Tshift (0.5),
       TargetRms (0.1), GuidanceScale (1.0).

    D) KITTENTTS - keyword "kitten" (folder or file name) + voices.bin.
       Fills Model, Voices, Tokens, DataDir (if espeak-ng-data exists),
       Lexicon (lexicon.txt / lexicon-en-us.txt / lexicon-us-en.txt inside
       the folder or the parent folder), LengthScale.

    E) KOKORO - voices.bin without the kitten keyword. Fills Model, Voices,
       Tokens, DataDir (if espeak-ng-data exists), DictDir (if dict exists),
       Lexicon (lexicon.txt / lexicon-us-en.txt / lexicon-gb-en.txt /
       lexicon-zh.txt), Lang (from SetLang if set), LengthScale.

    F) MATCHA - model-steps-*.onnx + vocos*.onnx or hifigan*.onnx (in the
       model folder or the parent folder). Fills AcousticModel, Vocoder,
       Tokens, Lexicon, DataDir, DictDir, NoiseScale, LengthScale.

    G) VITS / MMS - fallback for all other .onnx models (vits-*.onnx,
       mms-*.onnx, G_*.onnx, model*.onnx). Fills Model, Tokens, Lexicon,
       DataDir, DictDir, NoiseScale, NoiseScaleW, LengthScale. Behaviour is
       identical to the v1 bridge.

  sherpa-onnx v2.0.x note: v2.0.x removed espeak-ng from the binary. If
  GTts.Create fails, or Generate returns 0 samples, for a model that only
  ships espeak-ng-data and no lexicon.txt, SherpaBridge_GetLastError
  explains that v2.0.x requires lexicon-based models (or sherpa-onnx
  v1.13.8 for espeak-ng based models).

  Inline language override: both Generate and GenerateEx accept an optional
  "[lang=xx] " prefix at the start of Text (e.g. "[lang=de] Guten Tag."),
  which overrides the language for that single call.

  Memory conventions (unchanged from v1):
    - Generate / GenerateEx return a buffer allocated with GetMem.
    - The caller releases it exclusively through SherpaBridge_FreeSamples.
    - The DLL keeps a single engine instance; it is not designed for
      concurrent calls from multiple host threads.

  Build (Lazarus / FPC, native or cross Win64):
    fpc -Twin64 -Px86_64 sherpa_tts_bridge_v2.lpr
  (requires sherpa_onnx.pas at compile time and sherpa-onnx-c-api-v2.dll
   next to the produced DLL at runtime)
  ============================================================================ }

{$mode objfpc}{$H+}

uses
  SysUtils, Classes, Windows, sherpa_onnx;

const
  { Default values used when the caller passes 0 / invalid numeric params.
    They mirror the documented defaults of the sherpa-onnx C API. Typed
    constants are used because plain const single literals are not allowed
    in all FPC versions inside a library header. }
  DEFAULT_NUM_THREADS: Integer       = 1;
  DEFAULT_MAX_NUM_SENTENCES: Integer = 1;
  DEFAULT_SILENCE_SCALE: Single      = 0.2;
  DEFAULT_NOISE_SCALE: Single        = 0.667;  { VITS / Matcha default }
  DEFAULT_NOISE_SCALE_W: Single      = 0.8;    { VITS default }
  DEFAULT_LENGTH_SCALE: Single       = 1.0;    { VITS / Matcha / Kokoro /
                                                 Kitten default }
  DEFAULT_NUM_STEPS: Integer         = 5;      { Supertonic / ZipVoice /
                                                 PocketTTS flow default }
  DEFAULT_POCKET_VOICE_CACHE: Integer = 50;    { PocketTTS default voice
                                                 embedding cache capacity }

  { Message recorded in GLastError when a model that only ships espeak-ng
    data (and no lexicon) fails under the v2.0.x runtime. }
  ESPEAK_V2_NOTE =
    'sherpa-onnx v2.0.x no longer bundles espeak-ng: this model only ' +
    'provides espeak-ng-data and no lexicon.txt, so it cannot be used with ' +
    'the v2.x runtime. Use a lexicon-based model, or the v1.13.8 runtime ' +
    '(and a v1.13.8 based bridge DLL) for espeak-ng based models.';

type
  { Internal enum describing which model family was detected. Kept outside
    the exported functions so the detection logic can be read (and extended)
    independently from the C ABI. GDetectedKind holds the last detection
    result and is useful when inspecting the DLL in a debugger. }
  TModelKind = (
    mkUnknown,     // nothing recognized -> Init fails with 0
    mkSupertonic,  // case A
    mkPocket,      // case B (zero-shot voice cloning)
    mkZipVoice,    // case C (zero-shot voice cloning)
    mkKitten,      // case D
    mkKokoro,      // case E
    mkMatcha,      // case F
    mkVits         // case G (VITS / MMS fallback)
  );

var
  { Global engine state. One model at a time, exactly like the v1 bridge. }
  GTts: TSherpaOnnxOfflineTts = nil;
  GSampleRate: Integer = 0;
  GVersionBuf: AnsiString = '';
  GDetectedKind: TModelKind = mkUnknown;

  { Diagnostics: last error message and the stable return buffers for the
    PAnsiChar getters. The buffers are globals so the returned pointers stay
    valid until the next call to the same getter. }
  GLastError: AnsiString = '';
  GArchBuf: AnsiString = '';
  GLangBuf: AnsiString = '';

  { Runtime options set through the Set* exports. They are read by Init
    (Provider, RuleFsts, RuleFars, ArchHint, Lang, clone params) and by
    Generate / GenerateEx (Lang, ExtraJson, NumSteps, reference audio). }
  GProvider: AnsiString = 'cpu';        // SherpaBridge_SetProvider
  GRuleFsts: AnsiString = '';           // SherpaBridge_SetRuleFiles
  GRuleFars: AnsiString = '';           // SherpaBridge_SetRuleFiles
  GLang: AnsiString = '';               // '' = not set; 'en' is the
                                         // effective default for Supertonic
  GExtraJson: AnsiString = '';          // SherpaBridge_SetExtraJson
  GNumSteps: Integer = 5;               // SherpaBridge_SetNumSteps
  GInitSilenceScale: Single = 0.2;      // SilenceScale given to Init

  { Explicit architecture override ('' = auto-detect). }
  GHasArchHint: Boolean = False;
  GArchHintKind: TModelKind = mkUnknown;

  { Zero-shot voice cloning state (ZipVoice / PocketTTS). GRefSamples is
    empty when no reference audio is active. }
  GRefSamples: TSherpaOnnxSamplesArray = nil;
  GRefSampleRate: Integer = 0;
  GRefText: AnsiString = '';

  { ZipVoice tuning parameters; initialized with the documented defaults
    and overridable through SherpaBridge_SetCloneParams before Init. }
  GCloneFeatScale: Single = 0.1;
  GCloneTShift: Single = 0.5;
  GCloneTargetRms: Single = 0.1;
  GCloneGuidanceScale: Single = 1.0;

  { True after Init when the loaded model relies on espeak-ng-data and no
    lexicon was found - the combination that cannot work on v2.0.x. }
  GEspeakOnlyNoLexicon: Boolean = False;

{ ---------------------------------------------------------------------------
  File-system helper functions
  --------------------------------------------------------------------------- }

{ True if the given file exists. Empty paths are rejected. }
function IsFile(const Path: AnsiString): Boolean;
begin
  Result := (Path <> '') and FileExists(Path);
end;

{ Appends a trailing path delimiter only when not already present, so
  AddSlash(Dir) + 'name' always yields a well-formed path. Accepts both
  '\' and '/' as existing delimiters and appends the platform separator
  ('\' on Win64), which keeps the paths valid if the DLL is ever built
  for another target unchanged. }
function AddSlash(const Path: AnsiString): AnsiString;
begin
  Result := Path;
  if (Result <> '') and (Result[Length(Result)] <> '\') and
     (Result[Length(Result)] <> '/') then
    Result := Result + DirectorySeparator;
end;

{ Case-insensitive substring test. Pos() in FPC is case sensitive, so both
  sides are lower-cased before comparing. An empty needle never matches. }
function ContainsText(const Haystack, Needle: AnsiString): Boolean;
begin
  Result := (Needle <> '') and
    (Pos(LowerCase(Needle), LowerCase(Haystack)) > 0);
end;

{ Finds the first regular file inside Dir whose name starts with Prefix and
  ends with Suffix (both case-insensitive). Returns the FULL path or ''.
  This is what makes the bridge independent of the quantization suffix:
  "duration_predictor" + ".onnx" matches duration_predictor.onnx,
  duration_predictor.int8.onnx and duration_predictor.fp16.onnx alike. }
function FindFileByPattern(const Dir, Prefix, Suffix: AnsiString): AnsiString;
var
  SR: TSearchRec;
  NameLower: AnsiString;
begin
  Result := '';
  if Dir = '' then Exit;
  if FindFirst(AddSlash(Dir) + '*', faAnyFile, SR) = 0 then
  try
    repeat
      // Skip the "." and ".." pseudo entries.
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      // Only regular files are candidates, not sub-directories.
      if (SR.Attr and faDirectory) <> 0 then Continue;
      NameLower := LowerCase(SR.Name);
      if ((Prefix = '') or (Pos(LowerCase(Prefix), NameLower) = 1)) and
         ((Suffix = '') or
          (Copy(NameLower, Length(NameLower) - Length(Suffix) + 1,
                Length(Suffix)) = LowerCase(Suffix))) then
      begin
        Result := AddSlash(Dir) + SR.Name;
        Break;
      end;
    until FindNext(SR) <> 0;
  finally
    // Always fully qualified: the Windows unit also exports FindClose, so
    // an unqualified call would be ambiguous in FPC.
    SysUtils.FindClose(SR);
  end;
end;

{ Cheap existence wrapper around FindFileByPattern for pure tests. }
function HasFileWith(const Dir, Prefix, Suffix: AnsiString): Boolean;
begin
  Result := FindFileByPattern(Dir, Prefix, Suffix) <> '';
end;

{ Searches Dir (non-recursive) for the first regular file whose name
  contains Infix anywhere and ends with Suffix. Returns full path or ''. }
function FindFileContaining(const Dir, Infix, Suffix: AnsiString): AnsiString;
var
  SR: TSearchRec;
  NameLower: AnsiString;
begin
  Result := '';
  if Dir = '' then Exit;
  if FindFirst(AddSlash(Dir) + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then Continue;
      NameLower := LowerCase(SR.Name);
      if ((Infix = '') or ContainsText(NameLower, Infix)) and
         ((Suffix = '') or
          (Copy(NameLower, Length(NameLower) - Length(Suffix) + 1,
                Length(Suffix)) = LowerCase(Suffix))) then
      begin
        Result := AddSlash(Dir) + SR.Name;
        Break;
      end;
    until FindNext(SR) <> 0;
  finally
    SysUtils.FindClose(SR);
  end;
end;

{ Returns the first existing path among the candidates; '' if none exists.
  Used for optional files (lexicon, voice style, ...) where several names
  are common in the wild. }
function FirstExisting(const Candidates: array of AnsiString): AnsiString;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Candidates) do
    if (Candidates[I] <> '') and FileExists(Candidates[I]) then
      Exit(Candidates[I]);
end;

{ ---------------------------------------------------------------------------
  Model path resolution and type detection
  --------------------------------------------------------------------------- }

{ Resolves the directory that contains the model, whatever the caller
  passed:
    "C:\models\vits-melo-tts-zh_en"      -> that folder
    "C:\models\vits-melo-tts-zh_en\"     -> that folder (trailing slash ok)
    "C:\models\vits\model.onnx"          -> "C:\models\vits"
    "model.onnx" (relative, in CWD)      -> "" (= current directory)
  If the path does not exist at all, a file-like path (with extension)
  yields its directory and everything else is treated as a directory name.
  DetectModelKind additionally inspects the raw string, so a non-existing
  path still leads to a sane classification. }
function ResolveModelDir(const ModelPath: AnsiString): AnsiString;
begin
  Result := '';
  if ModelPath = '' then Exit;

  if DirectoryExists(ModelPath) then
    Exit(ExcludeTrailingPathDelimiter(ModelPath));

  if FileExists(ModelPath) then
    Exit(ExtractFileDir(ModelPath));

  if ExtractFileExt(ModelPath) <> '' then
    Result := ExtractFileDir(ModelPath)
  else
    Result := ExcludeTrailingPathDelimiter(ModelPath);
end;

{ Maps a TModelKind to the external architecture name returned by
  SherpaBridge_GetDetectedArch and accepted by SherpaBridge_SetArchHint. }
function KindToArchName(Kind: TModelKind): AnsiString;
begin
  case Kind of
    mkSupertonic: Result := 'supertonic';
    mkPocket:     Result := 'pocket';
    mkZipVoice:   Result := 'zipvoice';
    mkKitten:     Result := 'kitten';
    mkKokoro:     Result := 'kokoro';
    mkMatcha:     Result := 'matcha';
    mkVits:       Result := 'vits';
  else
    Result := 'unknown';
  end;
end;

{ Maps an external architecture name (case-insensitive) to a TModelKind.
  Returns mkUnknown for '' and for unrecognized names; '' therefore simply
  means "auto-detect" for SherpaBridge_SetArchHint. }
function ArchNameToKind(const Name: AnsiString): TModelKind;
var
  Lower: AnsiString;
begin
  Lower := LowerCase(Trim(Name));
  if Lower = 'supertonic' then Exit(mkSupertonic);
  if Lower = 'pocket' then Exit(mkPocket);
  if Lower = 'zipvoice' then Exit(mkZipVoice);
  if Lower = 'kitten' then Exit(mkKitten);
  if Lower = 'kokoro' then Exit(mkKokoro);
  if Lower = 'matcha' then Exit(mkMatcha);
  if Lower = 'vits' then Exit(mkVits);
  Result := mkUnknown;
end;

{ Searches Dir and, when nothing is found there, every immediate
  sub-directory of Dir for the first regular file whose name starts with
  Prefix and ends with Suffix. Returns the FULL path or ''. This covers
  release layouts that ship the vocoder as a SIBLING folder next to the
  model folder (e.g. hifigan_vocoder/hifigan_vocoder.onnx next to
  matcha-icefall-zh-baker/): ExtractFileDir(ModelDir) is passed as Dir,
  so the vocoder is found inside any folder next to the model. }
function FindVocoderNear(const Dir, Prefix, Suffix: AnsiString): AnsiString;
var
  SR: TSearchRec;
begin
  Result := '';
  if Dir = '' then Exit;

  // 1. Directly inside Dir.
  Result := FindFileByPattern(Dir, Prefix, Suffix);
  if Result <> '' then Exit;

  // 2. Inside any immediate sub-directory of Dir.
  if FindFirst(AddSlash(Dir) + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) = 0 then Continue;
      Result := FindFileByPattern(AddSlash(Dir) + SR.Name, Prefix, Suffix);
      if Result <> '' then Break;
    until FindNext(SR) <> 0;
  finally
    SysUtils.FindClose(SR);
  end;
end;

{ Classifies the model folder into one of the families A-G. See the header
  comment of the file for the exact signatures. Priority order:
    1. Supertonic : duration_predictor*.onnx + vector_estimator*.onnx
    2. PocketTTS  : lm_flow*.onnx + (lm_main*.onnx or
                    text_conditioner*.onnx) - zero-shot voice cloning
    3. ZipVoice   : encoder*.onnx + decoder*.onnx + vocoder*.onnx,
                    without lm_flow*.onnx - zero-shot voice cloning
    4. KittenTTS  : keyword "kitten" + voices.bin
    5. Kokoro     : voices.bin without the kitten keyword
    6. Matcha     : model-steps-*.onnx + vocos*.onnx / hifigan*.onnx
                    (the vocoder may sit in the model folder itself or in
                    a sibling folder next to it)
    7. VITS / MMS : any other *.onnx (fallback) }
function DetectModelKind(const ModelDir, RawModelPath: AnsiString): TModelKind;
var
  PathLower: AnsiString;
  HasVoicesBin: Boolean;
  HasKittenKeyword: Boolean;
begin
  Result := mkUnknown;
  PathLower := LowerCase(RawModelPath);
  HasVoicesBin := IsFile(AddSlash(ModelDir) + 'voices.bin');

  // The "kitten" keyword may appear in the folder name (e.g.
  // "kitten-nano-en-v0_1-fp16") or in any file name of the folder.
  HasKittenKeyword := ContainsText(PathLower, 'kitten') or
    (FindFileContaining(ModelDir, 'kitten', '') <> '');

  // --- Case A: Supertonic ------------------------------------------------
  // Unique signature: duration_predictor*.onnx AND vector_estimator*.onnx.
  // No other sherpa-onnx TTS family ships a duration_predictor onnx file,
  // so this test alone is unambiguous.
  if HasFileWith(ModelDir, 'duration_predictor', '.onnx') and
     HasFileWith(ModelDir, 'vector_estimator', '.onnx') then
    Exit(mkSupertonic);

  // --- Case B: PocketTTS (zero-shot voice cloning) ------------------------
  // Unique signature: an lm_flow*.onnx language model. Published archives
  // also ship lm_main*.onnx and/or text_conditioner*.onnx.
  if HasFileWith(ModelDir, 'lm_flow', '.onnx') then
  begin
    if HasFileWith(ModelDir, 'lm_main', '.onnx') or
       HasFileWith(ModelDir, 'text_conditioner', '.onnx') then
      Exit(mkPocket);
  end;

  // --- Case C: ZipVoice (zero-shot voice cloning) -------------------------
  // encoder*.onnx + decoder*.onnx + vocoder*.onnx, without lm_flow (which
  // would make it PocketTTS above).
  if HasFileWith(ModelDir, 'encoder', '.onnx') and
     HasFileWith(ModelDir, 'decoder', '.onnx') and
     HasFileWith(ModelDir, 'vocoder', '.onnx') then
    Exit(mkZipVoice);

  // --- Case D: KittenTTS --------------------------------------------------
  if HasKittenKeyword and HasVoicesBin then
    Exit(mkKitten);

  // --- Case E: Kokoro -----------------------------------------------------
  // voices.bin but no kitten keyword (supertonic was already handled above
  // and never ships voices.bin).
  if HasVoicesBin then
    Exit(mkKokoro);

  // --- Case F: Matcha -----------------------------------------------------
  // Acoustic model "model-steps-*.onnx" in the folder plus a vocos or
  // hifigan vocoder - either in the same folder or in a sibling folder
  // (the matcha release tarballs ship e.g. matcha-icefall-zh-baker and
  // hifigan_vocoder as separate directories side by side).
  if HasFileWith(ModelDir, 'model-steps-', '.onnx') then
  begin
    if HasFileWith(ModelDir, 'vocos', '.onnx') or
       HasFileWith(ModelDir, 'hifigan', '.onnx') or
       (FindVocoderNear(ExtractFileDir(ModelDir), 'vocos', '.onnx') <> '') or
       (FindVocoderNear(ExtractFileDir(ModelDir), 'hifigan', '.onnx') <> '') then
      Exit(mkMatcha);
  end;

  // --- Case G: VITS / MMS fallback ---------------------------------------
  // Any other .onnx file in the folder, or an .onnx file passed directly.
  if HasFileWith(ModelDir, '', '.onnx') or (Pos('.onnx', PathLower) > 0) then
    Exit(mkVits);

  Result := mkUnknown;
end;

{ ---------------------------------------------------------------------------
  Per-family configuration fillers
  ---------------------------------------------------------------------------

  Each filler receives the local Cfg record plus the resolved ModelDir and
  the caller-supplied overrides, and assigns exactly the sub-record fields
  of its family. All other sub-records stay at their clean Default() null
  initialization, so the model factory inside sherpa-onnx cannot pick a
  stale entry. Every parameter is an explicit local AnsiString or Single
  copy that remains alive on the caller's (SherpaBridge_Init) stack frame
  for the whole duration of the TSherpaOnnxOfflineTts.Create call - the
  string-lifetime rule of this unit. }

{ Case A - SUPERTONIC.
  Layout (example: sherpa-onnx-supertonic-3-tts-int8-2026-05-11):
    duration_predictor.int8.onnx   text_encoder.int8.onnx
    vector_estimator.int8.onnx     vocoder.int8.onnx
    tts.json                       unicode_indexer.bin
    voice.bin (a.k.a. voice_style.bin)
  This family uses neither tokens, lexicon, dict-dir nor espeak data -
  all of those fields stay empty. Speaker selection happens later via
  the SpeakerId argument of SherpaBridge_Generate. }
procedure FillSupertonicConfig(var Cfg: TSherpaOnnxOfflineTtsConfig;
  const ModelDir: AnsiString);
var
  Resolved: AnsiString;
begin
  Resolved := FindFileByPattern(ModelDir, 'duration_predictor', '.onnx');
  if Resolved <> '' then Cfg.Model.Supertonic.DurationPredictor := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'text_encoder', '.onnx');
  if Resolved <> '' then Cfg.Model.Supertonic.TextEncoder := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'vector_estimator', '.onnx');
  if Resolved <> '' then Cfg.Model.Supertonic.VectorEstimator := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'vocoder', '.onnx');
  if Resolved <> '' then Cfg.Model.Supertonic.Vocoder := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'tts', '.json');
  if Resolved <> '' then Cfg.Model.Supertonic.TtsJson := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'unicode_indexer', '.bin');
  if Resolved <> '' then Cfg.Model.Supertonic.UnicodeIndexer := Resolved;

  // Voice style binary: published as voice.bin or voice_style.bin. The
  // generic "voice*.bin" pattern search is only a last resort and must
  // never return voices.bin (that file belongs to Kokoro/Kitten).
  Resolved := FirstExisting([
    AddSlash(ModelDir) + 'voice.bin',
    AddSlash(ModelDir) + 'voice_style.bin']);
  if Resolved = '' then
    Resolved := FindFileByPattern(ModelDir, 'voice', '.bin');
  if (Resolved <> '') and
     (LowerCase(ExtractFileName(Resolved)) <> 'voices.bin') then
    Cfg.Model.Supertonic.VoiceStyle := Resolved;
end;

{ Case B - POCKET (zero-shot voice cloning).
  Layout (example: sherpa-onnx-pocketTTS-zh-en-...):
    lm_flow.int8.onnx      lm_main.int8.onnx
    text_conditioner.int8.onnx (optional alternative to lm_main)
    encoder.int8.onnx      decoder.int8.onnx
    vocab.json             token_scores.json
  Voice cloning happens per call through the reference audio set with
  SherpaBridge_SetReferenceAudio; the config only carries the files and
  the embedding cache capacity. }
procedure FillPocketConfig(var Cfg: TSherpaOnnxOfflineTtsConfig;
  const ModelDir: AnsiString);
var
  Resolved: AnsiString;
begin
  Resolved := FindFileByPattern(ModelDir, 'lm_flow', '.onnx');
  if Resolved <> '' then Cfg.Model.Pocket.LmFlow := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'lm_main', '.onnx');
  if Resolved <> '' then Cfg.Model.Pocket.LmMain := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'text_conditioner', '.onnx');
  if Resolved <> '' then Cfg.Model.Pocket.TextConditioner := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'encoder', '.onnx');
  if Resolved <> '' then Cfg.Model.Pocket.Encoder := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'decoder', '.onnx');
  if Resolved <> '' then Cfg.Model.Pocket.Decoder := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'vocab', '.json');
  if Resolved <> '' then Cfg.Model.Pocket.VocabJson := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'token_scores', '.json');
  if Resolved <> '' then Cfg.Model.Pocket.TokenScoresJson := Resolved;

  // Documented default: 50 cached voice embeddings.
  Cfg.Model.Pocket.VoiceEmbeddingCacheCapacity := DEFAULT_POCKET_VOICE_CACHE;
end;

{ Case C - ZIPVOICE (zero-shot voice cloning).
  Layout (example: sherpa-onnx-zipvoice-zh-en-...):
    tokens.txt        encoder.int8.onnx
    decoder.int8.onnx vocoder.int8.onnx
    lexicon.txt       (optional)
    espeak-ng-data/   (optional, ignored by v2.0.x)
  Tuning parameters use the documented ZipVoice defaults unless the host
  overrode them via SherpaBridge_SetCloneParams. Cloning audio itself is
  passed per call through the reference-audio globals. }
procedure FillZipVoiceConfig(var Cfg: TSherpaOnnxOfflineTtsConfig;
  const ModelDir, STokensPath, SDataDir, SLexiconPath: AnsiString);
var
  Resolved: AnsiString;
begin
  // Tokens: explicit parameter wins, otherwise tokens.txt in the folder.
  if STokensPath <> '' then
    Cfg.Model.ZipVoice.Tokens := STokensPath
  else
  begin
    Resolved := FindFileByPattern(ModelDir, 'tokens', '.txt');
    if Resolved <> '' then Cfg.Model.ZipVoice.Tokens := Resolved;
  end;

  Resolved := FindFileByPattern(ModelDir, 'encoder', '.onnx');
  if Resolved <> '' then Cfg.Model.ZipVoice.Encoder := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'decoder', '.onnx');
  if Resolved <> '' then Cfg.Model.ZipVoice.Decoder := Resolved;

  Resolved := FindFileByPattern(ModelDir, 'vocoder', '.onnx');
  if Resolved <> '' then Cfg.Model.ZipVoice.Vocoder := Resolved;

  // Optional espeak-ng-data (ignored by the v2.0.x runtime, but wired for
  // completeness and older runtimes). Only assigned when it really exists.
  if SDataDir <> '' then
    Cfg.Model.ZipVoice.DataDir := SDataDir
  else
  begin
    Resolved := AddSlash(ModelDir) + 'espeak-ng-data';
    if DirectoryExists(Resolved) then
      Cfg.Model.ZipVoice.DataDir := Resolved;
  end;

  // Optional lexicon (ZipVoice is lexicon based).
  if SLexiconPath <> '' then
    Cfg.Model.ZipVoice.Lexicon := SLexiconPath
  else
  begin
    Resolved := FirstExisting([
      AddSlash(ModelDir) + 'lexicon.txt',
      AddSlash(ExtractFileDir(ModelDir)) + 'lexicon.txt']);
    if Resolved <> '' then Cfg.Model.ZipVoice.Lexicon := Resolved;
  end;

  // Tuning parameters: documented defaults, overridable per host through
  // SherpaBridge_SetCloneParams before Init. The Initialize operator of
  // the record already set the same values, the explicit assignment just
  // makes the source of these numbers visible at the point of use.
  Cfg.Model.ZipVoice.FeatScale := GCloneFeatScale;
  Cfg.Model.ZipVoice.Tshift := GCloneTShift;
  Cfg.Model.ZipVoice.TargetRms := GCloneTargetRms;
  Cfg.Model.ZipVoice.GuidanceScale := GCloneGuidanceScale;
end;

{ Case D - KITTENTTS.
  Layout (example: kitten-nano-en-v0_1-fp16):
    model.fp16.onnx   (or model.onnx / model.int8.onnx)
    voices.bin
    tokens.txt
    lexicon.txt / lexicon-en-us.txt / lexicon-us-en.txt
    espeak-ng-data/   (optional)
  The lexicon is probed inside the model folder and in its parent folder,
  because the release archives ship the lexicon next to the model folder. }
procedure FillKittenConfig(var Cfg: TSherpaOnnxOfflineTtsConfig;
  const ModelDir, SModelPath, STokensPath, SDataDir, SLexiconPath: AnsiString;
  LengthScale: Single);
var
  Resolved: AnsiString;
begin
  // If the caller passed the model .onnx directly, use it as-is;
  // otherwise probe the conventional names inside the folder.
  if IsFile(SModelPath) and (Pos('.onnx', LowerCase(SModelPath)) > 0) then
    Cfg.Model.Kitten.Model := SModelPath
  else
  begin
    Resolved := FirstExisting([
      AddSlash(ModelDir) + 'model.fp16.onnx',
      AddSlash(ModelDir) + 'model.onnx',
      AddSlash(ModelDir) + 'model.int8.onnx']);
    if Resolved = '' then
      Resolved := FindFileByPattern(ModelDir, 'model', '.onnx');
    if Resolved = '' then
      Resolved := AddSlash(ModelDir) + 'model.onnx'; // let the runtime
    Cfg.Model.Kitten.Model := Resolved;              // report the error
  end;

  // voices.bin was required by the detection, so it definitely exists.
  Cfg.Model.Kitten.Voices := AddSlash(ModelDir) + 'voices.bin';

  // Tokens: explicit parameter wins, otherwise tokens.txt in the folder.
  if STokensPath <> '' then
    Cfg.Model.Kitten.Tokens := STokensPath
  else
  begin
    Resolved := FindFileByPattern(ModelDir, 'tokens', '.txt');
    if Resolved <> '' then Cfg.Model.Kitten.Tokens := Resolved;
  end;

  // Optional espeak-ng-data. Note for v2.0.x: espeak-ng was removed from
  // the binary, so a kitten bundle without a lexicon cannot work there;
  // Init records ESPEAK_V2_NOTE in GLastError in that case (see the
  // post-Create diagnostics in SherpaBridge_Init).
  if SDataDir <> '' then
    Cfg.Model.Kitten.DataDir := SDataDir
  else
  begin
    Resolved := AddSlash(ModelDir) + 'espeak-ng-data';
    if DirectoryExists(Resolved) then
      Cfg.Model.Kitten.DataDir := Resolved;
  end;

  // Optional lexicon (e.g. lexicon-en-us.txt shipped beside the folder or
  // inside the model folder itself; lexicon-us-en.txt is an alternative
  // spelling seen in the wild).
  if SLexiconPath <> '' then
    Cfg.Model.Kitten.Lexicon := SLexiconPath
  else
  begin
    Resolved := FirstExisting([
      AddSlash(ModelDir) + 'lexicon.txt',
      AddSlash(ModelDir) + 'lexicon-en-us.txt',
      AddSlash(ModelDir) + 'lexicon-us-en.txt',
      AddSlash(ExtractFileDir(ModelDir)) + 'lexicon.txt',
      AddSlash(ExtractFileDir(ModelDir)) + 'lexicon-en-us.txt',
      AddSlash(ExtractFileDir(ModelDir)) + 'lexicon-us-en.txt']);
    if Resolved <> '' then Cfg.Model.Kitten.Lexicon := Resolved;
  end;

  // Speaking pace: explicit LengthScale or the natural default of 1.0.
  if LengthScale > 0 then
    Cfg.Model.Kitten.LengthScale := LengthScale
  else
    Cfg.Model.Kitten.LengthScale := DEFAULT_LENGTH_SCALE;
end;

{ Case E - KOKORO.
  Layout (example: kokoro-int8-multi-lang-v1_1):
    model.int8.onnx    (or model.onnx / model.fp16.onnx)
    voices.bin
    tokens.txt
    lexicon.txt / lexicon-us-en.txt / lexicon-gb-en.txt / lexicon-zh.txt
    dict/              (jieba dictionary for Chinese variants, optional)
    espeak-ng-data/    (optional, espeak-based English bundles) }
procedure FillKokoroConfig(var Cfg: TSherpaOnnxOfflineTtsConfig;
  const ModelDir, SModelPath, STokensPath, SDataDir, SLexiconPath,
  SDictDir: AnsiString; LengthScale: Single);
var
  Resolved: AnsiString;
begin
  if IsFile(SModelPath) and (Pos('.onnx', LowerCase(SModelPath)) > 0) then
    Cfg.Model.Kokoro.Model := SModelPath
  else
  begin
    Resolved := FirstExisting([
      AddSlash(ModelDir) + 'model.int8.onnx',
      AddSlash(ModelDir) + 'model.onnx',
      AddSlash(ModelDir) + 'model.fp16.onnx']);
    if Resolved = '' then
      Resolved := FindFileByPattern(ModelDir, 'model', '.onnx');
    if Resolved = '' then
      Resolved := AddSlash(ModelDir) + 'model.onnx';
    Cfg.Model.Kokoro.Model := Resolved;
  end;

  Cfg.Model.Kokoro.Voices := AddSlash(ModelDir) + 'voices.bin';

  // Tokens: explicit parameters first, then the files that ship inside
  // the kokoro archives.
  if STokensPath <> '' then
    Cfg.Model.Kokoro.Tokens := STokensPath
  else
  begin
    Resolved := FindFileByPattern(ModelDir, 'tokens', '.txt');
    if Resolved <> '' then Cfg.Model.Kokoro.Tokens := Resolved;
  end;

  // Lexicon: all published spellings, inside the folder or next to it.
  if SLexiconPath <> '' then
    Cfg.Model.Kokoro.Lexicon := SLexiconPath
  else
  begin
    Resolved := FirstExisting([
      AddSlash(ModelDir) + 'lexicon.txt',
      AddSlash(ModelDir) + 'lexicon-us-en.txt',
      AddSlash(ModelDir) + 'lexicon-gb-en.txt',
      AddSlash(ModelDir) + 'lexicon-zh.txt',
      AddSlash(ExtractFileDir(ModelDir)) + 'lexicon.txt']);
    if Resolved <> '' then Cfg.Model.Kokoro.Lexicon := Resolved;
  end;

  // Optional espeak-ng-data (lexicon-free phonemization). Only assigned
  // when the directory really exists - an invalid path would make the
  // runtime fail at load time.
  if SDataDir <> '' then
    Cfg.Model.Kokoro.DataDir := SDataDir
  else
  begin
    Resolved := AddSlash(ModelDir) + 'espeak-ng-data';
    if DirectoryExists(Resolved) then
      Cfg.Model.Kokoro.DataDir := Resolved;
  end;

  // Optional jieba dictionary for the Chinese kokoro variants.
  if SDictDir <> '' then
    Cfg.Model.Kokoro.DictDir := SDictDir
  else
  begin
    Resolved := AddSlash(ModelDir) + 'dict';
    if DirectoryExists(Resolved) then
      Cfg.Model.Kokoro.DictDir := Resolved;
  end;

  // Lang: only when the host set one via SherpaBridge_SetLang. Kokoro
  // multi-lang bundles need it for phonemizer selection; the runtime
  // defaults sensibly when the field stays empty.
  if GLang <> '' then
    Cfg.Model.Kokoro.Lang := GLang;

  if LengthScale > 0 then
    Cfg.Model.Kokoro.LengthScale := LengthScale
  else
    Cfg.Model.Kokoro.LengthScale := DEFAULT_LENGTH_SCALE;
end;

{ Case F - MATCHA.
  Layout (examples: matcha-icefall-en_US-ljspeech + vocos-22khz-univ,
                  matcha-icefall-zh-baker     + hifigan_vocoder):
    model-steps-3.onnx     acoustic model ("model-steps-*.onnx")
    vocos-22khz-univ.onnx  vocoder ("vocos*.onnx" or "hifigan*.onnx"),
                           in the model folder or in a sibling folder
    tokens.txt
    lexicon.txt / espeak-ng-data / dict   (language dependent, optional) }
procedure FillMatchaConfig(var Cfg: TSherpaOnnxOfflineTtsConfig;
  const ModelDir, STokensPath, SDataDir, SLexiconPath, SDictDir: AnsiString;
  NoiseScale, LengthScale: Single);
var
  Resolved: AnsiString;
begin
  Resolved := FindFileByPattern(ModelDir, 'model-steps-', '.onnx');
  if Resolved <> '' then Cfg.Model.Matcha.AcousticModel := Resolved;

  // Vocoder: prefer vocos, fall back to hifigan. Search the model folder
  // first, then the parent folder and its sub-folders (release tarballs
  // ship acoustic model and vocoder as sibling directories, e.g.
  // hifigan_vocoder/hifigan_vocoder.onnx next to the matcha folder).
  Resolved := FindFileByPattern(ModelDir, 'vocos', '.onnx');
  if Resolved = '' then
    Resolved := FindFileByPattern(ModelDir, 'hifigan', '.onnx');
  if Resolved = '' then
    Resolved := FindVocoderNear(ExtractFileDir(ModelDir), 'vocos', '.onnx');
  if Resolved = '' then
    Resolved := FindVocoderNear(ExtractFileDir(ModelDir), 'hifigan', '.onnx');
  if Resolved <> '' then Cfg.Model.Matcha.Vocoder := Resolved;

  if STokensPath <> '' then
    Cfg.Model.Matcha.Tokens := STokensPath
  else
  begin
    Resolved := FindFileByPattern(ModelDir, 'tokens', '.txt');
    if Resolved <> '' then Cfg.Model.Matcha.Tokens := Resolved;
  end;

  if SLexiconPath <> '' then
    Cfg.Model.Matcha.Lexicon := SLexiconPath
  else
  begin
    Resolved := FirstExisting([
      AddSlash(ModelDir) + 'lexicon.txt',
      AddSlash(ExtractFileDir(ModelDir)) + 'lexicon.txt']);
    if Resolved <> '' then Cfg.Model.Matcha.Lexicon := Resolved;
  end;

  if SDataDir <> '' then
    Cfg.Model.Matcha.DataDir := SDataDir
  else
  begin
    Resolved := AddSlash(ModelDir) + 'espeak-ng-data';
    if DirectoryExists(Resolved) then
      Cfg.Model.Matcha.DataDir := Resolved;
  end;

  if SDictDir <> '' then
    Cfg.Model.Matcha.DictDir := SDictDir
  else
  begin
    Resolved := AddSlash(ModelDir) + 'dict';
    if DirectoryExists(Resolved) then
      Cfg.Model.Matcha.DictDir := Resolved;
  end;

  // Matcha uses NoiseScale + LengthScale (no NoiseScaleW, unlike VITS).
  if NoiseScale > 0 then
    Cfg.Model.Matcha.NoiseScale := NoiseScale
  else
    Cfg.Model.Matcha.NoiseScale := DEFAULT_NOISE_SCALE;
  if LengthScale > 0 then
    Cfg.Model.Matcha.LengthScale := LengthScale
  else
    Cfg.Model.Matcha.LengthScale := DEFAULT_LENGTH_SCALE;
end;

{ Case G - VITS / MMS (fallback).
  Classic single-file layout (vits-melo-tts-zh_en, vits-piper-*, mms-tts-*,
  aishell3 G_*.onnx, ...):
    model.onnx / vits-*.onnx / mms-*.onnx / G_*.onnx
    tokens.txt
    lexicon.txt / dict/ / espeak-ng-data   (language dependent, optional)
  The v1 bridge filled exactly these fields - behaviour is preserved. }
procedure FillVitsConfig(var Cfg: TSherpaOnnxOfflineTtsConfig;
  const ModelDir, SModelPath, STokensPath, SDataDir, SLexiconPath,
  SDictDir: AnsiString; NoiseScale, NoiseScaleW, LengthScale: Single);
var
  Resolved: AnsiString;
begin
  // If the caller passed a concrete .onnx file use it as-is; otherwise
  // probe the conventional names inside the model folder.
  if IsFile(SModelPath) and (Pos('.onnx', LowerCase(SModelPath)) > 0) then
    Cfg.Model.Vits.Model := SModelPath
  else
  begin
    Resolved := FirstExisting([
      AddSlash(ModelDir) + 'model.onnx',
      AddSlash(ModelDir) + 'model.int8.onnx',
      AddSlash(ModelDir) + 'model.fp16.onnx']);
    if Resolved = '' then
      Resolved := FindFileByPattern(ModelDir, 'vits', '.onnx');
    if Resolved = '' then
      Resolved := FindFileByPattern(ModelDir, 'mms', '.onnx');
    if Resolved = '' then
      Resolved := FindFileByPattern(ModelDir, 'G_', '.onnx');
    if Resolved = '' then
      Resolved := SModelPath;  // v1 compatibility: pass the path through
    Cfg.Model.Vits.Model := Resolved;   // and let the runtime report it
  end;

  if STokensPath <> '' then
    Cfg.Model.Vits.Tokens := STokensPath
  else
  begin
    Resolved := FindFileByPattern(ModelDir, 'tokens', '.txt');
    if Resolved <> '' then Cfg.Model.Vits.Tokens := Resolved;
  end;

  if SLexiconPath <> '' then
    Cfg.Model.Vits.Lexicon := SLexiconPath
  else
  begin
    Resolved := FirstExisting([
      AddSlash(ModelDir) + 'lexicon.txt',
      AddSlash(ExtractFileDir(ModelDir)) + 'lexicon.txt']);
    if Resolved <> '' then Cfg.Model.Vits.Lexicon := Resolved;
  end;

  if SDataDir <> '' then
    Cfg.Model.Vits.DataDir := SDataDir
  else
  begin
    Resolved := AddSlash(ModelDir) + 'espeak-ng-data';
    if DirectoryExists(Resolved) then
      Cfg.Model.Vits.DataDir := Resolved;
  end;

  if SDictDir <> '' then
    Cfg.Model.Vits.DictDir := SDictDir
  else
  begin
    Resolved := AddSlash(ModelDir) + 'dict';
    if DirectoryExists(Resolved) then
      Cfg.Model.Vits.DictDir := Resolved;
  end;

  // VITS default synthesis parameters (identical to the v1 bridge):
  // only override the defaults when the caller passes a value > 0.
  if NoiseScale > 0 then
    Cfg.Model.Vits.NoiseScale := NoiseScale
  else
    Cfg.Model.Vits.NoiseScale := DEFAULT_NOISE_SCALE;
  if NoiseScaleW > 0 then
    Cfg.Model.Vits.NoiseScaleW := NoiseScaleW
  else
    Cfg.Model.Vits.NoiseScaleW := DEFAULT_NOISE_SCALE_W;
  if LengthScale > 0 then
    Cfg.Model.Vits.LengthScale := LengthScale
  else
    Cfg.Model.Vits.LengthScale := DEFAULT_LENGTH_SCALE;
end;

{ ---------------------------------------------------------------------------
  Error recording and text/lang helpers
  --------------------------------------------------------------------------- }

{ Records a message in GLastError. Every exported function funnels its
  failures through here so SherpaBridge_GetLastError always explains the
  most recent problem in human-readable form. Success paths clear the
  message via SetOk. }
procedure SetErr(const Msg: AnsiString);
begin
  GLastError := Msg;
end;

{ Clears GLastError after a successful operation. }
procedure SetOk;
begin
  GLastError := '';
end;

{ Extracts an optional "[lang=xx]" prefix from the start of Text. Returns
  the detected language code (lower-cased, without brackets) and the
  remaining text; when no prefix is present, LangOut is '' and TextOut is
  the input unchanged. Tolerates arbitrary whitespace after the closing
  bracket. Example: '[lang=de]  Guten Tag.' -> 'de', 'Guten Tag.' }
procedure ExtractInlineLang(const Text: AnsiString; out LangOut,
  TextOut: AnsiString);
var
  Lower: AnsiString;
  Rest: AnsiString;
  ClosePos: Integer;
  LangCode: AnsiString;
  I: Integer;
begin
  LangOut := '';
  TextOut := Text;

  if Copy(Text, 1, 6) <> '[lang=' then Exit;

  ClosePos := Pos(']', Text);
  if ClosePos <= 7 then Exit;  // "[lang=]" or no closing bracket

  LangCode := LowerCase(Copy(Text, 7, ClosePos - 7));
  if LangCode = '' then Exit;

  // Sanity check: letters (and '-' for codes like en-us) only.
  for I := 1 to Length(LangCode) do
    if not (CharInSet(LangCode[I], ['a'..'z', '-'])) then
      Exit;

  Rest := Copy(Text, ClosePos + 1, MaxInt);
  // Strip the whitespace that typically follows the directive.
  while (Rest <> '') and CharInSet(Rest[1], [' ', #9, #13, #10]) do
    Delete(Rest, 1, 1);

  LangOut := LangCode;
  TextOut := Rest;
end;

{ True when Extra (a JSON object string, possibly empty) contains a top
  level "lang" key. Walks the text and scans each complete string literal
  ( honouring \" and \\ escapes ); when a literal's content is exactly
  'lang' and a colon follows, it is the lang key. Occurrences of lang:
  inside a value string are ignored because the unquoted check only runs
  outside literals. Both spellings are recognized: {"lang":"de"} and
  {"lang" : "de"}, plus the lenient unquoted {lang:...}. }
function ExtraHasLangKey(const Extra: AnsiString): Boolean;
var
  I, J: Integer;
  Content, Tail: AnsiString;
begin
  Result := False;
  I := 1;
  while I <= Length(Extra) do
  begin
    case Extra[I] of
      '"':
        begin
          // Scan the complete string literal starting at I.
          J := I + 1;
          while J <= Length(Extra) do
          begin
            if Extra[J] = '\' then
              Inc(J, 2)        // escaped char, skip
            else if Extra[J] = '"' then
              Break
            else
              Inc(J);
          end;
          if J > Length(Extra) then
            Exit(False);       // unterminated literal: malformed, no key
          Content := Copy(Extra, I + 1, J - I - 1);
          if Content = 'lang' then
          begin
            Tail := Trim(Copy(Extra, J + 1, 8));
            if Copy(Tail, 1, 1) = ':' then
              Exit(True);
          end;
          I := J + 1;
        end;
      '\':
        Inc(I, 2);             // stray escape outside a literal
    else
      begin
        if Copy(Extra, I, 5) = 'lang:' then
          Exit(True);          // lenient unquoted key
        Inc(I);
      end;
    end;
  end;
end;

{ Merges the {"lang":"<Lang>"} member into a JSON object string. When Base
  is empty (or not brace-enclosed), the result is a fresh {"lang":"..."}.
  When Base already has members, the lang is prepended right after the
  opening brace: '{"a":1}' becomes '{"lang":"de","a":1}'. The Lang value is
  inserted verbatim, so only pass codes that were validated by
  ExtractInlineLang or came from SetLang (letters and dashes). }
function MergeLangIntoExtra(const Base, Lang: AnsiString): AnsiString;
var
  Trimmed: AnsiString;
begin
  if Lang = '' then
    Exit(Base);

  Trimmed := Trim(Base);
  if (Trimmed = '') or (Trimmed = '{}') then
    Exit('{"lang":"' + Lang + '"}');

  // Insert right after the opening brace; appending at the end would need
  // to detect the closing brace through nested objects, which the simple
  // form below avoids entirely.
  if Trimmed[1] = '{' then
    Exit('{"lang":"' + Lang + '",' + Copy(Trimmed, 2, MaxInt));

  // Not a JSON object at all: keep the caller's string untouched.
  Result := Base;
end;

{ ---------------------------------------------------------------------------
  Exported API - Version
  --------------------------------------------------------------------------- }

{ Returns the version string of the linked sherpa-onnx runtime. The pointer
  stays valid for the lifetime of the DLL: GVersionBuf is a global
  AnsiString that is filled once and never released again. }
function SherpaBridge_Version: PAnsiChar; cdecl;
begin
  try
    if GVersionBuf = '' then
      GVersionBuf := SherpaOnnxGetVersionStr();
    Result := PAnsiChar(GVersionBuf);
  except
    // SherpaOnnxGetVersionStr only copies a static C string; if it ever
    // failed, return a static literal rather than crashing the host.
    Result := 'unknown';
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - Init
  ---------------------------------------------------------------------------

  Signature (identical to v1 - ABI requirement):

    function SherpaBridge_Init(
      ModelPath, TokensPath, DataDir, LexiconPath, DictDir: PAnsiChar;
      NoiseScale, NoiseScaleW, LengthScale, SilenceScale: Single;
      NumThreads, MaxNumSentences, Debug: Integer): Integer; cdecl;

  Returns the sample rate in Hz on success, 0 on failure (v1 contract).

  STRING LIFETIME (important FPC detail, explicitly requested for v2):
  TSherpaOnnxOfflineTts.Create copies its AnsiString fields into a raw C
  record and passes plain PAnsiChar pointers to SherpaOnnxCreateOfflineTts.
  Two layers keep every one of those pointers valid for the whole duration
  of that call:
    1. All PAnsiChar inputs are converted ONCE into local AnsiString
       variables (SModelPath, STokensPath, ...). These locals live until
       the function returns, so no temporary is finalized early.
    2. The copies stored in the local Cfg record carry their own reference
       counts; Cfg is kept untouched on this stack frame until Create()
       has completely finished. The compiler therefore cannot release any
       of those strings while the C API is still reading them. }
function SherpaBridge_Init(ModelPath, TokensPath, DataDir, LexiconPath, DictDir: PAnsiChar;
  NoiseScale, NoiseScaleW, LengthScale, SilenceScale: Single;
  NumThreads, MaxNumSentences, Debug: Integer): Integer; cdecl;
var
  // Cfg is declared as a plain local on purpose: the Initialize operators
  // of the record (see sherpa_onnx.pas) give every AnsiString field a nil
  // value and the numeric fields their documented defaults, so all unused
  // sub-records are "clean null" for the C API right from the start.
  Cfg: TSherpaOnnxOfflineTtsConfig;
  Kind: TModelKind;
  ModelDir: AnsiString;
  // Local AnsiString copies of the PAnsiChar parameters - see the note on
  // string lifetime above. They must stay in scope for the whole call.
  SModelPath, STokensPath, SDataDir, SLexiconPath, SDictDir: AnsiString;
  EspeakDir: AnsiString;
begin
  Result := 0;

  // ---- Tear down a previously loaded model first (same as v1) -----------
  if GTts <> nil then
  begin
    FreeAndNil(GTts);
    GSampleRate := 0;
  end;
  GDetectedKind := mkUnknown;
  GEspeakOnlyNoLexicon := False;

  // ---- Validate mandatory parameters -------------------------------------
  // A nil or empty ModelPath cannot be classified; fail like v1 did when
  // the runtime rejected an empty model path.
  if (ModelPath = nil) or (ModelPath^ = #0) then
  begin
    SetErr('SherpaBridge_Init: ModelPath is nil or empty');
    Exit(0);
  end;

  try
    // Convert the PAnsiChar inputs into managed AnsiStrings ONCE and work
    // only with those copies afterwards (nil converts safely to '').
    SModelPath   := AnsiString(ModelPath);
    STokensPath  := AnsiString(TokensPath);
    SDataDir     := AnsiString(DataDir);
    SLexiconPath := AnsiString(LexiconPath);
    SDictDir     := AnsiString(DictDir);

    // ---- Start from a fully nulled configuration -------------------------
    // Default() runs the Initialize operators of all sub-records: every
    // AnsiString field becomes '' (a nil pointer for the C API) and numeric
    // fields receive their documented defaults. The auto-initialization of
    // the local variable would do the same; the explicit call documents
    // that all unused sub-records deliberately start from clean null values.
    Cfg := Default(TSherpaOnnxOfflineTtsConfig);

    // ---- Common settings shared by all model families ---------------------
    if NumThreads > 0 then
      Cfg.Model.NumThreads := NumThreads
    else
      Cfg.Model.NumThreads := DEFAULT_NUM_THREADS;
    Cfg.Model.Debug := Debug <> 0;
    Cfg.Model.Provider := GProvider;   // 'cpu' default, SetProvider override
    if MaxNumSentences > 0 then
      Cfg.MaxNumSentences := MaxNumSentences
    else
      Cfg.MaxNumSentences := DEFAULT_MAX_NUM_SENTENCES;
    if SilenceScale > 0 then
      Cfg.SilenceScale := SilenceScale
    else
      Cfg.SilenceScale := DEFAULT_SILENCE_SCALE;
    GInitSilenceScale := Cfg.SilenceScale;  // Generate default when the
                                            // caller passes 0 there

    // Optional rule FSTs (inverse text normalization) set via
    // SherpaBridge_SetRuleFiles before Init.
    Cfg.RuleFsts := GRuleFsts;
    Cfg.RuleFars := GRuleFars;

    // ---- Model type detection ----------------------------------------------
    // An explicit architecture hint (SherpaBridge_SetArchHint) overrides
    // the auto-detection; '' (the default) means auto-detect.
    ModelDir := ResolveModelDir(SModelPath);
    if GHasArchHint and (GArchHintKind <> mkUnknown) then
      Kind := GArchHintKind
    else
      Kind := DetectModelKind(ModelDir, SModelPath);
    GDetectedKind := Kind;

    if Kind = mkUnknown then
    begin
      SetErr('SherpaBridge_Init: could not detect a known model family in "' +
        SModelPath + '". Expected one of: supertonic (duration_predictor*.onnx ' +
        '+ vector_estimator*.onnx), pocket (lm_flow*.onnx + lm_main*.onnx), ' +
        'zipvoice (encoder*.onnx + decoder*.onnx + vocoder*.onnx), kitten ' +
        '(kitten + voices.bin), kokoro (voices.bin), matcha (model-steps-*.onnx ' +
        '+ vocos*/hifigan*.onnx) or vits/mms (*.onnx). Use ' +
        'SherpaBridge_SetArchHint to force an architecture.');
      Exit(0);
    end;

    // ---- Fill the matching sub-record --------------------------------------
    case Kind of
      mkSupertonic:
        FillSupertonicConfig(Cfg, ModelDir);
      mkPocket:
        FillPocketConfig(Cfg, ModelDir);
      mkZipVoice:
        FillZipVoiceConfig(Cfg, ModelDir, STokensPath, SDataDir, SLexiconPath);
      mkKitten:
        FillKittenConfig(Cfg, ModelDir, SModelPath, STokensPath, SDataDir,
          SLexiconPath, LengthScale);
      mkKokoro:
        FillKokoroConfig(Cfg, ModelDir, SModelPath, STokensPath, SDataDir,
          SLexiconPath, SDictDir, LengthScale);
      mkMatcha:
        FillMatchaConfig(Cfg, ModelDir, STokensPath, SDataDir, SLexiconPath,
          SDictDir, NoiseScale, LengthScale);
      mkVits:
        FillVitsConfig(Cfg, ModelDir, SModelPath, STokensPath, SDataDir,
          SLexiconPath, SDictDir, NoiseScale, NoiseScaleW, LengthScale);
    end;

    // ---- v2.0.x espeak-ng diagnostics --------------------------------------
    // Remember whether this model is the combination that cannot work on
    // the v2.0.x runtime: espeak-ng-data present and NO lexicon at all.
    // The flag is checked after Create/first Generate fails to produce a
    // precise error message.
    case Kind of
      mkKitten, mkKokoro, mkMatcha, mkVits:
        begin
          if SDataDir <> '' then
            EspeakDir := SDataDir
          else
            EspeakDir := AddSlash(ModelDir) + 'espeak-ng-data';
          GEspeakOnlyNoLexicon :=
            DirectoryExists(EspeakDir) and (Cfg.Model.Vits.Lexicon = '') and
            (Cfg.Model.Matcha.Lexicon = '') and
            (Cfg.Model.Kokoro.Lexicon = '') and
            (Cfg.Model.Kitten.Lexicon = '');
        end;
    end;

    // ---- Instantiate the engine --------------------------------------------
    // IMPORTANT (string safety): Cfg and every AnsiString inside it must
    // stay reachable during this call. TSherpaOnnxOfflineTts.Create builds
    // a raw C record whose PAnsiChar fields point into exactly these
    // strings and hands them to SherpaOnnxCreateOfflineTts. Cfg is a local
    // variable of this stack frame and is not modified afterwards, so FPC
    // keeps every string alive until the function returns - nothing is
    // disposed early.
    try
      GTts := TSherpaOnnxOfflineTts.Create(Cfg);
      GSampleRate := GTts.GetSampleRate;
      if GSampleRate > 0 then
      begin
        Result := GSampleRate;     // success: report the sample rate
        SetOk;
      end
      else
      begin
        FreeAndNil(GTts);
        GSampleRate := 0;
        GDetectedKind := mkUnknown;
        Result := 0;
        if GEspeakOnlyNoLexicon then
          SetErr('SherpaBridge_Init: engine reported sample rate 0. ' +
            ESPEAK_V2_NOTE)
        else
          SetErr('SherpaBridge_Init: engine reported sample rate 0 for "' +
            SModelPath + '"');
      end;
    except
      // Any exception (missing model file, invalid config, out of memory)
      // is mapped to the v1 failure code 0. A DLL must never leak FPC
      // exceptions across the cdecl boundary into the host process.
      on E: Exception do
      begin
        FreeAndNil(GTts);
        GSampleRate := 0;
        GDetectedKind := mkUnknown;
        Result := 0;
        if GEspeakOnlyNoLexicon then
          SetErr('SherpaBridge_Init: ' + E.Message + ' ' + ESPEAK_V2_NOTE)
        else
          SetErr('SherpaBridge_Init: ' + E.Message);
      end;
    end;
  except
    // Safety net for failures before Create (path resolution, record
    // initialization, ...). Must never leak an exception to the host.
    on E: Exception do
    begin
      GTts := nil;
      GSampleRate := 0;
      GDetectedKind := mkUnknown;
      Result := 0;
      SetErr('SherpaBridge_Init: ' + E.Message);
    end;
  end;
end;

{ ---------------------------------------------------------------------------
  Internal synthesis core
  ---------------------------------------------------------------------------

  Shared by SherpaBridge_Generate and SherpaBridge_GenerateEx so both calls
  behave identically. Steps:

    1. Strip an optional "[lang=xx] " prefix from Text (per-call language
       override; highest priority).
    2. Determine the language: inline prefix > LangOverride (GenerateEx) >
       GLang (SetLang). Effective default 'en' for Supertonic.
    3. Build GenCfg: SilenceScale (call value or Init value), Speed, Sid,
       NumSteps (call value or GNumSteps) and Extra:
         - base = ExtraOverride (GenerateEx) or GExtraJson (SetExtraJson)
         - for Supertonic, {"lang":"<Lang>"} is injected when the base has
           no "lang" key yet
       Reference audio (GRefSamples/GRefText) is attached whenever it is
       active, enabling zero-shot cloning in ZipVoice / PocketTTS.
    4. Run GTts.Generate and copy the managed array into a plain GetMem
       block that survives this function.

  Result codes (identical to v1):
     1 = success; OutSamples / OutNumSamples / OutSampleRate are valid
    -1 = engine not initialized
    -2 = Text = nil
    -3 = generation produced no samples
    -4 = exception during generation

  GLastError always carries a human-readable description matching the
  returned code. }
function GenerateCore(Text: PAnsiChar; SpeakerId: Integer; Speed: Single;
  SilenceScaleOverride: Single; SilenceScaleOverrideValid: Boolean;
  NumStepsOverride: Integer; const LangOverride, ExtraOverride: AnsiString;
  ExtraOverrideValid: Boolean;
  out OutSamples: PSingle; out OutNumSamples: Integer;
  out OutSampleRate: Integer): Integer; cdecl;
var
  Audio: TSherpaOnnxGeneratedAudio;
  GenCfg: TSherpaOnnxGenerationConfig;
  Count: Integer;
  Buf, SrcPtr: PSingle;
  SText, CleanText: AnsiString;
  InlineLang, EffLang, EffExtra: AnsiString;
  NumSteps: Integer;
begin
  Result := 0;
  OutSamples := nil;
  OutNumSamples := 0;
  OutSampleRate := 0;

  if GTts = nil then
  begin
    SetErr('Generate: engine not initialized (SherpaBridge_Init failed or ' +
      'was not called)');
    Exit(-1);
  end;
  if Text = nil then
  begin
    SetErr('Generate: Text is nil');
    Exit(-2);
  end;

  try
    // Local managed copy of the input text; must stay alive until
    // GTts.Generate returns because its PAnsiChar is passed to the C API.
    SText := AnsiString(Text);

    // 1. Optional inline language directive at the very start.
    ExtractInlineLang(SText, InlineLang, CleanText);
    if InlineLang <> '' then
      SText := CleanText;

    // 2. Effective language for this call.
    if InlineLang <> '' then
      EffLang := InlineLang
    else if LangOverride <> '' then
      EffLang := LangOverride
    else
      EffLang := GLang;
    // Supertonic expects a language in Extra; the documented default is
    // 'en', applied when nothing was set at all.
    if (EffLang = '') and (GDetectedKind = mkSupertonic) then
      EffLang := 'en';

    // 3. Generation config. Default() gives SilenceScale=0.2, Speed=1.0,
    // NumSteps=5 and empty reference / extra inputs; the bridge globals
    // and per-call overrides then refine exactly what is needed.
    GenCfg := Default(TSherpaOnnxGenerationConfig);
    if SilenceScaleOverrideValid and (SilenceScaleOverride > 0) then
      GenCfg.SilenceScale := SilenceScaleOverride
    else
      GenCfg.SilenceScale := GInitSilenceScale;
    GenCfg.Speed := Speed;
    GenCfg.Sid := SpeakerId;

    if NumStepsOverride > 0 then
      NumSteps := NumStepsOverride
    else
      NumSteps := GNumSteps;
    if NumSteps > 0 then
      GenCfg.NumSteps := NumSteps;   // 0 keeps the API default of 5

    // Extra JSON: per-call override wins over the SetExtraJson global.
    if ExtraOverrideValid then
      EffExtra := ExtraOverride
    else
      EffExtra := GExtraJson;
    // Supertonic: inject {"lang":"<Lang>"} when no lang key is present.
    if (GDetectedKind = mkSupertonic) and (EffLang <> '') then
      if not ExtraHasLangKey(EffExtra) then
        EffExtra := MergeLangIntoExtra(EffExtra, EffLang);
    GenCfg.Extra := EffExtra;

    // Zero-shot voice cloning: attach the active reference audio and its
    // transcript (set through SherpaBridge_SetReferenceAudio).
    if Length(GRefSamples) > 0 then
    begin
      GenCfg.ReferenceAudio := GRefSamples;
      GenCfg.ReferenceAudioLen := Length(GRefSamples);
      GenCfg.ReferenceSampleRate := GRefSampleRate;
      GenCfg.ReferenceText := GRefText;
    end;

    // 4. Synthesis. All AnsiStrings consumed by this call (SText,
    // EffExtra, GRefText copy inside GenCfg) are local or global managed
    // strings that outlive the call.
    Audio := GTts.Generate(SText, GenCfg, nil, nil);
    Count := Length(Audio.Samples);

    if Count > 0 then
    begin
      // Copy the raw float data into an unmanaged GetMem buffer. Move()
      // must run while the managed array is still alive - it is, because
      // Audio stays in scope until the end of this function.
      SrcPtr := PSingle(Audio.Samples);
      GetMem(Buf, Count * SizeOf(Single));
      Move(SrcPtr^, Buf^, Count * SizeOf(Single));
      OutSamples := Buf;
      OutNumSamples := Count;
      if Audio.SampleRate > 0 then
        OutSampleRate := Audio.SampleRate
      else
        OutSampleRate := GSampleRate;
      Result := 1;
      SetOk;
    end
    else
    begin
      Result := -3;
      if GEspeakOnlyNoLexicon then
        SetErr('Generate: no samples generated. ' + ESPEAK_V2_NOTE)
      else
        SetErr('Generate: the model returned 0 samples for the given text');
    end;
  except
    // Never let an FPC exception escape through the cdecl export.
    on E: Exception do
    begin
      Result := -4;
      if GEspeakOnlyNoLexicon then
        SetErr('Generate: ' + E.Message + ' ' + ESPEAK_V2_NOTE)
      else
        SetErr('Generate: ' + E.Message);
    end;
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - Generate
  ---------------------------------------------------------------------------

  v1-compatible call: SilenceScale falls back to the value given to Init
  (or the 0.2 default), NumSteps / Lang / ExtraJson come from the Set*
  exports. See GenerateCore for the result codes and buffer contract. }
function SherpaBridge_Generate(Text: PAnsiChar; SpeakerId: Integer; Speed: Single;
  out OutSamples: PSingle; out OutNumSamples: Integer; out OutSampleRate: Integer): Integer; cdecl;
begin
  Result := GenerateCore(Text, SpeakerId, Speed, 0, False, 0, '', '', False,
    OutSamples, OutNumSamples, OutSampleRate);
end;

{ ---------------------------------------------------------------------------
  Exported API - GenerateEx (all-in-one extended generate)
  ---------------------------------------------------------------------------

  Runs synthesis with explicit per-call SilenceScale, NumSteps, Lang and
  ExtraJson, plus any active reference audio (SetReferenceAudio). Passing
  0 / nil / '' for the per-call values falls back to the corresponding
  global settings, so GenerateEx('txt', 0, 1.0, 0, 0, nil, nil, ...) is
  exactly SherpaBridge_Generate('txt', 0, 1.0, ...). The returned buffer
  is the same GetMem allocation contract as Generate and is freed via
  SherpaBridge_FreeSamples. Result codes match Generate (-1, -2, -3, -4;
  1 = success). }
function SherpaBridge_GenerateEx(Text: PAnsiChar; SpeakerId: Integer;
  Speed, SilenceScale: Single; NumSteps: Integer; Lang, ExtraJson: PAnsiChar;
  out OutSamples: PSingle; out OutNumSamples: Integer;
  out OutSampleRate: Integer): Integer; cdecl;
var
  LangStr, ExtraStr: AnsiString;
begin
  // Convert once into locals that stay alive for the whole call.
  if Lang <> nil then
    LangStr := AnsiString(Lang)
  else
    LangStr := '';
  if ExtraJson <> nil then
    ExtraStr := AnsiString(ExtraJson)
  else
    ExtraStr := '';
  Result := GenerateCore(Text, SpeakerId, Speed, SilenceScale,
    SilenceScale > 0, NumSteps, LangStr, ExtraStr, True,
    OutSamples, OutNumSamples, OutSampleRate);
end;

{ ---------------------------------------------------------------------------
  Exported API - FreeSamples
  ---------------------------------------------------------------------------

  Releases a sample buffer previously returned by SherpaBridge_Generate or
  SherpaBridge_GenerateEx. GetMem/FreeMem form a matched pair inside FPC:
  a buffer allocated in one export of this DLL is safely freed in another
  export of the same DLL. Passing nil is explicitly allowed and does
  nothing. }
procedure SherpaBridge_FreeSamples(Samples: PSingle); cdecl;
begin
  if Samples <> nil then
    FreeMem(Samples);
end;

{ ---------------------------------------------------------------------------
  Exported API - Shutdown
  ---------------------------------------------------------------------------

  Unloads the current model and resets the global state. Safe to call at
  any time, even when no model is loaded. Runtime options set through the
  Set* exports (provider, lang, extra JSON, ...) deliberately SURVIVE a
  shutdown, so a host can Shutdown + Init repeatedly without re-issuing
  its configuration; only SherpaBridge_ResetAll (called automatically on
  DLL detach) clears them. }
procedure SherpaBridge_Shutdown; cdecl;
begin
  try
    if GTts <> nil then
      FreeAndNil(GTts);
    GSampleRate := 0;
    GDetectedKind := mkUnknown;
    GEspeakOnlyNoLexicon := False;
    SetOk;
  except
    // Ignore: Shutdown must never raise into the host, even if the
    // runtime's destructor misbehaves.
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - GetNumSpeakers
  ---------------------------------------------------------------------------

  Returns the number of speakers/voices of the loaded model (>= 1), or 0
  when no model is loaded. Typical values: VITS/MMS = 1, MeloTTS = 2,
  Kokoro = 10..100 depending on the bundle, KittenTTS = preset voices.
  Queries SherpaOnnxOfflineTtsNumSpeakers through the wrapper class. }
function SherpaBridge_GetNumSpeakers: Integer; cdecl;
begin
  if GTts = nil then
    Result := 0
  else
  try
    Result := GTts.GetNumSpeakers;
  except
    Result := 0;
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - GetSampleRate
  ---------------------------------------------------------------------------

  Returns the sample rate in Hz of the loaded model, or 0 when no model
  is loaded. Identical to the value SherpaBridge_Init returned. }
function SherpaBridge_GetSampleRate: Integer; cdecl;
begin
  if GTts = nil then
    Result := 0
  else
    Result := GSampleRate;
end;

{ ---------------------------------------------------------------------------
  Exported API - GetDetectedArch
  ---------------------------------------------------------------------------

  Returns the architecture of the loaded (or last detected) model as a
  stable PAnsiChar: 'supertonic', 'pocket', 'zipvoice', 'kitten', 'kokoro',
  'matcha', 'vits' - or 'unknown' when nothing is loaded / detected. The
  pointer stays valid until the next call of this function. }
function SherpaBridge_GetDetectedArch: PAnsiChar; cdecl;
begin
  try
    GArchBuf := KindToArchName(GDetectedKind);
    Result := PAnsiChar(GArchBuf);
  except
    Result := 'unknown';
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - GetModelLang
  ---------------------------------------------------------------------------

  Returns the language of the loaded model as reported by the runtime
  (GTts.GetLang, e.g. 'en-us'), or '' when no model is loaded or the
  runtime did not provide a language. The pointer stays valid until the
  next call of this function. }
function SherpaBridge_GetModelLang: PAnsiChar; cdecl;
begin
  try
    if GTts = nil then
      GLangBuf := ''
    else
      GLangBuf := GTts.GetLang;
    Result := PAnsiChar(GLangBuf);
  except
    GLangBuf := '';
    Result := PAnsiChar(GLangBuf);
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - GetLastError
  ---------------------------------------------------------------------------

  Returns the last human-readable error message recorded by this DLL, or
  '' (a valid empty PAnsiChar) when the last operation succeeded. The
  pointer stays valid until the next DLL call that changes the state. }
function SherpaBridge_GetLastError: PAnsiChar; cdecl;
begin
  Result := PAnsiChar(GLastError);
end;

{ ---------------------------------------------------------------------------
  Exported API - SetProvider
  ---------------------------------------------------------------------------

  Sets the ONNX Runtime execution provider used by the NEXT Init call:
  'cpu' (default), 'cuda', 'directml', ... Passing nil resets to 'cpu'.
  The provider is stored globally and read by SherpaBridge_Init; it has
  no effect on an already loaded model. }
procedure SherpaBridge_SetProvider(Provider: PAnsiChar); cdecl;
begin
  try
    if (Provider = nil) or (Provider^ = #0) then
      GProvider := 'cpu'
    else
      GProvider := AnsiString(Provider);
  except
    GProvider := 'cpu';
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - SetArchHint
  ---------------------------------------------------------------------------

  Overrides the model architecture for the NEXT Init call. Passing nil, ''
  or 'auto' re-enables auto-detection; any of 'supertonic', 'pocket',
  'zipvoice', 'kitten', 'kokoro', 'matcha', 'vits' forces that family.
  An unrecognized non-empty name is ignored (auto-detect stays active), so
  a typo can never brick the bridge. }
procedure SherpaBridge_SetArchHint(ArchName: PAnsiChar); cdecl;
var
  Name: AnsiString;
  Kind: TModelKind;
begin
  try
    if ArchName = nil then
      Name := ''
    else
      Name := AnsiString(ArchName);
    if (Name = '') or (LowerCase(Trim(Name)) = 'auto') then
    begin
      GHasArchHint := False;
      GArchHintKind := mkUnknown;
      Exit;
    end;
    Kind := ArchNameToKind(Name);
    if Kind <> mkUnknown then
    begin
      GHasArchHint := True;
      GArchHintKind := Kind;
    end;
    // Unknown names are deliberately ignored: keep the previous state.
  except
    // Never raise across the cdecl boundary.
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - SetRuleFiles
  ---------------------------------------------------------------------------

  Sets the inverse-text-normalization rule FSTs read by the NEXT Init
  call: RuleFsts (comma-separated .fst files) and RuleFars (comma-
  separated .far archives). Passing nil / '' for a parameter clears it.
  Cfg.RuleFsts / Cfg.RuleFars are filled from these globals in Init. }
procedure SherpaBridge_SetRuleFiles(RuleFsts, RuleFars: PAnsiChar); cdecl;
begin
  try
    if RuleFsts = nil then
      GRuleFsts := ''
    else
      GRuleFsts := AnsiString(RuleFsts);
    if RuleFars = nil then
      GRuleFars := ''
    else
      GRuleFars := AnsiString(RuleFars);
  except
    // Never raise across the cdecl boundary.
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - SetLang
  ---------------------------------------------------------------------------

  Sets the default language code (e.g. 'en', 'de', 'zh'). It is used
  threefold:
    1. Kokoro: filled into Model.Kokoro.Lang by the next Init.
    2. Supertonic: {"lang":"<Lang>"} is injected into GenCfg.Extra by
       Generate / GenerateEx whenever the extra JSON has no "lang" key
       yet. When no language was ever set, Supertonic defaults to 'en'.
    3. Generate / GenerateEx also accept a per-call "[lang=xx] " prefix
       at the start of Text, which overrides this global for that call.
  Passing nil / '' clears the language back to the auto behaviour. }
procedure SherpaBridge_SetLang(Lang: PAnsiChar); cdecl;
begin
  try
    if Lang = nil then
      GLang := ''
    else
      GLang := AnsiString(Lang);
  except
    // Never raise across the cdecl boundary.
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - SetExtraJson
  ---------------------------------------------------------------------------

  Sets a custom JSON object string that Generate / GenerateEx pass as
  TSherpaOnnxGenerationConfig.Extra, e.g. '{"lang":"de","num_steps":5}'.
  Supertonic reads e.g. "lang" from it; flow models read "num_steps" (the
  dedicated SetNumSteps export overrides a missing "num_steps" key).
  Passing nil / '' disables the extra JSON. A per-call ExtraJson argument
  to GenerateEx takes precedence over this global. }
procedure SherpaBridge_SetExtraJson(ExtraJson: PAnsiChar); cdecl;
begin
  try
    if ExtraJson = nil then
      GExtraJson := ''
    else
      GExtraJson := AnsiString(ExtraJson);
  except
    // Never raise across the cdecl boundary.
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - SetNumSteps
  ---------------------------------------------------------------------------

  Sets the number of flow-matching steps passed as GenCfg.NumSteps to
  Supertonic / ZipVoice / PocketTTS models (default 5). Passing <= 0
  restores the default. Applies to Generate and GenerateEx; a per-call
  NumSteps argument to GenerateEx takes precedence. }
procedure SherpaBridge_SetNumSteps(NumSteps: Integer); cdecl;
begin
  if NumSteps > 0 then
    GNumSteps := NumSteps
  else
    GNumSteps := DEFAULT_NUM_STEPS;
end;

{ ---------------------------------------------------------------------------
  Exported API - SetReferenceAudio
  ---------------------------------------------------------------------------

  Zero-shot voice cloning (ZipVoice & PocketTTS): loads a reference wave
  via SherpaOnnxReadWave(AnsiString(RefWavPath)) from sherpa_onnx.pas and
  stores Samples / SampleRate in GRefSamples / GRefSampleRate and the
  transcript in GRefText. Every subsequent Generate / GenerateEx call
  attaches this reference to the generation config until it is cleared or
  replaced.

  Returns 1 on success, 0 on failure (with GLastError set). Passing nil
  or an empty RefWavPath CLEARS the current reference audio (and returns
  1). A missing/unreadable file, or a wave with 0 samples, returns 0. }
function SherpaBridge_SetReferenceAudio(RefWavPath, RefText: PAnsiChar): Integer; cdecl;
var
  SPath, SText: AnsiString;
  Wave: TSherpaOnnxWave;
begin
  Result := 0;
  try
    // Clearing the reference: nil or empty path.
    if (RefWavPath = nil) or (RefWavPath^ = #0) then
    begin
      GRefSamples := nil;
      GRefSampleRate := 0;
      GRefText := '';
      Result := 1;
      SetOk;
      Exit;
    end;

    // Local managed copies; SPath must stay alive while SherpaOnnxReadWave
    // reads it (it converts to PAnsiChar for the C API internally).
    SPath := AnsiString(RefWavPath);
    if RefText <> nil then
      SText := AnsiString(RefText)
    else
      SText := '';

    if not FileExists(SPath) then
    begin
      SetErr('SetReferenceAudio: reference wave not found: ' + SPath);
      Exit(0);
    end;

    Wave := SherpaOnnxReadWave(SPath);
    if Length(Wave.Samples) = 0 then
    begin
      SetErr('SetReferenceAudio: wave contains no samples: ' + SPath);
      Exit(0);
    end;
    if Wave.SampleRate <= 0 then
    begin
      SetErr('SetReferenceAudio: wave has no sample rate: ' + SPath);
      Exit(0);
    end;

    GRefSamples := Wave.Samples;
    GRefSampleRate := Wave.SampleRate;
    GRefText := SText;
    Result := 1;
    SetOk;
  except
    // e.g. SherpaOnnxReadWave raising on a malformed wave header.
    on E: Exception do
    begin
      Result := 0;
      SetErr('SetReferenceAudio: ' + E.Message);
    end;
  end;
end;

{ ---------------------------------------------------------------------------
  Exported API - SetCloneParams
  ---------------------------------------------------------------------------

  Overrides the ZipVoice tuning parameters used by the NEXT Init call:
  FeatScale (documented default 0.1), Tshift (0.5), TargetRms (0.1) and
  GuidanceScale (1.0). Passing <= 0 for a parameter restores its default.
  These values only apply to ZipVoice models; other families ignore them. }
procedure SherpaBridge_SetCloneParams(FeatScale, TShift, TargetRms,
  GuidanceScale: Single); cdecl;
begin
  if FeatScale > 0 then
    GCloneFeatScale := FeatScale
  else
    GCloneFeatScale := 0.1;
  if TShift > 0 then
    GCloneTShift := TShift
  else
    GCloneTShift := 0.5;
  if TargetRms > 0 then
    GCloneTargetRms := TargetRms
  else
    GCloneTargetRms := 0.1;
  if GuidanceScale > 0 then
    GCloneGuidanceScale := GuidanceScale
  else
    GCloneGuidanceScale := 1.0;
end;

{ ---------------------------------------------------------------------------
  Internal state reset (used by the library detach code)
  --------------------------------------------------------------------------- }

{ Frees everything the DLL ever allocated. Called from the library entry
  point on DLL_PROCESS_DETACH so a host that forgets Shutdown cannot leak
  the engine. Must not raise. }
procedure ResetAllState;
begin
  try
    if GTts <> nil then
      FreeAndNil(GTts);
  except
  end;
  GSampleRate := 0;
  GDetectedKind := mkUnknown;
  GEspeakOnlyNoLexicon := False;
  GRefSamples := nil;
  GRefSampleRate := 0;
  GRefText := '';
  GProvider := 'cpu';
  GRuleFsts := '';
  GRuleFars := '';
  GLang := '';
  GExtraJson := '';
  GNumSteps := DEFAULT_NUM_STEPS;
  GHasArchHint := False;
  GArchHintKind := mkUnknown;
  GCloneFeatScale := 0.1;
  GCloneTShift := 0.5;
  GCloneTargetRms := 0.1;
  GCloneGuidanceScale := 1.0;
  GLastError := '';
end;

{ ---------------------------------------------------------------------------
  Export table
  ---------------------------------------------------------------------------
  The five core exports (Init, Generate, FreeSamples, Shutdown,
  GetNumSpeakers) provide the proven 5-function ABI (initialization,
  generation, memory release, shutdown, speaker count) under their exact
  names and cdecl signatures, so LoadLibrary/GetProcAddress based hosts
  work unchanged. SherpaBridge_Version is the additional helper the
  predecessor exported as well. Everything below the core block is purely
  additive: inspection & diagnostics, language / extra JSON / runtime
  options, zero-shot voice cloning and the all-in-one GenerateEx call. }
exports
  // --- Core ABI (unchanged, v1 compatible) -------------------------------
  SherpaBridge_Version,
  SherpaBridge_Init,
  SherpaBridge_Generate,
  SherpaBridge_FreeSamples,
  SherpaBridge_Shutdown,
  SherpaBridge_GetNumSpeakers,
  // --- Inspection & diagnostics -------------------------------------------
  SherpaBridge_GetSampleRate,
  SherpaBridge_GetDetectedArch,
  SherpaBridge_GetModelLang,
  SherpaBridge_GetLastError,
  // --- Language, extra JSON & runtime options -----------------------------
  SherpaBridge_SetProvider,
  SherpaBridge_SetArchHint,
  SherpaBridge_SetRuleFiles,
  SherpaBridge_SetLang,
  SherpaBridge_SetExtraJson,
  SherpaBridge_SetNumSteps,
  // --- Zero-shot voice cloning ---------------------------------------------
  SherpaBridge_SetReferenceAudio,
  SherpaBridge_SetCloneParams,
  // --- All-in-one extended generate ----------------------------------------
  SherpaBridge_GenerateEx;

{ ---------------------------------------------------------------------------
  Library entry point
  ---------------------------------------------------------------------------
  Nothing to initialize globally: the engine is created lazily by
  SherpaBridge_Init and destroyed by SherpaBridge_Shutdown. The RTL entry
  hook below frees every remaining resource (engine, reference audio,
  option globals) on DLL_PROCESS_DETACH, so a host that forgets Shutdown
  cannot leak the model. Dll_Process_Detach_Hook is the documented System
  unit variable of the FPC Windows RTL (rtl/win/syswinh.inc); its type is
  TDLL_Entry_Hook = procedure(dllparam: PtrInt). }

procedure DllEntry(DllParam: PtrInt);
begin
  // No reason parameter needed: this hook only fires for
  // DLL_PROCESS_DETACH. Must not raise.
  ResetAllState;
end;

begin
  Dll_Process_Detach_Hook := @DllEntry;
end.
