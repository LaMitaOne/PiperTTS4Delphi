program SherpaPiperTtsDemo;

{==============================================================================*
 *  Delphi-SherpaONNX-Piper-TTS - demo for 'sherpa_tts_bridge.dll'
 *------------------------------------------------------------------------------
 *  Small, self-contained VCL sample: offline text-to-speech with local Piper /
 *  VITS voices rendered through sherpa-onnx, played back with plain
 *  Winapi.MMSystem / sndPlaySound - no audio engine, no third-party units.
 *
 *  The bridge DLL and everything it needs lives in the 'sherpa\' subfolder
 *  next to this EXE; see uMain.pas and the repository README for the layout.
 *
 *  Compiles out of the box with Delphi XE2+ (Win32 and Win64) - all bridge
 *  imports are 'delayed', so the EXE even starts without the DLL installed.
 *==============================================================================}

uses
  Vcl.Forms,
  uMain in 'uMain.pas' {MainForm};

// The default project resource is intentionally not referenced so the project
// compiles without a .res file; the IDE creates one automatically as soon as
// you add an icon or version info. To re-enable it, uncomment the next line:
// {$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'Delphi / sherpa-onnx Piper TTS Demo';
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
