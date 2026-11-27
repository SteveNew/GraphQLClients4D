{*
 * GraphQL.Vcl.SchemaExplorer
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * VCL frame: explore any GraphQL API's schema and generate a query from it. The Generic example
 * shows it as a tab; the design-time editor for TGraphQLQuery.Query hosts it in a dialog.
 *
 *   1. Load schema   - TGraphQLIntrospection reads the types, fields and arguments.
 *   2. Tick fields   - double-click or Space; the arguments of the selected field go in the
 *                      Arguments box ($name makes a GraphQL variable).
 *   3. Run           - TGraphQLQueryGenerator writes the checked GraphQL text and suggests the
 *                      paths (ItemsPath ...); Run opens a TGraphQLQuery with them into the grid.
 *                      Edit the paths to try another one; with an empty ItemsPath (or for a
 *                      mutation) Run shows the whole response on the "Full response" tab, which is
 *                      also how you find the right path.
 *
 * The schema, the ticking and the step to a query are in the library (GraphQL.Core.Introspection,
 * GraphQL.Core.SelectionTree, GraphQL.Core.QueryGenerator); this unit only shows them in a
 * TTreeView.
 *}

unit GraphQL.Vcl.SchemaExplorer;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.JSON,
  Vcl.Controls, Vcl.Forms, Vcl.StdCtrls, Vcl.ComCtrls, Vcl.ExtCtrls, Vcl.Grids, Vcl.DBGrids,
  Data.DB,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param, FireDAC.Stan.Error,
  FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf, FireDAC.Comp.DataSet,
  FireDAC.Comp.Client,
  GraphQL.Core.Connection, GraphQL.Core.Query, GraphQL.Core.Response,
  GraphQL.Core.Introspection, GraphQL.Core.QueryGenerator, GraphQL.Core.SelectionTree;

type
  TSchemaExplorerFrame = class(TFrame)
    pnlTop: TPanel;
    lblEndpoint: TLabel;
    cmbEndpoint: TComboBox;
    lblHeader: TLabel;
    edtHeaderName: TEdit;
    edtHeaderValue: TEdit;
    lblHeaderHint: TLabel;
    btnLoadSchema: TButton;
    lblSchemaStatus: TLabel;
    tvSchema: TTreeView;
    lblArgs: TLabel;
    memArgs: TMemo;
    lblQuery: TLabel;
    memQuery: TMemo;
    lblVars: TLabel;
    memVars: TMemo;
    btnRun: TButton;
    lblItemsPath: TLabel;
    edtItemsPath: TEdit;
    lblCursorPath: TLabel;
    edtCursorPath: TEdit;
    lblTotalPath: TLabel;
    edtTotalPath: TEdit;
    btnSuggestPaths: TButton;
    pgcResult: TPageControl;
    tsRows: TTabSheet;
    grdExplorer: TDBGrid;
    tsJson: TTabSheet;
    memResult: TMemo;
    lblRunStatus: TLabel;
    connExplorer: TGraphQLConnection;
    qryExplorer: TGraphQLQuery;
    dsExplorer: TDataSource;
    procedure btnLoadSchemaClick(Sender: TObject);
    procedure btnRunClick(Sender: TObject);
    procedure tvSchemaChange(Sender: TObject; Node: TTreeNode);
    procedure tvSchemaDblClick(Sender: TObject);
    procedure tvSchemaExpanding(Sender: TObject; Node: TTreeNode; var AllowExpansion: Boolean);
    procedure tvSchemaKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure memArgsChange(Sender: TObject);
    procedure edtPathChange(Sender: TObject);
    procedure btnSuggestPathsClick(Sender: TObject);
    procedure grdExplorerDrawColumnCell(Sender: TObject; const Rect: TRect;
      DataCol: Integer; Column: TColumn; State: TGridDrawState);
  private
    FSchema:        TGraphQLIntrospection;
    FTree:          TGraphQLSelectionTree;   // the model behind tvSchema
    FGenerated:     TGraphQLGeneratedQuery;
    FHasGenerated:  Boolean;
    FGeneratedKind: TGraphQLRootKind;
    FLastSkeleton:  string;
    FUpdating:      Boolean;
    FPathsEdited:   Boolean;   // the user changed a path; do not overwrite it with suggestions
    FExternal:      TGraphQLConnection;   // set by UseConnection; nil = use the endpoint box
    function  ActiveConnection: TGraphQLConnection;
    function  GetItemsPath: string;
    function  GetCursorPath: string;
    function  GetTotalPath: string;
    function  GetVariablesText: string;
    function  ModelOf(ANode: TTreeNode): TGraphQLTreeNode;
    function  AddTreeNode(AParent: TTreeNode; AModel: TGraphQLTreeNode): TTreeNode;
    procedure PopulateTree;
    procedure ToggleNode(ANode: TTreeNode);
    procedure Regenerate;
    procedure SuggestPaths;
    procedure ShowResponse(const AResponse: IGraphQLResponse);
  public
    constructor Create(AOwner: TComponent); override;
    destructor  Destroy; override;
    // Work against an existing connection (e.g. the one of the TGraphQLQuery being edited at
    // design time) instead of the endpoint box, which is then hidden.
    procedure UseConnection(AConnection: TGraphQLConnection);
    // Loads the schema (the same as the Load schema button)
    procedure LoadSchema;
    // What the user has built: valid once HasGenerated is True
    property  HasGenerated: Boolean read FHasGenerated;
    property  Generated: TGraphQLGeneratedQuery read FGenerated;
    property  GeneratedKind: TGraphQLRootKind read FGeneratedKind;
    // The path and variable boxes as they stand (suggestions or the user's edits)
    property  ItemsPath:      string read GetItemsPath;
    property  CursorPath:     string read GetCursorPath;
    property  TotalCountPath: string read GetTotalPath;
    property  VariablesText:  string read GetVariablesText;
  end;

implementation

{$R *.dfm}

uses
  GraphQL.Core.Errors, GraphQL.Vcl.GridEmoji;

constructor TSchemaExplorerFrame.Create(AOwner: TComponent);
begin
  inherited;
  FSchema := TGraphQLIntrospection.Create;
end;

procedure TSchemaExplorerFrame.UseConnection(AConnection: TGraphQLConnection);
begin
  FExternal := AConnection;
  // The endpoint and header boxes only apply to the frame's own connection
  lblEndpoint.Visible     := FExternal = nil;
  cmbEndpoint.Visible     := FExternal = nil;
  lblHeader.Visible       := FExternal = nil;
  edtHeaderName.Visible   := FExternal = nil;
  edtHeaderValue.Visible  := FExternal = nil;
  lblHeaderHint.Visible   := FExternal = nil;
  if FExternal <> nil then
    btnLoadSchema.Left := lblEndpoint.Left;   // takes the place of the endpoint box
end;

function TSchemaExplorerFrame.ActiveConnection: TGraphQLConnection;
begin
  if FExternal <> nil then
  begin
    Result := FExternal;
    Exit;
  end;
  connExplorer.Endpoint := Trim(cmbEndpoint.Text);
  // One optional header, e.g. Authorization = a token. It is only set on the connection while
  // requests go out; nothing is stored in the form or a file.
  connExplorer.Headers.Clear;
  if (Trim(edtHeaderName.Text) <> '') and (edtHeaderValue.Text <> '') then
    connExplorer.Headers.Values[Trim(edtHeaderName.Text)] := edtHeaderValue.Text;
  Result := connExplorer;
end;

function TSchemaExplorerFrame.GetItemsPath: string;
begin
  Result := Trim(edtItemsPath.Text);
end;

function TSchemaExplorerFrame.GetCursorPath: string;
begin
  Result := Trim(edtCursorPath.Text);
end;

function TSchemaExplorerFrame.GetTotalPath: string;
begin
  Result := Trim(edtTotalPath.Text);
end;

function TSchemaExplorerFrame.GetVariablesText: string;
begin
  Result := Trim(memVars.Text);
end;

procedure TSchemaExplorerFrame.LoadSchema;
begin
  btnLoadSchemaClick(nil);
end;

destructor TSchemaExplorerFrame.Destroy;
begin
  tvSchema.Items.Clear;   // the nodes point into FTree
  FTree.Free;
  FSchema.Free;
  inherited;
end;

// ---------------------------------------------------------------------------------------------
// The schema tree: TTreeNode.Data is the model node
// ---------------------------------------------------------------------------------------------

function TSchemaExplorerFrame.ModelOf(ANode: TTreeNode): TGraphQLTreeNode;
begin
  if ANode = nil then Result := nil else Result := TGraphQLTreeNode(ANode.Data);
end;

function TSchemaExplorerFrame.AddTreeNode(AParent: TTreeNode; AModel: TGraphQLTreeNode): TTreeNode;
begin
  Result := tvSchema.Items.AddChildObject(AParent, AModel.Caption, AModel);
  Result.HasChildren := AModel.IsComposite;   // sub-fields are loaded when it is first opened
end;

procedure TSchemaExplorerFrame.btnLoadSchemaClick(Sender: TObject);
begin
  lblSchemaStatus.Caption := 'Loading...';
  Application.ProcessMessages;
  try
    FSchema.Load(ActiveConnection);   // one introspection request
  except
    on E: EGraphQLError do
    begin
      lblSchemaStatus.Caption := 'Failed: ' + E.Message;
      Exit;
    end;
  end;
  PopulateTree;
  lblSchemaStatus.Caption := Format('%d types', [Length(FSchema.TypeNames)]);
  memQuery.Clear;
  memVars.Clear;
  FHasGenerated := False;
  FPathsEdited  := False;   // a new schema starts with suggested paths
  FUpdating := True;
  try
    edtItemsPath.Clear; edtCursorPath.Clear; edtTotalPath.Clear;
  finally
    FUpdating := False;
  end;
end;

procedure TSchemaExplorerFrame.PopulateTree;
var
  LRoot, LChild: TGraphQLTreeNode;
  LNode: TTreeNode;
begin
  tvSchema.Items.BeginUpdate;
  try
    tvSchema.Items.Clear;
    FreeAndNil(FTree);
    FTree := TGraphQLSelectionTree.Create(FSchema);
    for LRoot in FTree.Roots do
    begin
      LNode := tvSchema.Items.AddObject(nil, LRoot.Caption, LRoot);
      for LChild in LRoot.Children do
        AddTreeNode(LNode, LChild);
    end;
    if tvSchema.Items.Count > 0 then
      tvSchema.Items[0].Expand(False);
  finally
    tvSchema.Items.EndUpdate;
  end;
end;

// Sub-fields appear the first time a composite field is opened
procedure TSchemaExplorerFrame.tvSchemaExpanding(Sender: TObject; Node: TTreeNode;
  var AllowExpansion: Boolean);
var
  LAdded: TGraphQLTreeNode;
begin
  if (Node.Count > 0) or (ModelOf(Node) = nil) then Exit;
  for LAdded in FTree.Expand(ModelOf(Node)) do
    AddTreeNode(Node, LAdded);
  Node.HasChildren := Node.Count > 0;
  AllowExpansion   := Node.Count > 0;
end;

procedure TSchemaExplorerFrame.tvSchemaChange(Sender: TObject; Node: TTreeNode);
var
  LModel: TGraphQLTreeNode;
begin
  LModel := ModelOf(Node);
  if LModel = nil then Exit;
  FUpdating := True;
  try
    if LModel.IsKind then
    begin
      memArgs.Clear;
      lblArgs.Caption := LModel.ArgumentsHint;
    end
    else
    begin
      lblArgs.Caption := LModel.ArgumentsHint + '   Name=Value, $name = variable:';
      memArgs.Text    := LModel.ArgText;
    end;
  finally
    FUpdating := False;
  end;
end;

// ---------------------------------------------------------------------------------------------
// Ticking fields and arguments
// ---------------------------------------------------------------------------------------------

procedure TSchemaExplorerFrame.ToggleNode(ANode: TTreeNode);
var
  LModel: TGraphQLTreeNode;
begin
  LModel := ModelOf(ANode);
  if (LModel = nil) or LModel.IsKind then Exit;
  LModel.Toggle;                    // also offers the required arguments as variables
  ANode.Text := LModel.Caption;
  tvSchemaChange(tvSchema, ANode);  // refresh the arguments box
  Regenerate;
end;

procedure TSchemaExplorerFrame.tvSchemaDblClick(Sender: TObject);
begin
  ToggleNode(tvSchema.Selected);
end;

procedure TSchemaExplorerFrame.tvSchemaKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_SPACE then
  begin
    ToggleNode(tvSchema.Selected);
    Key := 0;
  end;
end;

procedure TSchemaExplorerFrame.memArgsChange(Sender: TObject);
var
  LModel: TGraphQLTreeNode;
begin
  if FUpdating then Exit;
  LModel := ModelOf(tvSchema.Selected);
  if (LModel = nil) or LModel.IsKind then Exit;
  LModel.ArgText := memArgs.Text;
  Regenerate;
end;

// ---------------------------------------------------------------------------------------------
// From the ticked tree to a query
// ---------------------------------------------------------------------------------------------

procedure TSchemaExplorerFrame.Regenerate;
var
  LSel:  TGraphQLSelectionNode;
  LKind: TGraphQLRootKind;
  LSkeleton: string;
begin
  FHasGenerated := False;
  if FTree = nil then Exit;
  LSel := FTree.BuildSelection(ModelOf(tvSchema.Selected), LKind);
  if LSel = nil then
  begin
    memQuery.Text := '(tick at least one field)';
    Exit;
  end;
  try
    try
      TGraphQLQueryGenerator.Generate(FSchema, LKind, LSel, FGenerated);
    except
      on E: EGraphQLError do
      begin
        memQuery.Text := E.Message;   // e.g. a required argument is missing
        Exit;
      end;
    end;
  finally
    LSel.Free;
  end;

  FHasGenerated  := True;
  FGeneratedKind := LKind;
  memQuery.Text  := FGenerated.Text;
  if not FPathsEdited then
    SuggestPaths;
  // Keep what the user already typed into the variables box; only replace our own skeleton
  LSkeleton := FGenerated.VariablesJson;
  if (Trim(memVars.Text) = '') or (Trim(memVars.Text) = FLastSkeleton) then
    memVars.Text := LSkeleton;
  FLastSkeleton := LSkeleton;
end;

procedure TSchemaExplorerFrame.SuggestPaths;
begin
  FUpdating := True;   // programmatic edit, not the user's
  try
    edtItemsPath.Text  := FGenerated.ItemsPath;
    edtCursorPath.Text := FGenerated.CursorPath;
    edtTotalPath.Text  := FGenerated.TotalCountPath;
  finally
    FUpdating := False;
  end;
end;

procedure TSchemaExplorerFrame.edtPathChange(Sender: TObject);
begin
  if not FUpdating then
    FPathsEdited := True;   // keep the user's paths when the selection changes
end;

procedure TSchemaExplorerFrame.btnSuggestPathsClick(Sender: TObject);
begin
  FPathsEdited := False;
  if FHasGenerated then
    SuggestPaths;
end;

// The whole "data" object of the response, indented - the "full result" whatever the paths say
procedure TSchemaExplorerFrame.ShowResponse(const AResponse: IGraphQLResponse);
begin
  if (AResponse <> nil) and (AResponse.Data <> nil) then
    memResult.Text := AResponse.Data.Format(2)
  else if AResponse <> nil then
    memResult.Text := AResponse.ErrorMessage
  else
    memResult.Clear;
end;

// ---------------------------------------------------------------------------------------------
// Running the generated query
// ---------------------------------------------------------------------------------------------

procedure TSchemaExplorerFrame.btnRunClick(Sender: TObject);
var
  LResponse: IGraphQLResponse;
  I: Integer;
begin
  if not FHasGenerated then
  begin
    lblRunStatus.Caption := 'Nothing to run: tick fields and fix any message in the query box.';
    Exit;
  end;

  qryExplorer.Connection := ActiveConnection;
  qryExplorer.Close;
  // Apply fills Query (and the variable skeleton); the paths are then taken from the boxes,
  // so a path you edited wins over the suggestion
  TGraphQLQueryGenerator.Apply(FGenerated, qryExplorer);
  qryExplorer.ItemsPath      := Trim(edtItemsPath.Text);
  qryExplorer.CursorPath     := Trim(edtCursorPath.Text);
  qryExplorer.TotalCountPath := Trim(edtTotalPath.Text);
  if Trim(memVars.Text) <> '' then
    qryExplorer.QueryVariables.Text := memVars.Text;   // the values you typed

  try
    if (FGeneratedKind = rkMutation) or (qryExplorer.ItemsPath = '') then
    begin
      // Nothing to turn into rows: send it once and show the whole response
      LResponse := qryExplorer.Execute;
      ShowResponse(LResponse);
      pgcResult.ActivePage := tsJson;
      if FGeneratedKind = rkMutation then
        lblRunStatus.Caption := 'Mutation sent. The response is on the Full response tab.'
      else
        lblRunStatus.Caption := 'ItemsPath is empty, so the whole response is shown (no rows).';
    end
    else
    begin
      qryExplorer.Open;   // the fields are inferred from the first page
      for I := 0 to qryExplorer.FieldCount - 1 do
        qryExplorer.Fields[I].DisplayWidth := 18;
      ShowResponse(qryExplorer.LastResponse);
      pgcResult.ActivePage := tsRows;
      lblRunStatus.Caption := Format('%d rows (the Full response tab has everything the server sent)',
        [qryExplorer.RecordCount]);
    end;
  except
    on E: EGraphQLError do
    begin
      lblRunStatus.Caption := 'Failed: ' + E.Message;
      // A path that matches nothing is the usual reason: show what actually came back
      if qryExplorer.LastResponse <> nil then
      begin
        ShowResponse(qryExplorer.LastResponse);
        pgcResult.ActivePage := tsJson;
        lblRunStatus.Caption := lblRunStatus.Caption + ' - see the Full response tab.';
      end;
    end;
  end;
end;

procedure TSchemaExplorerFrame.grdExplorerDrawColumnCell(Sender: TObject; const Rect: TRect;
  DataCol: Integer; Column: TColumn; State: TGridDrawState);
begin
  TGridEmojiPainter.DrawColumnCell(Sender as TDBGrid, Rect, DataCol, Column, State);
end;

end.