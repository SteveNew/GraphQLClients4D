{*
 * GraphQL.Design.Registration
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * Design-time registration of TGraphQLConnection, TGraphQLQuery, TMondayConnection and TMondayDataSet
 * on the GraphQLClients4D palette.
 *}

unit GraphQL.Design.Registration;

interface

uses
  System.Classes, Vcl.Controls;

procedure Register;

implementation

uses
  Winapi.Windows, Winapi.Dwmapi, Vcl.Graphics, Vcl.Themes,
  System.SysUtils, System.TypInfo, System.Generics.Collections,
  Vcl.Forms, Vcl.StdCtrls, Vcl.CheckLst, Vcl.ExtCtrls, Vcl.Dialogs,
  DesignIntf, DesignEditors, StrEdit, DBReg, ToolsAPI,
  GraphQL.Core.Connection,
  GraphQL.Core.Query,
  GraphQL.Design.QueryDialog,
  GraphQL.Monday.Connection,
  GraphQL.Monday.DataSet,
  GraphQL.Monday.Schema;

type
  TMondayBoardIdPropertyEditor = class(TInt64Property)
  private
    function FindBoards: TArray<TMondayBoardInfo>;
  public
    function GetAttributes: TPropertyAttributes; override;
    function GetValue: string; override;
    procedure GetValues(Proc: TGetStrProc); override;
    procedure SetValue(const AValue: string); override;
  end;

  TMondayColumnIdPropertyEditor = class(TStringProperty)
  private
    function FindDataSet: TMondayDataSet;
  public
    function GetAttributes: TPropertyAttributes; override;
    procedure GetValues(Proc: TGetStrProc); override;
    procedure SetValue(const Value: string); override;
  end;

  // Offers the board's status labels for FilterRules[n].CompareValue when the rule's
  // ColumnId is a status column. Free text stays possible (multi-value is comma-delimited).
  TMondayCompareValuePropertyEditor = class(TStringProperty)
  public
    function GetAttributes: TPropertyAttributes; override;
    procedure GetValues(Proc: TGetStrProc); override;
  end;

  // Keeps the standard dataset verbs (Fields Editor...) and adds one that fills
  // FieldDefs from the board schema, so "Add all fields" in the Fields Editor works
  // without opening the dataset.
  TMondayDataSetEditor = class(TDataSetEditor)
  public
    function  GetVerbCount: Integer; override;
    function  GetVerb(Index: Integer): string; override;
    procedure ExecuteVerb(Index: Integer); override;
  end;

  // Own class so the IDE theming service can be told about it (RegisterFormClass).
  TColumnsDialogForm = class(TForm)
  protected
    procedure DoShow; override;
  end;

  // Opens the schema-aware query builder for TGraphQLQuery.Query. Without a Connection there is
  // no schema to read, so it falls back to the standard text editor ("Edit as text..." in the
  // dialog does the same).
  TGraphQLQueryPropertyEditor = class(TStringListProperty)
  public
    procedure Edit; override;
  end;

  // Gives a code-built dialog the IDE theme's title bar when it is shown
  TDialogThemeHook = class
  public
    procedure FormShow(Sender: TObject);
  end;

  TColumnsDialogHelper = class
  public
    List: TCheckListBox;
    procedure ClearAll(Sender: TObject);
  end;

  // Checklist editor for TMondayDataSet.Columns. Falls back to the standard string-list
  // editor when the connection is not connected or no board is selected.
  TMondayColumnsPropertyEditor = class(TStringListProperty)
  public
    procedure Edit; override;
  end;

{ Column chooser dialog }

procedure TColumnsDialogHelper.ClearAll(Sender: TObject);
var
  I: Integer;
begin
  for I := 0 to List.Items.Count - 1 do
    List.Checked[I] := False;
end;

// The VCL style does not reach the non-client area of a form built in code, so the
// title bar is themed through DWM instead: dark mode follows the IDE style's window
// colour, and on Windows 11 the caption colours are set to the style's face/text colours.
// Every call is best effort: older Windows versions simply ignore the attributes.
procedure ApplyTitleBarTheme(AForm: TCustomForm);
const
  DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
  DWMWA_CAPTION_COLOR           = 35;
  DWMWA_TEXT_COLOR              = 36;
var
  LTheming: IOTAIDEThemingServices;
  LStyle:   TCustomStyleServices;
  LBack:    TColorRef;
  LText:    TColorRef;
  LDark:    Integer;
begin
  if not Supports(BorlandIDEServices, IOTAIDEThemingServices, LTheming) then Exit;
  if not LTheming.IDEThemingEnabled then Exit;
  LStyle := LTheming.StyleServices;
  if LStyle = nil then Exit;

  LBack := ColorToRGB(LStyle.GetSystemColor(clBtnFace));
  LText := ColorToRGB(LStyle.GetSystemColor(clWindowText));
  // Perceived brightness of the window colour decides light or dark title bar.
  if (GetRValue(LBack) * 299 + GetGValue(LBack) * 587 + GetBValue(LBack) * 114) div 1000 < 128 then
    LDark := 1
  else
    LDark := 0;

  DwmSetWindowAttribute(AForm.Handle, DWMWA_USE_IMMERSIVE_DARK_MODE, @LDark, SizeOf(LDark));
  DwmSetWindowAttribute(AForm.Handle, DWMWA_CAPTION_COLOR, @LBack, SizeOf(LBack));
  DwmSetWindowAttribute(AForm.Handle, DWMWA_TEXT_COLOR, @LText, SizeOf(LText));
end;

procedure TColumnsDialogForm.DoShow;
begin
  ApplyTitleBarTheme(Self);
  inherited;
end;

// Dialogs built in code are not themed automatically: hand the form to the IDE's theming
// service so it follows the active IDE theme (light/dark). A no-op when theming is off or
// the service is unavailable.
procedure ApplyIDETheme(AForm: TCustomForm);
var
  LTheming: IOTAIDEThemingServices;
begin
  if Supports(BorlandIDEServices, IOTAIDEThemingServices, LTheming) and
     LTheming.IDEThemingEnabled then
  begin
    // The IDE's own designers register the class and apply the theme on every instance;
    // registering only once leaves later dialogs on the theme that was active back then.
    LTheming.RegisterFormClass(TCustomFormClass(AForm.ClassType));
    LTheming.ApplyTheme(AForm);
  end;
end;

// Shows a checklist of the board's columns (Title (id) - type). Returns True on OK;
// ASelected then holds the checked column ids in board order. Entries of ACurrent may be
// ids or titles. id and name are always part of the dataset, so they are not listed.
function ChooseColumns(const ACols: TArray<TMondayColumnDef>; ACurrent: TStrings;
  ASelected: TStrings): Boolean;
var
  LForm:   TForm;
  LInfo:   TLabel;
  LList:   TCheckListBox;
  LPanel:  TPanel;
  LOk, LCancel, LClear: TButton;
  LHelper: TColumnsDialogHelper;
  LIds:    TStringList;
  LCol:    TMondayColumnDef;
  LResolved: TStringList;
  LAmbiguous: Boolean;
  LId:     string;
  I:       Integer;
begin
  LForm     := TColumnsDialogForm.CreateNew(nil);
  LHelper   := TColumnsDialogHelper.Create;
  LIds      := TStringList.Create;
  LResolved := TStringList.Create;
  try
    LResolved.CaseSensitive := False;
    for I := 0 to ACurrent.Count - 1 do
    begin
      LId := TMondayBoardSchema.ResolveColumnId(ACols, ACurrent[I], LAmbiguous);
      if LId <> '' then
        LResolved.Add(LId);
    end;

    LForm.Caption     := 'Select columns';
    LForm.BorderStyle := bsSizeable;
    LForm.Position    := poScreenCenter;
    LForm.ClientWidth  := 480;
    LForm.ClientHeight := 400;
    LForm.Font.Name   := 'Segoe UI';
    LForm.Font.Size   := 9;

    LInfo := TLabel.Create(LForm);
    LInfo.Parent      := LForm;
    LInfo.Align       := alTop;
    LInfo.WordWrap    := True;
    LInfo.AlignWithMargins := True;
    LInfo.Caption     := 'Check the columns to include. The id and name fields are always ' +
                         'included. Leave everything unchecked to include all columns.';

    LPanel := TPanel.Create(LForm);
    LPanel.Parent     := LForm;
    LPanel.Align      := alBottom;
    LPanel.Height     := 44;
    LPanel.BevelOuter := bvNone;

    LCancel := TButton.Create(LForm);
    LCancel.Parent      := LPanel;
    LCancel.Caption     := 'Cancel';
    LCancel.ModalResult := mrCancel;
    LCancel.Cancel      := True;
    LCancel.SetBounds(LPanel.Width - 90, 10, 80, 26);
    LCancel.Anchors     := [akRight, akBottom];

    LOk := TButton.Create(LForm);
    LOk.Parent      := LPanel;
    LOk.Caption     := 'OK';
    LOk.ModalResult := mrOk;
    LOk.Default     := True;
    LOk.SetBounds(LPanel.Width - 176, 10, 80, 26);
    LOk.Anchors     := [akRight, akBottom];

    LList := TCheckListBox.Create(LForm);
    LList.Parent := LForm;
    LList.Align  := alClient;
    LList.AlignWithMargins := True;

    LClear := TButton.Create(LForm);
    LClear.Parent  := LPanel;
    LClear.Caption := 'Clear all';
    LClear.SetBounds(10, 10, 80, 26);
    LHelper.List   := LList;
    LClear.OnClick := LHelper.ClearAll;

    for LCol in ACols do
    begin
      if LCol.Id = 'name' then Continue;
      LIds.Add(LCol.Id);
      LList.Items.Add(Format('%s (%s)  ' + #$B7 + '  %s', [LCol.Title, LCol.Id, LCol.ColumnType]));
      LList.Checked[LList.Items.Count - 1] := LResolved.IndexOf(LCol.Id) >= 0;
    end;

    ScaleFormToActiveMonitor(LForm);   // built in code at 96 DPI
    ApplyIDETheme(LForm);
    Result := LForm.ShowModal = mrOk;
    if Result then
    begin
      ASelected.Clear;
      for I := 0 to LList.Items.Count - 1 do
        if LList.Checked[I] then
          ASelected.Add(LIds[I]);
    end;
  finally
    LResolved.Free;
    LIds.Free;
    LHelper.Free;
    LForm.Free;
  end;
end;

{ TMondayColumnsPropertyEditor }

procedure TMondayColumnsPropertyEditor.Edit;
var
  LDataSet:  TMondayDataSet;
  LCols:     TArray<TMondayColumnDef>;
  LSelected: TStringList;
begin
  LCols := [];
  if GetComponent(0) is TMondayDataSet then
  begin
    LDataSet := TMondayDataSet(GetComponent(0));
    if (LDataSet.Connection <> nil) and LDataSet.Connection.Connected and
       (LDataSet.BoardId <> 0) and (LDataSet.Schema <> nil) then
    try
      LCols := LDataSet.Schema.GetColumns(LDataSet.BoardId);
    except
      on E: Exception do
        ShowMessage('Could not read the board''s columns: ' + E.Message);
    end;

    if Length(LCols) > 0 then
    begin
      LSelected := TStringList.Create;
      try
        if ChooseColumns(LCols, LDataSet.Columns, LSelected) then
        begin
          LDataSet.Columns.Assign(LSelected);
          Modified;
        end;
      finally
        LSelected.Free;
      end;
      Exit;
    end;
  end;
  inherited Edit;   // not connected / no board: plain text list
end;

{ TMondayBoardIdPropertyEditor }

function TMondayBoardIdPropertyEditor.FindBoards: TArray<TMondayBoardInfo>;
var
  LDataSet: TMondayDataSet;
begin
  Result := [];
  if GetComponent(0) is TMondayDataSet then
  begin
    LDataSet := TMondayDataSet(GetComponent(0));
    if (LDataSet.Connection <> nil) and LDataSet.Connection.Connected then
      Result := LDataSet.Connection.Boards;
  end;
end;

function TMondayBoardIdPropertyEditor.GetAttributes: TPropertyAttributes;
begin
  Result := inherited GetAttributes + [paValueList];
end;

function TMondayBoardIdPropertyEditor.GetValue: string;
var
  LId:    Int64;
  LBoard: TMondayBoardInfo;
begin
  LId := GetInt64Value;
  for LBoard in FindBoards do
    if LBoard.Id = LId then
      Exit(LBoard.Name + ' (' + IntToStr(LId) + ')');
  Result := IntToStr(LId);
end;

procedure TMondayBoardIdPropertyEditor.GetValues(Proc: TGetStrProc);
var
  LBoard: TMondayBoardInfo;
begin
  for LBoard in FindBoards do
    Proc(LBoard.Name + ' (' + IntToStr(LBoard.Id) + ')');
end;

procedure TMondayBoardIdPropertyEditor.SetValue(const AValue: string);
var
  LId:       Int64;
  LParenPos: Integer;
  LIdStr:    string;
  LBoard:    TMondayBoardInfo;
begin
  if TryStrToInt64(AValue, LId) then
  begin
    SetInt64Value(LId);
    Exit;
  end;
  // "Board Name (ID)" format produced by GetValues
  LParenPos := AValue.LastIndexOf('(');
  if LParenPos >= 0 then
  begin
    LIdStr := AValue.Substring(LParenPos + 1).TrimRight([')']);
    if TryStrToInt64(LIdStr.Trim, LId) then
    begin
      SetInt64Value(LId);
      Exit;
    end;
  end;
  // Fall back: match by board name
  for LBoard in FindBoards do
    if SameText(LBoard.Name, AValue) then
    begin
      SetInt64Value(LBoard.Id);
      Exit;
    end;
end;

{ TMondayColumnIdPropertyEditor }

function TMondayColumnIdPropertyEditor.FindDataSet: TMondayDataSet;
var
  LRule:  TMondayFilterRule;
  LRules: TMondayFilterRules;
begin
  Result := nil;
  if not (GetComponent(0) is TMondayFilterRule) then Exit;
  LRule  := TMondayFilterRule(GetComponent(0));
  if not (LRule.Collection is TMondayFilterRules) then Exit;
  LRules := TMondayFilterRules(LRule.Collection);
  if LRules.Owner is TMondayDataSet then
    Result := TMondayDataSet(LRules.Owner);
end;

function TMondayColumnIdPropertyEditor.GetAttributes: TPropertyAttributes;
begin
  Result := inherited GetAttributes + [paValueList];
end;

procedure TMondayColumnIdPropertyEditor.GetValues(Proc: TGetStrProc);
var
  LDataSet: TMondayDataSet;
  LCols:    TArray<TMondayColumnDef>;
  LCol:     TMondayColumnDef;
begin
  LDataSet := FindDataSet;
  if (LDataSet = nil) or (LDataSet.Connection = nil) or
     (not LDataSet.Connection.Connected) or (LDataSet.BoardId = 0) then
    Exit;
  LCols := LDataSet.Schema.GetColumns(LDataSet.BoardId);
  for LCol in LCols do
    Proc(LCol.Title + ' (' + LCol.Id + ')');
end;

procedure TMondayColumnIdPropertyEditor.SetValue(const Value: string);
var
  LParenPos: Integer;
  LId:       string;
begin
  LParenPos := Value.LastIndexOf('(');
  if (LParenPos >= 0) and Value.EndsWith(')') then
    LId := Value.Substring(LParenPos + 1, Value.Length - LParenPos - 2)
  else
    LId := Value;
  inherited SetValue(LId);
end;

{ TMondayDataSetEditor }

function TMondayDataSetEditor.GetVerbCount: Integer;
begin
  Result := inherited GetVerbCount + 1;
end;

function TMondayDataSetEditor.GetVerb(Index: Integer): string;
begin
  if Index = inherited GetVerbCount then
    Result := 'Load fields from board'
  else
    Result := inherited GetVerb(Index);
end;

procedure TMondayDataSetEditor.ExecuteVerb(Index: Integer);
var
  LDataSet: TMondayDataSet;
begin
  if Index <> inherited GetVerbCount then
  begin
    inherited ExecuteVerb(Index);
    Exit;
  end;
  LDataSet := Component as TMondayDataSet;
  if (LDataSet.Connection = nil) or (not LDataSet.Connection.Connected) or
     (LDataSet.BoardId = 0) then
  begin
    ShowMessage('Assign a connected Connection and a BoardId first.');
    Exit;
  end;
  LDataSet.LoadFieldDefs;
  Designer.Modified;
  ShowMessage(Format('%d field definitions loaded. Open the Fields Editor and choose ' +
    '"Add all fields" to create persistent fields.', [LDataSet.FieldDefs.Count]));
end;

{ TDialogThemeHook }

procedure TDialogThemeHook.FormShow(Sender: TObject);
begin
  ApplyTitleBarTheme(Sender as TCustomForm);
end;

{ TGraphQLQueryPropertyEditor }

procedure TGraphQLQueryPropertyEditor.Edit;
var
  LQuery:  TGraphQLQuery;
  LHook:   TDialogThemeHook;
  LResult: TGraphQLQueryDialogResult;
begin
  if not (GetComponent(0) is TGraphQLQuery) then
  begin
    inherited Edit;
    Exit;
  end;
  LQuery := TGraphQLQuery(GetComponent(0));
  if LQuery.Connection = nil then
  begin
    ShowMessage('Assign a Connection first: the query builder reads the schema through it.' +
      sLineBreak + 'The text editor opens instead.');
    inherited Edit;
    Exit;
  end;

  LHook := TDialogThemeHook.Create;
  try
    LResult := ShowGraphQLQueryDialog(LQuery.Connection, LQuery,
      procedure(AForm: TForm)
      begin
        ApplyIDETheme(AForm);
        AForm.OnShow := LHook.FormShow;
      end);
  finally
    LHook.Free;
  end;

  case LResult of
    qdUse:      Modified;          // Query, paths and variables were written into the component
    qdEditText: inherited Edit;
  end;
end;

{ TMondayCompareValuePropertyEditor }

function TMondayCompareValuePropertyEditor.GetAttributes: TPropertyAttributes;
begin
  Result := inherited GetAttributes + [paValueList];
end;

procedure TMondayCompareValuePropertyEditor.GetValues(Proc: TGetStrProc);
var
  LRule:    TMondayFilterRule;
  LDataSet: TMondayDataSet;
  LLabels:  TDictionary<string, string>;
  LLabel:   string;
  LSorted:  TArray<string>;
begin
  if not (GetComponent(0) is TMondayFilterRule) then Exit;
  LRule := TMondayFilterRule(GetComponent(0));
  if not (LRule.Collection is TMondayFilterRules) then Exit;
  if not (TMondayFilterRules(LRule.Collection).Owner is TMondayDataSet) then Exit;
  LDataSet := TMondayDataSet(TMondayFilterRules(LRule.Collection).Owner);
  if (LDataSet.Connection = nil) or (not LDataSet.Connection.Connected) or
     (LDataSet.BoardId = 0) or (LRule.ColumnId = '') then
    Exit;
  LLabels := LDataSet.Schema.GetStatusLabels(LDataSet.BoardId, LRule.ColumnId);
  if LLabels = nil then Exit;   // not a status column
  LSorted := LLabels.Keys.ToArray;
  TArray.Sort<string>(LSorted);
  for LLabel in LSorted do
    if LLabel <> '' then
      Proc(LLabel);
end;

procedure Register;
begin
  RegisterComponents('GraphQLClients4D',
    [TGraphQLConnection, TGraphQLQuery, TMondayConnection, TMondayDataSet]);
  RegisterComponentEditor(TMondayDataSet, TMondayDataSetEditor);
  RegisterPropertyEditor(TypeInfo(Int64), TMondayDataSet, 'BoardId',
    TMondayBoardIdPropertyEditor);
  RegisterPropertyEditor(TypeInfo(String), TMondayFilterRule, 'ColumnId',
    TMondayColumnIdPropertyEditor);
  RegisterPropertyEditor(TypeInfo(String), TMondayFilterRule, 'CompareValue',
    TMondayCompareValuePropertyEditor);
  RegisterPropertyEditor(TypeInfo(TStrings), TGraphQLQuery, 'Query',
    TGraphQLQueryPropertyEditor);
  RegisterPropertyEditor(TypeInfo(TStrings), TMondayDataSet, 'Columns',
    TMondayColumnsPropertyEditor);
end;

end.
