{*
 * GraphQL.Design.QueryDialog
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * The dialog behind the design-time editor of TGraphQLQuery.Query: the schema explorer frame
 * (GraphQL.Vcl.SchemaExplorer) in a form with "Use this query", "Edit as text..." and Cancel.
 * Plain VCL, no IDE units, so it can be tried in an ordinary program; the property editor that
 * opens it, and the IDE theming, are in GraphQL.Design.Registration.
 *}

unit GraphQL.Design.QueryDialog;

interface

uses
  Winapi.Windows, System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls,
  GraphQL.Core.Connection, GraphQL.Core.Query, GraphQL.Vcl.SchemaExplorer;

type
  TGraphQLQueryDialogResult = (qdCancel, qdUse, qdEditText);

  TGraphQLQueryDialog = class(TForm)
  private
    FFrame:   TSchemaExplorerFrame;
    FUse:     TButton;
    FText:    TButton;
    FCancel:  TButton;
    FWantsText: Boolean;
    procedure TextClick(Sender: TObject);
    procedure DialogCloseQuery(Sender: TObject; var CanClose: Boolean);
  public
    // The frame works against AConnection (the one of the query being edited)
    constructor CreateDialog(AOwner: TComponent; AConnection: TGraphQLConnection);
    // Writes what was built into AQuery: Query, ItemsPath, CursorPath, TotalCountPath and the
    // variables (the typed values, or the skeleton)
    procedure ApplyTo(AQuery: TGraphQLQuery);
    property  Frame: TSchemaExplorerFrame read FFrame;
    property  WantsText: Boolean read FWantsText;
  end;

// Scales a form that was built in code at 96 DPI to the DPI of the monitor the IDE is on.
// Call it once, after all controls exist and before the form is shown.
procedure ScaleFormToActiveMonitor(AForm: TCustomForm);

// Shows the dialog modally. qdUse: AQuery has been filled in. qdEditText: the user wants the
// plain text editor instead. AOnCreated lets the caller theme the form before it is shown.
function ShowGraphQLQueryDialog(AConnection: TGraphQLConnection; AQuery: TGraphQLQuery;
  AOnCreated: TProc<TForm> = nil): TGraphQLQueryDialogResult;

implementation

uses
  Vcl.Dialogs, GraphQL.Core.QueryGenerator;

{ TGraphQLQueryDialog }

constructor TGraphQLQueryDialog.CreateDialog(AOwner: TComponent; AConnection: TGraphQLConnection);
var
  LPanel: TPanel;
begin
  inherited CreateNew(AOwner);
  Caption      := 'GraphQL query builder';
  Position     := poScreenCenter;
  BorderStyle  := bsSizeable;
  ClientWidth  := 720;
  ClientHeight := 690;
  Font.Name    := 'Segoe UI';
  Font.Size    := 9;
  OnCloseQuery := DialogCloseQuery;

  LPanel := TPanel.Create(Self);
  LPanel.Parent     := Self;
  LPanel.Align      := alBottom;
  LPanel.Height     := 44;
  LPanel.BevelOuter := bvNone;

  FCancel := TButton.Create(Self);
  FCancel.Parent      := LPanel;
  FCancel.Caption     := 'Cancel';
  FCancel.Cancel      := True;
  FCancel.ModalResult := mrCancel;
  FCancel.SetBounds(LPanel.Width - 98, 10, 88, 26);
  FCancel.Anchors     := [akTop, akRight];

  FUse := TButton.Create(Self);
  FUse.Parent      := LPanel;
  FUse.Caption     := 'Use this query';
  FUse.Default     := True;
  FUse.ModalResult := mrOk;
  FUse.SetBounds(LPanel.Width - 98 - 8 - 120, 10, 120, 26);
  FUse.Anchors     := [akTop, akRight];

  FText := TButton.Create(Self);
  FText.Parent  := LPanel;
  FText.Caption := 'Edit as text...';
  FText.SetBounds(10, 10, 110, 26);
  FText.OnClick := TextClick;

  FFrame := TSchemaExplorerFrame.Create(Self);
  FFrame.Name   := '';
  FFrame.Parent := Self;
  FFrame.Align  := alClient;
  FFrame.UseConnection(AConnection);

  ScaleFormToActiveMonitor(Self);   // everything above is laid out for 96 DPI
end;

procedure ScaleFormToActiveMonitor(AForm: TCustomForm);
var
  LHandle:  HWND;
  LMonitor: TMonitor;
begin
  // The IDE runs per-monitor DPI aware, but a form built in code does not scale itself to the
  // monitor it opens on, and a frame loaded from a DFM reports the monitor's DPI while its
  // controls still sit at their 96 DPI positions - so text and layout end up out of step. Scale
  // the whole form (sizes and fonts, frame included) from 96 DPI to the active monitor's.
  LHandle := GetActiveWindow;
  if LHandle <> 0 then
    LMonitor := Screen.MonitorFromWindow(LHandle, mdNearest)
  else
    LMonitor := Screen.PrimaryMonitor;
  if (LMonitor <> nil) and (LMonitor.PixelsPerInch > 96) then
    AForm.ScaleBy(LMonitor.PixelsPerInch, 96);
end;

procedure TGraphQLQueryDialog.TextClick(Sender: TObject);
begin
  FWantsText  := True;
  ModalResult := mrCancel;
end;

procedure TGraphQLQueryDialog.DialogCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if (ModalResult = mrOk) and not FFrame.HasGenerated then
  begin
    ShowMessage('Load the schema and tick at least one field first, or press Cancel.');
    CanClose := False;
  end;
end;

procedure TGraphQLQueryDialog.ApplyTo(AQuery: TGraphQLQuery);
begin
  TGraphQLQueryGenerator.Apply(FFrame.Generated, AQuery);
  AQuery.ItemsPath      := FFrame.ItemsPath;        // the boxes may hold the user's own paths
  AQuery.CursorPath     := FFrame.CursorPath;
  AQuery.TotalCountPath := FFrame.TotalCountPath;
  if FFrame.VariablesText <> '' then
    AQuery.QueryVariables.Text := FFrame.VariablesText;
end;

function ShowGraphQLQueryDialog(AConnection: TGraphQLConnection; AQuery: TGraphQLQuery;
  AOnCreated: TProc<TForm>): TGraphQLQueryDialogResult;
var
  LDialog: TGraphQLQueryDialog;
begin
  Result  := qdCancel;
  LDialog := TGraphQLQueryDialog.CreateDialog(nil, AConnection);
  try
    if Assigned(AOnCreated) then
      AOnCreated(LDialog);
    if LDialog.ShowModal = mrOk then
    begin
      LDialog.ApplyTo(AQuery);
      Result := qdUse;
    end
    else if LDialog.WantsText then
      Result := qdEditText;
  finally
    LDialog.Free;
  end;
end;

end.