object MainForm: TMainForm
  Left = 0
  Top = 0
  Caption = 'Delphi / sherpa-onnx Piper TTS Demo'
  ClientHeight = 540
  ClientWidth = 720
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 13
  object pnlHeader: TPanel
    Left = 0
    Top = 0
    Width = 720
    Height = 148
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    ExplicitWidth = 716
    DesignSize = (
      720
      148)
    object lblModel: TLabel
      Left = 12
      Top = 14
      Width = 102
      Height = 13
      Caption = 'Piper model (.onnx):'
    end
    object lblSpeed: TLabel
      Left = 12
      Top = 83
      Width = 35
      Height = 13
      Caption = 'Speed:'
    end
    object lblSpeedValue: TLabel
      Left = 274
      Top = 83
      Width = 23
      Height = 13
      Caption = '1.0 x'
    end
    object lblSpeaker: TLabel
      Left = 330
      Top = 83
      Width = 58
      Height = 13
      Caption = 'Speaker ID:'
    end
    object cboModel: TComboBox
      Left = 128
      Top = 10
      Width = 416
      Height = 21
      Style = csDropDownList
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 0
      OnChange = cboModelChange
      ExplicitWidth = 412
    end
    object btnBrowse: TButton
      Left = 550
      Top = 8
      Width = 75
      Height = 25
      Anchors = [akTop, akRight]
      Caption = 'Browse...'
      TabOrder = 1
      OnClick = btnBrowseClick
      ExplicitLeft = 546
    end
    object btnRescan: TButton
      Left = 631
      Top = 8
      Width = 77
      Height = 25
      Anchors = [akTop, akRight]
      Caption = 'Rescan'
      TabOrder = 2
      OnClick = btnRescanClick
      ExplicitLeft = 627
    end
    object btnVoices: TButton
      Left = 128
      Top = 40
      Width = 225
      Height = 25
      Caption = 'Download Piper Voices (GitHub)'
      TabOrder = 3
      OnClick = btnVoicesClick
    end
    object trkSpeed: TTrackBar
      Left = 58
      Top = 74
      Width = 210
      Height = 32
      Max = 20
      Min = 5
      Frequency = 5
      Position = 10
      TabOrder = 4
      OnChange = trkSpeedChange
    end
    object speSpeaker: TSpinEdit
      Left = 400
      Top = 78
      Width = 70
      Height = 22
      MaxValue = 10000
      MinValue = 0
      TabOrder = 5
      Value = 0
    end
    object btnSpeak: TButton
      Left = 128
      Top = 112
      Width = 100
      Height = 30
      Caption = 'Speak'
      TabOrder = 6
      OnClick = btnSpeakClick
    end
    object btnSaveWav: TButton
      Left = 236
      Top = 112
      Width = 100
      Height = 30
      Caption = 'Save WAV...'
      TabOrder = 7
      OnClick = btnSaveWavClick
    end
  end
  object sbMain: TStatusBar
    Left = 0
    Top = 521
    Width = 720
    Height = 19
    Panels = <
      item
        Width = 300
      end
      item
        Width = 120
      end
      item
        Width = 50
      end>
    ExplicitTop = 520
    ExplicitWidth = 716
  end
  object pnlBody: TPanel
    Left = 0
    Top = 148
    Width = 720
    Height = 373
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 1
    ExplicitWidth = 716
    ExplicitHeight = 372
    object pnlLog: TPanel
      Left = 0
      Top = 233
      Width = 720
      Height = 140
      Align = alBottom
      BevelOuter = bvNone
      Padding.Left = 12
      Padding.Top = 8
      Padding.Right = 12
      Padding.Bottom = 8
      TabOrder = 0
      ExplicitTop = 232
      ExplicitWidth = 716
      object lblLog: TLabel
        Left = 12
        Top = 8
        Width = 22
        Height = 13
        Caption = 'Log:'
      end
      object memLog: TMemo
        Left = 12
        Top = 8
        Width = 696
        Height = 124
        Align = alClient
        ReadOnly = True
        ScrollBars = ssVertical
        TabOrder = 0
        ExplicitWidth = 692
      end
    end
    object pnlText: TPanel
      Left = 0
      Top = 0
      Width = 720
      Height = 233
      Align = alClient
      BevelOuter = bvNone
      Padding.Left = 12
      Padding.Top = 8
      Padding.Right = 12
      Padding.Bottom = 4
      TabOrder = 1
      ExplicitWidth = 716
      ExplicitHeight = 232
      object lblText: TLabel
        Left = 12
        Top = 8
        Width = 69
        Height = 13
        Caption = 'Text to speak:'
      end
      object memText: TMemo
        Left = 12
        Top = 8
        Width = 696
        Height = 221
        Align = alClient
        Lines.Strings = (
          'Hello, and again, welcome to the Aperture Science'
          'text-to-speech enrichment center.'
          ''
          'This voice runs entirely on your own machine,'
          'rendered offline by sherpa-onnx and Piper.'
          ''
          'The cake, as always, is a lie.')
        ScrollBars = ssVertical
        TabOrder = 0
        ExplicitWidth = 692
        ExplicitHeight = 220
      end
    end
  end
  object dlgOpenModel: TOpenDialog
    Filter = 'ONNX models (*.onnx)|*.onnx|All files (*.*)|*.*'
    Options = [ofHideReadOnly, ofPathMustExist, ofFileMustExist, ofEnableSizing]
    Left = 648
    Top = 44
  end
  object dlgSaveWav: TSaveDialog
    DefaultExt = 'wav'
    Filter = 'WAV files (*.wav)|*.wav|All files (*.*)|*.*'
    Options = [ofOverwritePrompt, ofHideReadOnly, ofPathMustExist, ofEnableSizing]
    Left = 648
    Top = 84
  end
end
