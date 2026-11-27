object GenericDemoForm: TGenericDemoForm
  Left = 0
  Top = 0
  Caption = 'TGraphQLConnection + TGraphQLQuery (no monday.com)'
  ClientHeight = 730
  ClientWidth = 704
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  OnCreate = FormCreate
  TextHeight = 15
  object pgcDemo: TPageControl
    Left = 0
    Top = 0
    Width = 704
    Height = 730
    ActivePage = tabCountries
    Align = alClient
    TabOrder = 0
    ExplicitWidth = 702
    ExplicitHeight = 473
    object tabCountries: TTabSheet
      Caption = 'Read: countries API'
      DesignSize = (
        696
        451)
      object lblContinent: TLabel
        Left = 8
        Top = 14
        Width = 56
        Height = 15
        Caption = 'Continent:'
      end
      object lblCountriesApi: TLabel
        Left = 224
        Top = 14
        Width = 206
        Height = 15
        Caption = 'countries.trevorblades.com (read-only)'
      end
      object lblCountriesStatus: TLabel
        Left = 8
        Top = 428
        Width = 170
        Height = 15
        Anchors = [akLeft, akRight, akBottom]
        Caption = 'Pick a continent and press Load.'
      end
      object cmbContinent: TComboBox
        Left = 70
        Top = 10
        Width = 60
        Height = 23
        Style = csDropDownList
        ItemIndex = 3
        TabOrder = 0
        Text = 'EU'
        Items.Strings = (
          'AF'
          'AN'
          'AS'
          'EU'
          'NA'
          'OC'
          'SA')
      end
      object btnLoadCountries: TButton
        Left = 138
        Top = 9
        Width = 75
        Height = 25
        Caption = 'Load'
        TabOrder = 1
        OnClick = btnLoadCountriesClick
      end
      object grdCountries: TDBGrid
        Left = 8
        Top = 44
        Width = 680
        Height = 376
        Anchors = [akLeft, akTop, akRight, akBottom]
        DataSource = dsCountries
        DefaultDrawing = False
        ReadOnly = True
        TabOrder = 2
        TitleFont.Charset = DEFAULT_CHARSET
        TitleFont.Color = clWindowText
        TitleFont.Height = -12
        TitleFont.Name = 'Segoe UI'
        TitleFont.Style = []
        OnDrawColumnCell = GridDrawColumnCell
      end
    end
    object tabPosts: TTabSheet
      Caption = 'Write-back: GraphQLZero (fake API)'
      ImageIndex = 1
      DesignSize = (
        696
        451)
      object lblPostsStatus: TLabel
        Left = 8
        Top = 428
        Width = 326
        Height = 15
        Anchors = [akLeft, akRight, akBottom]
        Caption = 'Press Open, edit a title, use the navigator, then Apply updates.'
      end
      object lblPostsNote: TLabel
        Left = 320
        Top = 14
        Width = 341
        Height = 15
        Anchors = [akTop, akRight]
        Caption = 'GraphQLZero is a fake API: mutations succeed, nothing is stored.'
      end
      object btnOpenPosts: TButton
        Left = 8
        Top = 9
        Width = 75
        Height = 25
        Caption = 'Open'
        TabOrder = 0
        OnClick = btnOpenPostsClick
      end
      object btnApplyPosts: TButton
        Left = 89
        Top = 9
        Width = 100
        Height = 25
        Caption = 'Apply updates'
        TabOrder = 1
        OnClick = btnApplyPostsClick
      end
      object btnShowPostQuery: TButton
        Left = 195
        Top = 9
        Width = 110
        Height = 25
        Caption = 'Show last query'
        TabOrder = 2
        OnClick = btnShowPostQueryClick
      end
      object navPosts: TDBNavigator
        Left = 8
        Top = 44
        Width = 297
        Height = 25
        DataSource = dsPosts
        VisibleButtons = [nbFirst, nbPrior, nbNext, nbLast, nbInsert, nbDelete, nbEdit, nbPost, nbCancel, nbApplyUpdates, nbCancelUpdates]
        TabOrder = 3
      end
      object grdPosts: TDBGrid
        Left = 8
        Top = 81
        Width = 680
        Height = 339
        Anchors = [akLeft, akTop, akRight, akBottom]
        DataSource = dsPosts
        DefaultDrawing = False
        TabOrder = 4
        TitleFont.Charset = DEFAULT_CHARSET
        TitleFont.Color = clWindowText
        TitleFont.Height = -12
        TitleFont.Name = 'Segoe UI'
        TitleFont.Style = []
        OnDrawColumnCell = GridDrawColumnCell
      end
    end
    object tabExplorer: TTabSheet
      Caption = 'Schema explorer'
      ImageIndex = 2
    end
  end
  object connCountries: TGraphQLConnection
    Left = 520
    Top = 8
  end
  object connZero: TGraphQLConnection
    Left = 552
    Top = 8
  end
  object qryCountries: TGraphQLQuery
    FetchOptions.AssignedValues = [evMode]
    FetchOptions.Mode = fmAll
    ResourceOptions.AssignedValues = [rvSilentMode]
    ResourceOptions.SilentMode = True
    UpdateOptions.AssignedValues = [uvCheckRequired, uvAutoCommitUpdates]
    UpdateOptions.CheckRequired = False
    UpdateOptions.AutoCommitUpdates = True
    Left = 592
    Top = 8
  end
  object dsCountries: TDataSource
    DataSet = qryCountries
    Left = 624
    Top = 8
  end
  object qryPosts: TGraphQLQuery
    OnUpdateError = qryPostsUpdateError
    FetchOptions.AssignedValues = [evMode]
    FetchOptions.Mode = fmAll
    ResourceOptions.AssignedValues = [rvSilentMode]
    ResourceOptions.SilentMode = True
    UpdateOptions.AssignedValues = [uvCheckRequired, uvAutoCommitUpdates]
    UpdateOptions.CheckRequired = False
    UpdateOptions.AutoCommitUpdates = True
    Left = 656
    Top = 8
  end
  object dsPosts: TDataSource
    DataSet = qryPosts
    Left = 688
    Top = 8
  end
end
