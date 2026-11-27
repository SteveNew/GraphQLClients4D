{*
 * GenericDemoMain
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * Example: the generic GraphQL components with no monday.com in sight. Only TGraphQLConnection
 * and TGraphQLQuery from GraphQL.Core.* are used, against two public GraphQL APIs:
 *
 *   Tab 1 - a read-only query with a variable and a nested result path (countries API).
 *           Note the native names: non-Latin text arrives intact (fields are Unicode).
 *   Tab 2 - an editable grid with write-back mutation templates (GraphQLZero, a fake API:
 *           the mutations succeed but nothing is stored).
 *   Tab 3 - a schema explorer: read any API's schema, tick fields, generate and run a query
 *           (GraphQL.Vcl.SchemaExplorer.pas).
 *
 * The queries, paths and templates are all set in code (ConfigureCountries / ConfigurePosts),
 * so each tab reads top to bottom.
 *}

unit GenericDemoMain;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.JSON,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ComCtrls, Vcl.Grids, Vcl.DBGrids,
  Vcl.DBCtrls, Data.DB,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param, FireDAC.Stan.Error,
  FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf, FireDAC.Comp.DataSet,
  FireDAC.Comp.Client, FireDAC.UI.Intf, FireDAC.Stan.Def, FireDAC.Stan.Pool,
  FireDAC.Stan.Async, FireDAC.Phys, FireDAC.VCLUI.Wait,
  GraphQL.Core.Connection, GraphQL.Core.DataSet, GraphQL.Core.Delta, GraphQL.Core.Errors,
  GraphQL.Core.Query, Vcl.ExtCtrls, Vcl.Buttons, GraphQL.Vcl.SchemaExplorer;

type
  TGenericDemoForm = class(TForm)
    pgcDemo: TPageControl;
    tabCountries: TTabSheet;
    lblContinent: TLabel;
    cmbContinent: TComboBox;
    btnLoadCountries: TButton;
    lblCountriesApi: TLabel;
    grdCountries: TDBGrid;
    lblCountriesStatus: TLabel;
    tabPosts: TTabSheet;
    tabExplorer: TTabSheet;
    btnOpenPosts: TButton;
    btnApplyPosts: TButton;
    btnShowPostQuery: TButton;
    navPosts: TDBNavigator;
    grdPosts: TDBGrid;
    lblPostsStatus: TLabel;
    lblPostsNote: TLabel;
    connCountries: TGraphQLConnection;
    connZero: TGraphQLConnection;
    qryCountries: TGraphQLQuery;
    dsCountries: TDataSource;
    qryPosts: TGraphQLQuery;
    dsPosts: TDataSource;
    procedure FormCreate(Sender: TObject);
    procedure btnLoadCountriesClick(Sender: TObject);
    procedure btnOpenPostsClick(Sender: TObject);
    procedure btnApplyPostsClick(Sender: TObject);
    procedure btnShowPostQueryClick(Sender: TObject);
    procedure GridDrawColumnCell(Sender: TObject; const Rect: TRect;
      DataCol: Integer; Column: TColumn; State: TGridDrawState);
    procedure qryPostsUpdateError(Sender: TObject; const ADelta: TGraphQLDelta;
      AMutationIndex: Integer; const AError: string; var AAction: TGraphQLUpdateErrorAction);
  private
    FExplorer: TSchemaExplorerFrame;
    procedure ConfigureCountries;
    procedure ConfigurePosts;
  end;

var
  GenericDemoForm: TGenericDemoForm;

implementation

{$R *.dfm}

uses
  GraphQL.Vcl.GridEmoji;

procedure TGenericDemoForm.FormCreate(Sender: TObject);
begin
  ConfigureCountries;
  ConfigurePosts;
  // Tab 3 is a frame of its own (GraphQL.Vcl.SchemaExplorer.pas): introspection + query generation
  FExplorer := TSchemaExplorerFrame.Create(Self);
  FExplorer.Parent := tabExplorer;
  FExplorer.Align  := alClient;
end;

// ---------------------------------------------------------------------------------------------
// Tab 1 - read-only query
// ---------------------------------------------------------------------------------------------

procedure TGenericDemoForm.ConfigureCountries;
begin
  // The connection only needs an endpoint (add Headers for APIs that want a token)
  connCountries.Endpoint := 'https://countries.trevorblades.com/';
  qryCountries.Connection := connCountries;

  // Your own GraphQL. $code is a variable that QueryVariables fills in (see Load below).
  qryCountries.Query.Text :=
    'query($code:ID!){ continent(code:$code){ name ' +
    'countries{ code name native capital currency phone } } }';
  // Where the rows are inside the response's "data" object; no paging cursor here
  qryCountries.ItemsPath := 'continent.countries';
end;

procedure TGenericDemoForm.btnLoadCountriesClick(Sender: TObject);
var
  LVars: TJSONObject;
begin
  // Values go in as real GraphQL variables - build the JSON, never paste text into the query
  LVars := TJSONObject.Create;
  try
    LVars.AddPair('code', cmbContinent.Text);
    qryCountries.QueryVariables.Text := LVars.ToJSON;
  finally
    LVars.Free;
  end;

  lblCountriesStatus.Caption := 'Loading...';
  Application.ProcessMessages;
  try
    qryCountries.Close;
    qryCountries.Open;   // the fields are inferred from the first page of rows
  except
    on E: EGraphQLError do
    begin
      lblCountriesStatus.Caption := 'Failed: ' + E.Message;
      Exit;
    end;
  end;
  // The fields are inferred in the order the server returned the keys (this server sorts them
  // alphabetically), so put them in the order of the query:
  qryCountries.FieldByName('code').Index     := 0;
  qryCountries.FieldByName('name').Index     := 1;
  qryCountries.FieldByName('native').Index   := 2;
  qryCountries.FieldByName('capital').Index  := 3;
  qryCountries.FieldByName('currency').Index := 4;
  qryCountries.FieldByName('phone').Index    := 5;
  qryCountries.FieldByName('code').DisplayWidth     := 6;
  qryCountries.FieldByName('name').DisplayWidth     := 24;
  qryCountries.FieldByName('native').DisplayWidth   := 24;
  qryCountries.FieldByName('capital').DisplayWidth  := 18;
  qryCountries.FieldByName('currency').DisplayWidth := 12;
  qryCountries.FieldByName('phone').DisplayWidth    := 8;
  lblCountriesStatus.Caption := Format('%d countries (read-only: no templates are set)',
    [qryCountries.RecordCount]);
end;

// ---------------------------------------------------------------------------------------------
// Tab 2 - editable grid with write-back templates
// ---------------------------------------------------------------------------------------------

procedure TGenericDemoForm.ConfigurePosts;
begin
  connZero.Endpoint := 'https://graphqlzero.almansi.me/api';
  qryPosts.Connection    := connZero;
  qryPosts.CachedUpdates := True;   // edits are collected until Apply updates
  qryPosts.PageSize      := 10;

  // 1. The read. $limit is filled from PageSize.
  qryPosts.Query.Text :=
    'query($limit:Int){ posts(options:{paginate:{limit:$limit}}){ ' +
    'data{ id title body } meta{ totalCount } } }';
  qryPosts.ItemsPath      := 'posts.data';
  qryPosts.TotalCountPath := 'posts.meta.totalCount';

  // 2. The write-back templates. $field = the field's current value in the changed row,
  //    $old_field = its original value. Every variable is a real GraphQL variable.
  qryPosts.InsertMutation.Text :=
    'mutation($title:String!,$body:String!){ ' +
    'createPost(input:{title:$title, body:$body}){ id } }';
  qryPosts.UpdateMutation.Text :=
    'mutation($old_id:ID!,$title:String,$body:String){ ' +
    'updatePost(id:$old_id, input:{title:$title, body:$body}){ id } }';
  qryPosts.DeleteMutation.Text :=
    'mutation($id:ID!){ deletePost(id:$id) }';

  // 3. After an insert, copy the id the server assigned into the new row
  qryPosts.MutationResults.Text := 'id=createPost.id';
end;

procedure TGenericDemoForm.btnOpenPostsClick(Sender: TObject);
begin
  lblPostsStatus.Caption := 'Loading...';
  Application.ProcessMessages;
  try
    qryPosts.Close;
    qryPosts.Open;
  except
    on E: EGraphQLError do
    begin
      lblPostsStatus.Caption := 'Failed: ' + E.Message;
      Exit;
    end;
  end;
  qryPosts.FieldByName('id').ReadOnly     := True;   // the id belongs to the server
  qryPosts.FieldByName('id').DisplayWidth    := 6;
  qryPosts.FieldByName('title').DisplayWidth := 40;
  qryPosts.FieldByName('body').DisplayWidth  := 60;
  lblPostsStatus.Caption := Format('%d of %d posts loaded', [qryPosts.RecordCount,
    qryPosts.TotalItemCount]);
end;

procedure TGenericDemoForm.btnApplyPostsClick(Sender: TObject);
var
  LErrors: Integer;
begin
  if not qryPosts.Active then
    Exit;
  if not qryPosts.UpdatesPending then
  begin
    ShowMessage('No pending changes.');
    Exit;
  end;
  LErrors := qryPosts.ApplyUpdates(10);
  if LErrors = 0 then
    lblPostsStatus.Caption := 'All changes were sent (the API is fake: nothing is stored).'
  else
    lblPostsStatus.Caption := Format('%d change(s) failed and are still pending.', [LErrors]);
end;

procedure TGenericDemoForm.btnShowPostQueryClick(Sender: TObject);
begin
  ShowMessage(qryPosts.LastQuery);   // after Apply updates: the last mutation that was sent
end;

procedure TGenericDemoForm.qryPostsUpdateError(Sender: TObject; const ADelta: TGraphQLDelta;
  AMutationIndex: Integer; const AError: string; var AAction: TGraphQLUpdateErrorAction);
begin
  AAction := TGraphQLUpdateErrorAction.uaSkip;   // keep the row pending so it can be corrected
  lblPostsStatus.Caption := 'Failed: ' + AError;
end;

procedure TGenericDemoForm.GridDrawColumnCell(Sender: TObject; const Rect: TRect;
  DataCol: Integer; Column: TColumn; State: TGridDrawState);
begin
  // Colour emoji in any cell that contains them (GDI, the grid default, draws them monochrome)
  TGridEmojiPainter.DrawColumnCell(Sender as TDBGrid, Rect, DataCol, Column, State);
end;

end.