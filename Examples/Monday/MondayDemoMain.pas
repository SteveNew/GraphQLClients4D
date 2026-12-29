unit MondayDemoMain;

{
  Example: a monday.com board in a TDBGrid.

  Copyright (c) 2026 Steffen Nyeland/FixedByCode
  Licensed under the MIT License - see LICENSE in the repository root.

  The board id is read from MONDAY_BOARD_ID (nothing board-specific is stored in the form).

  The API token is NOT stored in the form. Set the MONDAY_API_TOKEN environment
  variable (monday.com > profile > Developers > My access tokens) and restart the
  IDE / application. Do not save a token into a DFM that is committed to source control.

  Editing is cached: change cells in the grid, then press "Apply updates" to send
  the changes to monday.com (CachedUpdates = True on MondayDataSet1).

  "Open" loads the board with OpenAsync, so the window stays responsive meanwhile.
  The buttons that need the dataset are disabled until it has loaded.
}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf,
  FireDAC.DApt.Intf, Data.DB, FireDAC.Comp.DataSet, FireDAC.Comp.Client,
  GraphQL.Core.DataSet, GraphQL.Monday.DataSet, GraphQL.Core.Connection, GraphQL.Core.Delta,
  GraphQL.Monday.Connection, Vcl.StdCtrls, Vcl.Grids, Vcl.DBGrids,
  FireDAC.UI.Intf, FireDAC.Stan.Def, FireDAC.Stan.Pool, FireDAC.Stan.Async,
  FireDAC.Phys, FireDAC.VCLUI.Wait, Vcl.ExtCtrls, Vcl.Buttons, Vcl.DBCtrls,
  System.JSON, GraphQL.Core.Errors, GraphQL.Core.Response, GraphQL.Core.PathExtractor,
  GraphQL.Core.Query, GraphQL.Vcl.GridEmoji, GridStatusPainter, MondayRawQueryDemo;

type
  TMondayDemoForm = class(TForm)
    MondayConnection1: TMondayConnection;
    MondayDataSet1: TMondayDataSet;
    DataSource1: TDataSource;
    DBGrid1: TDBGrid;
    DBNavigator1: TDBNavigator;
    lblProgress: TLabel;
    btnOpen: TButton;
    btnNextPage: TButton;
    btnApply: TButton;
    btnShowQuery: TButton;
    btnRawQueryDemo: TButton;
    edtName: TEdit;
    btnAddItem: TButton;
    btnRenameItem: TButton;
    GraphQLQuery1: TGraphQLQuery;
    MondayDataSet1id: TWideStringField;
    MondayDataSet1name: TWideStringField;
    MondayDataSet1project_status: TWideStringField;
    MondayDataSet1date: TDateField;
    MondayDataSet1priority_1: TWideStringField;
    procedure FormCreate(Sender: TObject);
    procedure btnOpenClick(Sender: TObject);
    procedure btnNextPageClick(Sender: TObject);
    procedure btnApplyClick(Sender: TObject);
    procedure btnShowQueryClick(Sender: TObject);
    procedure btnRawQueryDemoClick(Sender: TObject);
    procedure btnAddItemClick(Sender: TObject);
    procedure btnRenameItemClick(Sender: TObject);
    procedure DBGrid1DrawColumnCell(Sender: TObject; const Rect: TRect;
      DataCol: Integer; Column: TColumn; State: TGridDrawState);
    procedure MondayDataSet1FetchProgress(Sender: TObject; AFetchedSoFar,
      ATotalItems: Integer);
    procedure MondayDataSet1UpdateError(Sender: TObject; const ADelta: TGraphQLDelta;
      AMutationIndex: Integer; const AError: string;
      var AAction: TGraphQLUpdateErrorAction);
  private
    procedure BoardLoaded(Sender: TObject; const AError: string);
    procedure SetBusy(ABusy: Boolean);
  end;

var
  MondayDemoForm: TMondayDemoForm;

implementation

{$R *.dfm}

procedure TMondayDemoForm.FormCreate(Sender: TObject);
var
  LToken: string;
  LBoard: Int64;
begin
  LToken := GetEnvironmentVariable('MONDAY_API_TOKEN');
  if LToken = '' then
  begin
    lblProgress.Caption := 'Set the MONDAY_API_TOKEN environment variable and restart.';
    btnOpen.Enabled := False;
    Exit;
  end;
  if not TryStrToInt64(GetEnvironmentVariable('MONDAY_BOARD_ID'), LBoard) then
  begin
    lblProgress.Caption := 'Set the MONDAY_BOARD_ID environment variable (the board to show) and restart.';
    btnOpen.Enabled := False;
    Exit;
  end;
  MondayDataSet1.BoardId := LBoard;
  MondayConnection1.ApiToken := LToken;
end;

procedure TMondayDemoForm.btnOpenClick(Sender: TObject);
begin
  // Filtering examples (set before Open):
  //   with MondayDataSet1.FilterRules.Add do
  //   begin
  //     ColumnId     := 'project_status';
  //     CompareValue := 'Done,Stuck';       // status labels are resolved to indices
  //     Operator     := TMondayFilterOperator.foAnyOf;
  //   end;
  if MondayDataSet1.Active then
    Exit;
  SetBusy(True);
  lblProgress.Caption := 'Loading...';
  MondayDataSet1.OpenAsync(BoardLoaded);
end;

// Runs on the main thread, so it can touch the form directly
procedure TMondayDemoForm.BoardLoaded(Sender: TObject; const AError: string);
begin
  SetBusy(False);
  if AError <> '' then
  begin
    lblProgress.Caption := 'Not loaded';
    ShowMessage('The board could not be loaded: ' + AError);
  end;
end;

// While loading, the dataset refuses to be used
procedure TMondayDemoForm.SetBusy(ABusy: Boolean);
var
  LButton: TButton;
begin
  for LButton in [btnOpen, btnNextPage, btnApply, btnShowQuery, btnAddItem, btnRenameItem] do
    LButton.Enabled := not ABusy;
end;

procedure TMondayDemoForm.btnNextPageClick(Sender: TObject);
begin
  MondayDataSet1.FetchNextPage;
end;

procedure TMondayDemoForm.btnApplyClick(Sender: TObject);
var
  LErrors: Integer;
begin
  if not MondayDataSet1.UpdatesPending then
  begin
    ShowMessage('No pending changes.');
    Exit;
  end;
  // Up to 10 failures are reported through OnUpdateError before ApplyUpdates gives up
  LErrors := MondayDataSet1.ApplyUpdates(10);
  if LErrors = 0 then
    ShowMessage('All changes were applied.')
  else
    ShowMessage(Format('%d change(s) failed and are still pending.', [LErrors]));
end;

procedure TMondayDemoForm.DBGrid1DrawColumnCell(Sender: TObject; const Rect: TRect;
  DataCol: Integer; Column: TColumn; State: TGridDrawState);
begin
  // Status and priority cells in monday.com's label colours (colours come from the library)...
  if TGridStatusPainter.TryDrawColumnCell(DBGrid1, MondayDataSet1, Rect, Column, State) then
    Exit;
  // ...everything else: colour emoji (GDI, the grid default, draws them monochrome).
  TGridEmojiPainter.DrawColumnCell(DBGrid1, Rect, DataCol, Column, State);
end;

// Write-back through TGraphQLQuery: the mutation text is yours, the values travel as real
// GraphQL variables (no quoting), and Execute returns the response so you can read the result.
procedure TMondayDemoForm.btnAddItemClick(Sender: TObject);
var
  LVars:     TJSONObject;
  LResponse: IGraphQLResponse;
  LId:       TJSONValue;
begin
  if Trim(edtName.Text) = '' then
    Exit;
  if MondayDataSet1.UpdatesPending then
  begin
    ShowMessage('Apply or cancel the pending grid changes first - reloading would drop them.');
    Exit;
  end;
  GraphQLQuery1.Query.Text :=
    'mutation($board:ID!,$name:String!){ ' +
    'create_item(board_id:$board, item_name:$name){ id } }';
  LVars := TJSONObject.Create;
  try
    LVars.AddPair('board', IntToStr(MondayDataSet1.BoardId));
    LVars.AddPair('name',  edtName.Text);
    try
      LResponse := GraphQLQuery1.Execute(LVars);
    except
      on E: EGraphQLError do
      begin
        ShowMessage('The mutation failed: ' + E.Message);
        Exit;
      end;
    end;
  finally
    LVars.Free;   // Execute does not take ownership of the variables
  end;
  if MondayDataSet1.Active then
    MondayDataSet1.Refresh;   // the dataset does not see the change until it reloads
  // After the refresh: its OnFetchProgress writes to the same label
  LId := TGraphQLPathExtractor.ResolvePath(LResponse.Data, 'create_item.id');
  if LId <> nil then
    lblProgress.Caption := 'Created item ' + LId.Value + ' with TGraphQLQuery.Execute';
end;

procedure TMondayDemoForm.btnRenameItemClick(Sender: TObject);
var
  LVars:   TJSONObject;
  LItemId: string;
begin
  if (not MondayDataSet1.Active) or MondayDataSet1.IsEmpty then
  begin
    ShowMessage('Open the board and select an item first.');
    Exit;
  end;
  if (Trim(edtName.Text) = '') or MondayDataSet1.UpdatesPending then
    Exit;
  GraphQLQuery1.Query.Text :=
    'mutation($board:ID!,$item:ID!,$name:String!){ ' +
    'change_simple_column_value(board_id:$board, item_id:$item, column_id:"name", value:$name){ id } }';
  LVars := TJSONObject.Create;
  try
    LVars.AddPair('board', IntToStr(MondayDataSet1.BoardId));
    LVars.AddPair('item',  MondayDataSet1.FieldByName('id').AsString);
    LVars.AddPair('name',  edtName.Text);
    try
      GraphQLQuery1.Execute(LVars);
    except
      on E: EGraphQLError do
      begin
        ShowMessage('The mutation failed: ' + E.Message);
        Exit;
      end;
    end;
  finally
    LVars.Free;
  end;
  LItemId := MondayDataSet1.FieldByName('id').AsString;
  MondayDataSet1.Refresh;
  lblProgress.Caption := 'Renamed item ' + LItemId + ' with TGraphQLQuery.Execute';
end;

// Opens the second example: an editable grid on a TGraphQLQuery with write-back templates.
procedure TMondayDemoForm.btnRawQueryDemoClick(Sender: TObject);
begin
  with TMondayRawQueryDemoForm.Create(Application) do
  begin
    Configure(MondayConnection1, MondayDataSet1.BoardId);
    Show;
  end;
end;

procedure TMondayDemoForm.btnShowQueryClick(Sender: TObject);
begin
  ShowMessage(MondayDataSet1.LastQuery);
end;

procedure TMondayDemoForm.MondayDataSet1FetchProgress(Sender: TObject; AFetchedSoFar,
  ATotalItems: Integer);
begin
  if ATotalItems < 0 then
    lblProgress.Caption := Format('%d items loaded', [AFetchedSoFar])
  else
    lblProgress.Caption := Format('%d / %d items loaded', [AFetchedSoFar, ATotalItems]);
end;

procedure TMondayDemoForm.MondayDataSet1UpdateError(Sender: TObject; const ADelta: TGraphQLDelta;
  AMutationIndex: Integer; const AError: string; var AAction: TGraphQLUpdateErrorAction);
begin
  ShowMessage('monday.com rejected a change: ' + AError);
  AAction := TGraphQLUpdateErrorAction.uaSkip;   // keep the row pending and continue
end;

end.
