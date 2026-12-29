object MondayDemoForm: TMondayDemoForm
  Left = 0
  Top = 0
  Caption = 'GraphQL monday.com example'
  ClientHeight = 481
  ClientWidth = 624
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  OnCreate = FormCreate
  DesignSize = (
    624
    481)
  TextHeight = 15
  object lblProgress: TLabel
    Left = 8
    Top = 457
    Width = 59
    Height = 15
    Anchors = [akLeft, akRight, akBottom]
    Caption = 'Not loaded'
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
  object btnNextPage: TButton
    Left = 89
    Top = 8
    Width = 75
    Height = 25
    Caption = 'Next page'
    TabOrder = 1
    OnClick = btnNextPageClick
  end
  object btnApply: TButton
    Left = 170
    Top = 8
    Width = 100
    Height = 25
    Caption = 'Apply updates'
    TabOrder = 2
    OnClick = btnApplyClick
  end
  object btnShowQuery: TButton
    Left = 276
    Top = 8
    Width = 100
    Height = 25
    Caption = 'Show last query'
    TabOrder = 3
    OnClick = btnShowQueryClick
  end
  object btnRawQueryDemo: TButton
    Left = 382
    Top = 8
    Width = 150
    Height = 25
    Caption = 'TGraphQLQuery demo...'
    TabOrder = 9
    OnClick = btnRawQueryDemoClick
  end
  object DBNavigator1: TDBNavigator
    Left = 8
    Top = 44
    Width = 300
    Height = 25
    DataSource = DataSource1
    VisibleButtons = [nbFirst, nbPrior, nbNext, nbLast, nbInsert, nbDelete, nbEdit, nbPost, nbCancel, nbRefresh, nbApplyUpdates, nbCancelUpdates]
    TabOrder = 4
  end
  object DBGrid1: TDBGrid
    Left = 8
    Top = 81
    Width = 608
    Height = 328
    Anchors = [akLeft, akTop, akRight, akBottom]
    DataSource = DataSource1
    DefaultDrawing = False
    TabOrder = 5
    TitleFont.Charset = DEFAULT_CHARSET
    TitleFont.Color = clWindowText
    TitleFont.Height = -12
    TitleFont.Name = 'Segoe UI'
    TitleFont.Style = []
    OnDrawColumnCell = DBGrid1DrawColumnCell
  end
  object edtName: TEdit
    Left = 8
    Top = 415
    Width = 300
    Height = 23
    Anchors = [akLeft, akBottom]
    TabOrder = 6
    Text = 'New task from TGraphQLQuery'
  end
  object btnAddItem: TButton
    Left = 314
    Top = 414
    Width = 150
    Height = 25
    Anchors = [akLeft, akBottom]
    Caption = 'Add item (mutation)'
    TabOrder = 7
    OnClick = btnAddItemClick
  end
  object btnRenameItem: TButton
    Left = 470
    Top = 414
    Width = 146
    Height = 25
    Anchors = [akLeft, akBottom]
    Caption = 'Rename current item'
    TabOrder = 8
    OnClick = btnRenameItemClick
  end
  object MondayConnection1: TMondayConnection
    Endpoint = 'https://api.monday.com/v2'
    ApiVersion = '2026-10'
    Left = 40
    Top = 24
  end
  object MondayDataSet1: TMondayDataSet
    FieldDefs = <
      item
        Name = 'id'
        Attributes = [faRequired]
        DataType = ftWideString
        Size = 20
      end
      item
        Name = 'name'
        DataType = ftWideString
        Size = 255
      end
      item
        Name = 'project_status'
        DataType = ftWideString
        Size = 255
      end
      item
        Name = 'date'
        DataType = ftDate
      end
      item
        Name = 'priority_1'
        DataType = ftWideString
        Size = 255
      end>
    CachedUpdates = True
    IndexDefs = <>
    OnUpdateError = MondayDataSet1UpdateError
    FetchOptions.AssignedValues = [evMode]
    FetchOptions.Mode = fmAll
    ResourceOptions.AssignedValues = [rvSilentMode]
    ResourceOptions.SilentMode = True
    UpdateOptions.AssignedValues = [uvCheckRequired]
    UpdateOptions.CheckRequired = False
    StoreDefs = True
    Connection = MondayConnection1
    PageSize = 8
    OnFetchProgress = MondayDataSet1FetchProgress
    Columns.Strings = (
      'project_status'
      'date'
      'priority_1')
    Left = 152
    Top = 24
    object MondayDataSet1id: TWideStringField
      FieldName = 'id'
      Required = True
    end
    object MondayDataSet1name: TWideStringField
      DisplayWidth = 30
      FieldName = 'name'
      Size = 255
    end
    object MondayDataSet1project_status: TWideStringField
      DisplayLabel = 'Status'
      FieldName = 'project_status'
      Size = 30
    end
    object MondayDataSet1date: TDateField
      DisplayLabel = 'Due Date'
      FieldName = 'date'
    end
    object MondayDataSet1priority_1: TWideStringField
      DisplayLabel = 'Priority'
      DisplayWidth = 20
      FieldName = 'priority_1'
      Size = 255
    end
  end
  object GraphQLQuery1: TGraphQLQuery
    Connection = MondayConnection1
    FieldDefs = <>
    IndexDefs = <>
    Left = 264
    Top = 24
  end
  object DataSource1: TDataSource
    DataSet = MondayDataSet1
    Left = 368
    Top = 24
  end
end
