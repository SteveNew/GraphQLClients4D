object SchemaExplorerFrame: TSchemaExplorerFrame
  Left = 0
  Top = 0
  Width = 696
  Height = 540
  TabOrder = 0
  object lblRunStatus: TLabel
    AlignWithMargins = True
    Left = 8
    Top = 520
    Width = 680
    Height = 15
    Margins.Left = 8
    Margins.Right = 8
    Margins.Bottom = 5
    Align = alBottom
    Caption = 'Double-click or press Space on a field to tick it.'
  end
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 696
    Height = 422
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblEndpoint: TLabel
      Left = 8
      Top = 14
      Width = 52
      Height = 15
      Caption = 'Endpoint:'
    end
    object lblSchemaStatus: TLabel
      Left = 520
      Top = 14
      Width = 168
      Height = 15
      Caption = 'Load the schema, then tick fields.'
    end
    object lblArgs: TLabel
      Left = 286
      Top = 74
      Width = 396
      Height = 15
      Caption = 'Arguments of the selected field (Name=Value, $name = a variable):'
    end
    object lblQuery: TLabel
      Left = 286
      Top = 154
      Width = 101
      Height = 15
      Caption = 'Generated GraphQL:'
    end
    object lblVars: TLabel
      Left = 286
      Top = 292
      Width = 100
      Height = 15
      Caption = 'Variables (JSON):'
    end
    object lblItemsPath: TLabel
      Left = 118
      Top = 396
      Width = 56
      Height = 15
      Caption = 'ItemsPath:'
    end
    object lblCursorPath: TLabel
      Left = 306
      Top = 396
      Width = 38
      Height = 15
      Caption = 'Cursor:'
    end
    object lblTotalPath: TLabel
      Left = 436
      Top = 396
      Width = 30
      Height = 15
      Caption = 'Total:'
    end
    object cmbEndpoint: TComboBox
      Left = 66
      Top = 10
      Width = 336
      Height = 23
      TabOrder = 0
      Text = 'https://countries.trevorblades.com/'
      Items.Strings = (
        'https://countries.trevorblades.com/'
        'https://graphqlzero.almansi.me/api'
        'https://api.monday.com/v2')
    end
    object btnLoadSchema: TButton
      Left = 408
      Top = 9
      Width = 100
      Height = 25
      Caption = 'Load schema'
      TabOrder = 1
      OnClick = btnLoadSchemaClick
    end
    object lblHeader: TLabel
      Left = 8
      Top = 44
      Width = 44
      Height = 15
      Caption = 'Header:'
    end
    object lblHeaderHint: TLabel
      Left = 410
      Top = 44
      Width = 270
      Height = 15
      Caption = 'sent with every request; kept in memory only'
    end
    object edtHeaderName: TEdit
      Left = 66
      Top = 40
      Width = 120
      Height = 23
      TabOrder = 11
      Text = 'Authorization'
    end
    object edtHeaderValue: TEdit
      Left = 194
      Top = 40
      Width = 208
      Height = 23
      PasswordChar = '*'
      TabOrder = 12
      TextHint = 'token or value (optional)'
    end
    object tvSchema: TTreeView
      Left = 8
      Top = 74
      Width = 270
      Height = 308
      HideSelection = False
      Indent = 19
      ReadOnly = True
      TabOrder = 2
      OnChange = tvSchemaChange
      OnDblClick = tvSchemaDblClick
      OnExpanding = tvSchemaExpanding
      OnKeyDown = tvSchemaKeyDown
    end
    object memArgs: TMemo
      Left = 286
      Top = 92
      Width = 402
      Height = 56
      TabOrder = 3
      OnChange = memArgsChange
    end
    object memQuery: TMemo
      Left = 286
      Top = 172
      Width = 402
      Height = 114
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 4
    end
    object memVars: TMemo
      Left = 286
      Top = 310
      Width = 402
      Height = 72
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      TabOrder = 5
    end
    object btnRun: TButton
      Left = 8
      Top = 390
      Width = 100
      Height = 25
      Caption = 'Run'
      TabOrder = 6
      OnClick = btnRunClick
    end
    object edtItemsPath: TEdit
      Left = 176
      Top = 392
      Width = 124
      Height = 23
      TabOrder = 7
      OnChange = edtPathChange
    end
    object edtCursorPath: TEdit
      Left = 346
      Top = 392
      Width = 82
      Height = 23
      TabOrder = 8
      OnChange = edtPathChange
    end
    object edtTotalPath: TEdit
      Left = 470
      Top = 392
      Width = 90
      Height = 23
      TabOrder = 9
      OnChange = edtPathChange
    end
    object btnSuggestPaths: TButton
      Left = 568
      Top = 390
      Width = 120
      Height = 25
      Caption = 'Suggested paths'
      TabOrder = 10
      OnClick = btnSuggestPathsClick
    end
  end
  object pgcResult: TPageControl
    AlignWithMargins = True
    Left = 8
    Top = 395
    Width = 680
    Height = 122
    Margins.Left = 8
    Margins.Right = 8
    ActivePage = tsRows
    Align = alClient
    TabOrder = 1
    object tsRows: TTabSheet
      Caption = 'Rows'
      object grdExplorer: TDBGrid
        Left = 0
        Top = 0
        Width = 672
        Height = 92
        Align = alClient
        DataSource = dsExplorer
        DefaultDrawing = False
        ReadOnly = True
        TabOrder = 0
        TitleFont.Charset = DEFAULT_CHARSET
        TitleFont.Color = clWindowText
        TitleFont.Height = -12
        TitleFont.Name = 'Segoe UI'
        TitleFont.Style = []
        OnDrawColumnCell = grdExplorerDrawColumnCell
      end
    end
    object tsJson: TTabSheet
      Caption = 'Full response'
      ImageIndex = 1
      object memResult: TMemo
        Left = 0
        Top = 0
        Width = 672
        Height = 92
        Align = alClient
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -12
        Font.Name = 'Consolas'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 0
        WordWrap = False
      end
    end
  end
  object connExplorer: TGraphQLConnection
    Left = 440
    Top = 400
  end
  object qryExplorer: TGraphQLQuery
    Left = 472
    Top = 400
  end
  object dsExplorer: TDataSource
    DataSet = qryExplorer
    Left = 504
    Top = 400
  end
end