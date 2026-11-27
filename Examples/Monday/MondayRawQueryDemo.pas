{*
 * MondayRawQueryDemo
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * Example form: an editable grid on a TGraphQLQuery. The query text, the paths and the three
 * mutation templates are set in Configure, so everything the component needs is visible in one
 * place. Edit a name, add a row (navigator "+") or delete one, then press "Apply updates".
 *}

unit MondayRawQueryDemo;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, Vcl.Controls, Vcl.Forms, Vcl.Dialogs,
  Vcl.StdCtrls, Vcl.Grids, Vcl.DBGrids, Vcl.DBCtrls, Data.DB,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param, FireDAC.Stan.Error,
  FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf, FireDAC.Comp.DataSet,
  FireDAC.Comp.Client,
  GraphQL.Core.DataSet, GraphQL.Core.Query, GraphQL.Core.Delta,
  GraphQL.Monday.Connection, Vcl.ExtCtrls, Vcl.Buttons;

type
  TMondayRawQueryDemoForm = class(TForm)
    GraphQLQuery1: TGraphQLQuery;
    DataSource1: TDataSource;
    DBGrid1: TDBGrid;
    DBNavigator1: TDBNavigator;
    btnOpen: TButton;
    btnApply: TButton;
    btnShowQuery: TButton;
    lblStatus: TLabel;
    procedure btnOpenClick(Sender: TObject);
    procedure btnApplyClick(Sender: TObject);
    procedure btnShowQueryClick(Sender: TObject);
    procedure DBGrid1DrawColumnCell(Sender: TObject; const Rect: TRect;
      DataCol: Integer; Column: TColumn; State: TGridDrawState);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure GraphQLQuery1UpdateError(Sender: TObject; const ADelta: TGraphQLDelta;
      AMutationIndex: Integer; const AError: string; var AAction: TGraphQLUpdateErrorAction);
  public
    // Everything TGraphQLQuery needs is set here, in code, so the example reads top to bottom.
    procedure Configure(AConnection: TMondayConnection; ABoardId: Int64);
  end;

implementation

{$R *.dfm}

uses
  GraphQL.Vcl.GridEmoji;

procedure TMondayRawQueryDemoForm.Configure(AConnection: TMondayConnection; ABoardId: Int64);
begin
  GraphQLQuery1.Connection    := AConnection;     // any TGraphQLConnection works, here the monday one
  GraphQLQuery1.CachedUpdates := True;            // edits are collected until Apply updates
  GraphQLQuery1.PageSize      := 25;

  // 1. The read: your own GraphQL. $limit and $cursor are filled from PageSize and the cursor.
  GraphQLQuery1.Query.Text :=
    'query($board:[ID!],$limit:Int,$cursor:String){ ' +
    'boards(ids:$board){ items_page(limit:$limit, cursor:$cursor){ cursor items{ id name } } } }';
  GraphQLQuery1.ItemsPath  := 'boards[0].items_page.items';    // where the rows are
  GraphQLQuery1.CursorPath := 'boards[0].items_page.cursor';   // next page (empty = last)

  // 2. A constant every template can use ($board). Values travel as real GraphQL variables.
  GraphQLQuery1.QueryVariables.Text := Format('{"board":"%d"}', [ABoardId]);

  // 3. The write-back templates. $field = current value of that field in the changed row,
  //    $old_field = its original value. Anything that is not a field comes from QueryVariables.
  GraphQLQuery1.InsertMutation.Text :=
    'mutation($board:ID!,$name:String!){ create_item(board_id:$board, item_name:$name){ id } }';
  GraphQLQuery1.UpdateMutation.Text :=
    'mutation($board:ID!,$old_id:ID!,$name:String!){ ' +
    'change_simple_column_value(board_id:$board, item_id:$old_id, column_id:"name", value:$name){ id } }';
  GraphQLQuery1.DeleteMutation.Text :=
    'mutation($id:ID!){ delete_item(item_id:$id){ id } }';

  // 4. After an insert, copy the server-assigned id from the response into the new row.
  GraphQLQuery1.MutationResults.Text := 'id=create_item.id';
end;

procedure TMondayRawQueryDemoForm.btnOpenClick(Sender: TObject);
begin
  GraphQLQuery1.Close;
  GraphQLQuery1.Open;
  // The id comes from the server; keep it out of reach of the grid.
  GraphQLQuery1.FieldByName('id').ReadOnly := True;
  // Inferred text fields are wide; give the grid sensible column widths
  GraphQLQuery1.FieldByName('id').DisplayWidth   := 12;
  GraphQLQuery1.FieldByName('name').DisplayWidth := 50;
  lblStatus.Caption := Format('%d items loaded', [GraphQLQuery1.RecordCount]);
end;

procedure TMondayRawQueryDemoForm.btnApplyClick(Sender: TObject);
var
  LErrors: Integer;
begin
  if not GraphQLQuery1.Active then
    Exit;
  if not GraphQLQuery1.UpdatesPending then
  begin
    ShowMessage('No pending changes.');
    Exit;
  end;
  LErrors := GraphQLQuery1.ApplyUpdates(10);
  if LErrors = 0 then
    lblStatus.Caption := 'All changes were applied.'
  else
    lblStatus.Caption := Format('%d change(s) failed and are still pending.', [LErrors]);
end;

procedure TMondayRawQueryDemoForm.btnShowQueryClick(Sender: TObject);
begin
  // For a write-back this is the last mutation text that was sent
  ShowMessage(GraphQLQuery1.LastQuery);
end;

procedure TMondayRawQueryDemoForm.GraphQLQuery1UpdateError(Sender: TObject; const ADelta: TGraphQLDelta;
  AMutationIndex: Integer; const AError: string; var AAction: TGraphQLUpdateErrorAction);
begin
  // Skip keeps the row pending so it can be corrected and applied again
  AAction := TGraphQLUpdateErrorAction.uaSkip;
  lblStatus.Caption := 'Failed: ' + AError;
end;

procedure TMondayRawQueryDemoForm.DBGrid1DrawColumnCell(Sender: TObject; const Rect: TRect;
  DataCol: Integer; Column: TColumn; State: TGridDrawState);
begin
  TGridEmojiPainter.DrawColumnCell(DBGrid1, Rect, DataCol, Column, State);
end;

procedure TMondayRawQueryDemoForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := caFree;
end;

end.