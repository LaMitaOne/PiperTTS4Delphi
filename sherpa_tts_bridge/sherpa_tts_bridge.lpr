library sherpa_tts_bridge;

{$mode objfpc}{$H+}

uses
  SysUtils, Classes, Windows, sherpa_onnx;

var
  GTts: TSherpaOnnxOfflineTts = nil;
  GSampleRate: Integer = 0;
  GVersionBuf: AnsiString = '';

function SherpaBridge_Version: PAnsiChar; cdecl;
begin
  if GVersionBuf = '' then
    GVersionBuf := SherpaOnnxGetVersionStr();
  Result := PAnsiChar(GVersionBuf);
end;

function SherpaBridge_Init(ModelPath, TokensPath, DataDir, LexiconPath, DictDir: PAnsiChar;
  NoiseScale, NoiseScaleW, LengthScale, SilenceScale: Single;
  NumThreads, MaxNumSentences, Debug: Integer): Integer; cdecl;
var
  Cfg: TSherpaOnnxOfflineTtsConfig;
begin
  Result := 0;
  if GTts <> nil then
  begin
    FreeAndNil(GTts);
    GSampleRate := 0;
  end;

  Cfg.Model.Vits.Model := AnsiString(ModelPath);
  Cfg.Model.Vits.Tokens := AnsiString(TokensPath);
  if (DataDir <> nil) and (DataDir <> #0) then
    Cfg.Model.Vits.DataDir := AnsiString(DataDir);
  if (LexiconPath <> nil) and (LexiconPath <> #0) then
    Cfg.Model.Vits.Lexicon := AnsiString(LexiconPath);
  if (DictDir <> nil) and (DictDir <> #0) then
    Cfg.Model.Vits.DictDir := AnsiString(DictDir);

  if NoiseScale > 0 then Cfg.Model.Vits.NoiseScale := NoiseScale;
  if NoiseScaleW > 0 then Cfg.Model.Vits.NoiseScaleW := NoiseScaleW;
  if LengthScale > 0 then Cfg.Model.Vits.LengthScale := LengthScale;
  if NumThreads > 0 then Cfg.Model.NumThreads := NumThreads else Cfg.Model.NumThreads := 1;
  Cfg.Model.Debug := Debug <> 0;
  Cfg.Model.Provider := 'cpu';
  if MaxNumSentences > 0 then Cfg.MaxNumSentences := MaxNumSentences else Cfg.MaxNumSentences := 1;
  if SilenceScale > 0 then Cfg.SilenceScale := SilenceScale else Cfg.SilenceScale := 0.2;

  try
    GTts := TSherpaOnnxOfflineTts.Create(Cfg);
    if GTts <> nil then
    begin
      GSampleRate := GTts.GetSampleRate;
      if GSampleRate > 0 then
        Result := GSampleRate
      else
        FreeAndNil(GTts);
    end;
  except
    FreeAndNil(GTts);
    Result := 0;
  end;
end;

function SherpaBridge_Generate(Text: PAnsiChar; SpeakerId: Integer; Speed: Single;
  out OutSamples: PSingle; out OutNumSamples: Integer; out OutSampleRate: Integer): Integer; cdecl;
var
  Audio: TSherpaOnnxGeneratedAudio;
  GenCfg: TSherpaOnnxGenerationConfig;
  Count: Integer;
  Buf, SrcPtr: PSingle;
begin
  Result := 0;
  OutSamples := nil;
  OutNumSamples := 0;
  OutSampleRate := 0;

  if GTts = nil then Exit(-1);
  if Text = nil then Exit(-2);

  try
    GenCfg.SilenceScale := 0.2;
    GenCfg.Speed := Speed;
    GenCfg.Sid := SpeakerId;

    Audio := GTts.Generate(AnsiString(Text), GenCfg, nil, nil);
    Count := Length(Audio.Samples);
    if Count > 0 then
    begin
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
    end
    else
      Result := -3;
  except
    Result := -4;
  end;
end;

procedure SherpaBridge_FreeSamples(Samples: PSingle); cdecl;
begin
  if Samples <> nil then
    FreeMem(Samples);
end;

procedure SherpaBridge_Shutdown; cdecl;
begin
  if GTts <> nil then
    FreeAndNil(GTts);
  GSampleRate := 0;
end;

exports
  SherpaBridge_Version,
  SherpaBridge_Init,
  SherpaBridge_Generate,
  SherpaBridge_FreeSamples,
  SherpaBridge_Shutdown;

begin
end.

