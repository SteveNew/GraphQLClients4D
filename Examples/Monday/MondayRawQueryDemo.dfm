object MondayRawQueryDemoForm: TMondayRawQueryDemoForm
  Left = 0
  Top = 0
  Caption = 'TGraphQLQuery with write-back templates'
  ClientHeight = 441
  ClientWidth = 624
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  OnClose = FormClose
  DesignSize = (
    624
    441)
  TextHeight = 15
  object lblStatus: TLabel
    Left = 8
    Top = 417
    Width = 347
    Height = 15
    Anchors = [akLeft, akRight, akBottom]
    Caption = 
      'Press Open, edit a name or use the navigator, then Apply updates' +
      '.'
  end
  object btnOpen: TButton
    Left = 8
    Top = 8
    Width = 75
    Height = 25
    Caption = 'Open'
    TabOrder = 0
    OnClick = btnOpenClick
  end
  object btnApply: TButton
    Left = 89
    Top = 8
    Width = 100
    Height = 25
    Caption = 'Apply updates'
    TabOrder = 1
    OnClick = btnApplyClick
  end
  object btnShowQuery: TButton
    Left = 195
    Top = 8
    Width = 110
    Height = 25
    Caption = 'Show last query'
    TabOrder = 2
    OnClick = btnShowQueryClick
  end
  object DBNavigator1: TDBNavigator
    Left = 8
    Top = 44
    Width = 297
    Height = 25
    DataSource = DataSource1
    VisibleButtons = [nbFirst, nbPrior, nbNext, nbLast, nbInsert, nbDelete, nbEdit, nbPost, nbCancel, nbApplyUpdates, nbCancelUpdates]
    TabOrder = 3
  end
  object DBGrid1: TDBGrid
    Left = 8
    Top = 81
    Width = 608
    Height = 328
    Anchors = [akLeft, akTop, akRight, akBottom]
    DataSource = DataSource1
    DefaultDrawing = False
    TabOrder = 4
    TitleFont.Charset = DEFAULT_CHARSET
    TitleFont.Color = clWindowText
    TitleFont.Height = -12
    TitleFont.Name = 'Segoe UI'
    TitleFont.Style = []
    OnDrawColumnCell = DBGrid1DrawColumnCell
  end
  object GraphQLQuery1: TGraphQLQuery
    OnUpdateError = GraphQLQuery1UpdateError
    FetchOptions.AssignedValues = [evMode]
    FetchOptions.Mode = fmAll
    ResourceOptions.AssignedValues = [rvSilentMode]
    ResourceOptions.SilentMode = True
    UpdateOptions.AssignedValues = [uvCheckRequired, uvAutoCommitUpdates]
    UpdateOptions.CheckRequired = False
    UpdateOptions.AutoCommitUpdates = True
    Left = 344
    Top = 24
  end
  object DataSource1: TDataSource
    DataSet = GraphQLQuery1
    Left = 408
    Top = 24
  end
end
