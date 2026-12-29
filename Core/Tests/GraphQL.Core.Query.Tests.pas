{*
 * GraphQL.Core.Query.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * DUnitX tests for TGraphQLPathExtractor and TGraphQLQuery.
 *}

unit GraphQL.Core.Query.Tests;

interface

uses
  System.SysUtils, System.JSON, System.Generics.Collections,
  DUnitX.TestFramework,
  GraphQL.Core.Transport,
  GraphQL.Core.Extractor,
  GraphQL.Core.Response,
  GraphQL.Core.Errors,
  GraphQL.Core.Mocks,
  GraphQL.Core.Connection,
  GraphQL.Core.PathExtractor,
  GraphQL.Core.Delta,
  GraphQL.Core.DataSet,
  GraphQL.Core.Query;

type
  // Queues canned responses and snapshots each request (variables are freed by the caller).
  TQueueTransport = class(TInterfacedObject, IGraphQLTransport)
  private
    FResponses: TQueue<string>;
    FQueries:   TList<string>;
    FVariables: TList<string>;
  public
    constructor Create;
    destructor  Destroy; override;
    procedure AddResponse(const ABody: string);
    function  Execute(const AEndpoint: string;
                      const AHeaders: TArray<TPair<string, string>>;
                      const ARequest: TGraphQLRequest): TGraphQLRawResponse;
    property Queries:   TList<string> read FQueries;
    property Variables: TList<string> read FVariables;
  end;

  [TestFixture]
  TPathExtractorTests = class
  private
    FData: TJSONObject;
    function Ext(const AItems: string; const ACursor: string = '';
                 const ATotal: string = ''): IGraphQLResponseExtractor;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure ResolvePath_NestedWithIndex_FindsValue;
    [Test]
    procedure ResolvePath_MissingStep_ReturnsNil;
    [Test]
    procedure ResolvePath_IndexOutOfRange_ReturnsNil;
    [Test]
    procedure ExtractItems_Array_ReturnsOwnedCopyOfObjects;
    [Test]
    procedure ExtractItems_SingleObject_BecomesOneRow;
    [Test]
    procedure ExtractItems_NonObjectElements_AreDropped;
    [Test]
    procedure ExtractCursor_StringNullAndMissing;
    [Test]
    procedure ExtractTotalCount_NumberAndMissing;
  end;

  [TestFixture]
  TGraphQLQueryTests = class
  private
    FTransport:  TQueueTransport;
    FConnection: TGraphQLConnection;
    FDataSet:    TGraphQLQuery;
    function Page(const AItems, ACursor: string): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Open_InfersFieldsAndLoadsRows;
    [Test]
    procedure Open_InfersTypes_IntFloatBoolBigIntTextAndJson;
    [Test]
    procedure Open_SendsQueryTextAndFillsLimitAndCursorVariables;
    [Test]
    procedure Open_QueryWithoutVariables_SendsNoVariables;
    [Test]
    procedure Open_UsesFirstPageOnce_NoSecondFetch;
    [Test]
    procedure FetchNextPage_SendsCursorVariable;
    [Test]
    procedure QueryVariables_AreMergedAndWin;
    [Test]
    procedure QueryVariables_NotAnObject_Raises;
    [Test]
    procedure Open_NoItemsPath_Raises;
    [Test]
    procedure Open_NoRowsAndNoPersistentFields_Raises;
    [Test]
    procedure Open_NoRows_WithPersistentFields_Opens;
    [Test]
    procedure Dataset_IsReadOnly_ButStillLoadsPages;
    [Test]
    procedure Refresh_ReloadsRows;
    [Test]
    procedure LastResponse_IsTheWholeServerResponse;
    [Test]
    procedure LastResponse_AfterAnItemsPathThatMatchesNothing_StillShowsTheResponse;
    [Test]
    procedure Reopen_StillReadOnlyAndReloads;
    [Test]
    procedure CustomExtractor_NeedsNoItemsPath;
    [Test]
    procedure EditingAndApplyingNothing_ApplyUpdatesIsNoOp;
    // Execute (mutations)
    [Test]
    procedure Execute_SendsQueryAndVariables_ReturnsResponse;
    [Test]
    procedure Execute_DoesNotOpenTheDataset;
    [Test]
    procedure Execute_ArgumentVariables_AreMergedAndWin;
    [Test]
    procedure Execute_ErrorsInResponse_Raises;
    [Test]
    procedure Execute_EmptyQuery_Raises;
    [Test]
    procedure Execute_NoConnection_Raises;
    [Test]
    procedure Execute_OnOpenDataset_LeavesRowsUntouched;
    [Test]
    procedure Execute_ArgumentVariablesAreNotKept_NextCallStartsClean;
  end;

  // Raises from DoMutationApplied the way a failing write-back would.
  TFailingResultQuery = class(TGraphQLQuery)
  protected
    procedure DoMutationApplied(const ADelta: TGraphQLDelta; AMutationIndex: Integer;
                                const AResponse: IGraphQLResponse); override;
  end;

  [TestFixture]
  TGraphQLQueryWriteBackTests = class
  private
    FTransport:  TQueueTransport;
    FConnection: TGraphQLConnection;
    FDataSet:    TGraphQLQuery;
    FErrorCount: Integer;
    FLastError:  string;
    function  Page(const AItems, ACursor: string): string;
    procedure LoadAndOpen(const AItems: string; const ACursor: string = 'null');
    procedure CountError(Sender: TObject; const ADelta: TGraphQLDelta;
                         AMutationIndex: Integer; const AError: string;
                         var AAction: TGraphQLUpdateErrorAction);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Update_SendsTemplateWithBoundVariables;
    [Test]
    procedure Update_OldPrefix_GivesOriginalValue;
    [Test]
    procedure Insert_BindsNewRow_OldValuesAreNull;
    [Test]
    procedure Insert_ResultIsWrittenBackEvenWhenUpdatesAreNotAllowed;
    [Test]
    procedure Delete_UsesOriginalValues;
    [Test]
    procedure StaticVariable_ComesFromQueryVariables;
    [Test]
    procedure UnknownVariable_RaisesNamingTheTemplate;
    [Test]
    procedure Values_AreSentAsTypedJSON;
    [Test]
    procedure TwoChangedRows_SendTwoRequests;
    [Test]
    procedure Failure_FiresOnUpdateError_AndRowStaysPending;
    [Test]
    procedure OnlyUpdateTemplate_AllowsEditButNotInsertOrDelete;
    [Test]
    procedure OnlyUpdateTemplate_StillLoadsAndRefreshes;
    [Test]
    procedure NoTemplates_StaysReadOnly;
    [Test]
    procedure Insert_ResultIsWrittenIntoAReadOnlyField;
    [Test]
    procedure Insert_ResultLineWithSpacesAroundEquals_IsWrittenBack;
    [Test]
    procedure WriteBackFailure_DoesNotLeaveAcceptedRowPending;
  end;

  // HTTP status handling, value fidelity and connection lifetime.
  [TestFixture]
  TGraphQLHardeningTests = class
  private
    FTransport:  TQueueTransport;
    FConnection: TGraphQLConnection;
    FDataSet:    TGraphQLQuery;
    function  Page(const AItems, ACursor: string): string;
    procedure UseStatus(const ABody: string; AStatus: Integer);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Execute_HttpErrorWithoutErrorsArray_RaisesNetworkError;
    [Test]
    procedure Execute_HttpErrorWithHtmlBody_RaisesNetworkErrorNamingTheStatus;
    [Test]
    procedure Execute_HttpErrorWithErrorsArray_ReturnsTheResponse;
    [Test]
    procedure ApplyUpdates_HttpError_RowStaysPending;
    [Test]
    procedure LongerStringOnALaterPage_IsKeptWhole;
    [Test]
    procedure StringLongerThanAPersistentField_Raises;
    [Test]
    procedure LongInferredString_DisplayWidthStaysAt255;
    [Test]
    procedure FractionOnALaterPage_IsLoaded;
    [Test]
    procedure PersistentIntegerField_OnAPagedQuery_StillOpens;
    [Test]
    procedure WholeNumberInAFloatColumn_IsSentAsInteger;
    [Test]
    procedure NestedJson_KeepsNonAsciiText;
    [Test]
    procedure FreedConnection_IsCleared;
    [Test]
    procedure FreedConnection_FetchNextPage_RaisesGraphQLError;
  end;

implementation

uses
  Data.DB;

const
  ENDPOINT = 'https://api.test.com/graphql';

{ TQueueTransport }

constructor TQueueTransport.Create;
begin
  inherited Create;
  FResponses := TQueue<string>.Create;
  FQueries   := TList<string>.Create;
  FVariables := TList<string>.Create;
end;

destructor TQueueTransport.Destroy;
begin
  FVariables.Free;
  FQueries.Free;
  FResponses.Free;
  inherited;
end;

procedure TQueueTransport.AddResponse(const ABody: string);
begin
  FResponses.Enqueue(ABody);
end;

function TQueueTransport.Execute(const AEndpoint: string;
  const AHeaders: TArray<TPair<string, string>>;
  const ARequest: TGraphQLRequest): TGraphQLRawResponse;
begin
  FQueries.Add(ARequest.Query);
  if ARequest.Variables = nil then
    FVariables.Add('')
  else
    FVariables.Add(ARequest.Variables.ToJSON);
  Result.StatusCode := 200;
  Result.Body       := FResponses.Dequeue;
  Result.Headers    := [];
end;

{ TPathExtractorTests }

function TPathExtractorTests.Ext(const AItems, ACursor, ATotal: string): IGraphQLResponseExtractor;
begin
  Result := TGraphQLPathExtractor.Create(AItems, ACursor, ATotal);
end;

procedure TPathExtractorTests.Setup;
begin
  FData := TJSONObject.ParseJSONValue(
    '{"boards":[{"items_page":{"cursor":"abc","total":7,"items":[' +
    '{"id":"1"},{"id":"2"}]}}],' +
    '"me":{"name":"Ann"},' +
    '"mixed":[{"a":1},5,"x",{"a":2}],' +
    '"nocursor":{"cursor":null}}') as TJSONObject;
end;

procedure TPathExtractorTests.TearDown;
begin
  FData.Free;
end;

procedure TPathExtractorTests.ResolvePath_NestedWithIndex_FindsValue;
var
  LValue: TJSONValue;
begin
  LValue := TGraphQLPathExtractor.ResolvePath(FData, 'boards[0].items_page.cursor');
  Assert.IsNotNull(LValue);
  Assert.AreEqual('abc', LValue.Value);
end;

procedure TPathExtractorTests.ResolvePath_MissingStep_ReturnsNil;
begin
  Assert.IsNull(TGraphQLPathExtractor.ResolvePath(FData, 'boards[0].nope.cursor'));
  Assert.IsNull(TGraphQLPathExtractor.ResolvePath(FData, ''));
  Assert.IsNull(TGraphQLPathExtractor.ResolvePath(nil, 'boards'));
end;

procedure TPathExtractorTests.ResolvePath_IndexOutOfRange_ReturnsNil;
begin
  Assert.IsNull(TGraphQLPathExtractor.ResolvePath(FData, 'boards[3]'));
  Assert.IsNull(TGraphQLPathExtractor.ResolvePath(FData, 'boards[x]'));
end;

procedure TPathExtractorTests.ExtractItems_Array_ReturnsOwnedCopyOfObjects;
var
  LItems: TJSONArray;
begin
  LItems := Ext('boards[0].items_page.items').ExtractItems(FData);
  try
    Assert.AreEqual(2, LItems.Count);
  finally
    LItems.Free;   // the copy is ours; the source must stay intact
  end;
  Assert.IsNotNull(TGraphQLPathExtractor.ResolvePath(FData, 'boards[0].items_page.items[1]'));
end;

procedure TPathExtractorTests.ExtractItems_SingleObject_BecomesOneRow;
var
  LItems: TJSONArray;
begin
  LItems := Ext('me').ExtractItems(FData);
  try
    Assert.AreEqual(1, LItems.Count);
  finally
    LItems.Free;
  end;
end;

procedure TPathExtractorTests.ExtractItems_NonObjectElements_AreDropped;
var
  LItems: TJSONArray;
begin
  LItems := Ext('mixed').ExtractItems(FData);
  try
    Assert.AreEqual(2, LItems.Count);
  finally
    LItems.Free;
  end;
end;

procedure TPathExtractorTests.ExtractCursor_StringNullAndMissing;
begin
  Assert.AreEqual('abc',
    Ext('x', 'boards[0].items_page.cursor').ExtractCursor(FData));
  Assert.AreEqual('',
    Ext('x', 'nocursor.cursor').ExtractCursor(FData), 'null cursor');
  Assert.AreEqual('',
    Ext('x', 'missing.path').ExtractCursor(FData), 'missing cursor');
  Assert.AreEqual('',
    Ext('x').ExtractCursor(FData), 'no cursor path');
end;

procedure TPathExtractorTests.ExtractTotalCount_NumberAndMissing;
begin
  Assert.AreEqual(7,
    Ext('x', '', 'boards[0].items_page.total').ExtractTotalCount(FData));
  Assert.AreEqual(-1,
    Ext('x', '', 'boards[0].items_page.cursor').ExtractTotalCount(FData),
    'not a number');
  Assert.AreEqual(-1, Ext('x').ExtractTotalCount(FData));
end;

{ TGraphQLQueryTests }

function TGraphQLQueryTests.Page(const AItems, ACursor: string): string;
begin
  Result := '{"data":{"things":{"cursor":' + ACursor + ',"total":9,"rows":' + AItems + '}}}';
end;

procedure TGraphQLQueryTests.Setup;
begin
  FTransport  := TQueueTransport.Create;
  FConnection := TGraphQLConnection.Create(nil);
  FConnection.Transport := FTransport;
  FConnection.Endpoint  := ENDPOINT;
  FDataSet := TGraphQLQuery.Create(nil);
  FDataSet.Connection := FConnection;
  FDataSet.Query.Text := 'query($limit:Int,$cursor:String){things(limit:$limit,cursor:$cursor){rows{id name}}}';
  FDataSet.ItemsPath      := 'things.rows';
  FDataSet.CursorPath     := 'things.cursor';
  FDataSet.TotalCountPath := 'things.total';
  FDataSet.PageSize       := 25;
end;

procedure TGraphQLQueryTests.TearDown;
begin
  if FDataSet.Active then FDataSet.Close;
  FDataSet.Free;
  FConnection.Free;
end;

procedure TGraphQLQueryTests.Open_InfersFieldsAndLoadsRows;
begin
  FTransport.AddResponse(Page('[{"id":"a1","name":"Ann"},{"id":"b2","name":"Bob"}]', 'null'));
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.FieldCount);
  Assert.AreEqual(2, FDataSet.RecordCount);
  Assert.AreEqual(9, FDataSet.TotalItemCount);
  FDataSet.First;
  Assert.AreEqual('a1',  FDataSet.FieldByName('id').AsString);
  Assert.AreEqual('Ann', FDataSet.FieldByName('name').AsString);
end;

procedure TGraphQLQueryTests.Open_InfersTypes_IntFloatBoolBigIntTextAndJson;
begin
  FTransport.AddResponse(Page(
    '[{"i":1,"f":1.5,"b":true,"big":9999999999,"t":"hi","j":{"x":1},"n":null,"mix":1},' +
    '{"i":2,"f":2,"b":false,"big":1,"t":null,"j":[1,2],"n":null,"mix":"two"}]', 'null'));
  FDataSet.Open;
  Assert.AreEqual(Ord(ftInteger),   Ord(FDataSet.FieldByName('i').DataType));
  Assert.AreEqual(Ord(ftFloat),     Ord(FDataSet.FieldByName('f').DataType));
  Assert.AreEqual(Ord(ftBoolean),   Ord(FDataSet.FieldByName('b').DataType));
  Assert.AreEqual(Ord(ftLargeint),  Ord(FDataSet.FieldByName('big').DataType));
  Assert.AreEqual(Ord(ftWideString), Ord(FDataSet.FieldByName('t').DataType));
  Assert.AreEqual(Ord(ftWideMemo),  Ord(FDataSet.FieldByName('j').DataType));
  Assert.AreEqual(Ord(ftWideString), Ord(FDataSet.FieldByName('n').DataType), 'only nulls: text');
  Assert.AreEqual(Ord(ftWideString), Ord(FDataSet.FieldByName('mix').DataType), 'number + text: text');
  FDataSet.First;
  Assert.AreEqual(1,            FDataSet.FieldByName('i').AsInteger);
  Assert.AreEqual(1.5,          FDataSet.FieldByName('f').AsFloat, 0.0001);
  Assert.IsTrue(FDataSet.FieldByName('b').AsBoolean);
  Assert.IsTrue(FDataSet.FieldByName('big').AsLargeInt = 9999999999);
  Assert.AreEqual('{"x":1}',    FDataSet.FieldByName('j').AsString);
  Assert.IsTrue(FDataSet.FieldByName('n').IsNull);
  FDataSet.Next;
  Assert.IsTrue(FDataSet.FieldByName('t').IsNull);
  Assert.AreEqual('[1,2]',      FDataSet.FieldByName('j').AsString);
  Assert.AreEqual('two',        FDataSet.FieldByName('mix').AsString);
end;

procedure TGraphQLQueryTests.Open_SendsQueryTextAndFillsLimitAndCursorVariables;
begin
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  FDataSet.Open;
  Assert.AreEqual(1, Integer(FTransport.Queries.Count));
  Assert.IsTrue(FTransport.Queries[0].Contains('things(limit:$limit,cursor:$cursor)'));
  Assert.AreEqual('{"limit":25,"cursor":null}', FTransport.Variables[0]);
  Assert.AreEqual(Trim(FDataSet.Query.Text), Trim(FDataSet.LastQuery));
end;

procedure TGraphQLQueryTests.Open_QueryWithoutVariables_SendsNoVariables;
begin
  FDataSet.Query.Text := '{ things { rows { id } } }';
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  FDataSet.Open;
  Assert.AreEqual('', FTransport.Variables[0]);
end;

procedure TGraphQLQueryTests.Open_UsesFirstPageOnce_NoSecondFetch;
begin
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  FDataSet.Open;
  Assert.AreEqual(1, Integer(FTransport.Queries.Count),
    'The page fetched to infer the fields must be reused for loading');
  Assert.AreEqual(1, FDataSet.RecordCount);
end;

procedure TGraphQLQueryTests.FetchNextPage_SendsCursorVariable;
begin
  FTransport.AddResponse(Page('[{"id":"a1"}]', '"c1"'));
  FTransport.AddResponse(Page('[{"id":"b2"}]', 'null'));
  FDataSet.Open;
  Assert.AreEqual('c1', FDataSet.CurrentCursor);
  FDataSet.FetchNextPage;
  Assert.AreEqual(2, FDataSet.RecordCount);
  Assert.AreEqual('{"limit":25,"cursor":"c1"}', FTransport.Variables[1]);
  Assert.AreEqual('', FDataSet.CurrentCursor);
end;

procedure TGraphQLQueryTests.QueryVariables_AreMergedAndWin;
begin
  FDataSet.QueryVariables.Text := '{"limit":5,"filter":"open"}';
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  FDataSet.Open;
  Assert.AreEqual('{"limit":5,"filter":"open","cursor":null}', FTransport.Variables[0]);
end;

procedure TGraphQLQueryTests.QueryVariables_NotAnObject_Raises;
begin
  FDataSet.QueryVariables.Text := '[1,2]';
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  Assert.WillRaise(procedure begin FDataSet.Open; end, EGraphQLError);
end;

procedure TGraphQLQueryTests.Open_NoItemsPath_Raises;
begin
  FDataSet.ItemsPath := '';
  Assert.WillRaise(procedure begin FDataSet.Open; end, EGraphQLError);
end;

procedure TGraphQLQueryTests.Open_NoRowsAndNoPersistentFields_Raises;
begin
  FTransport.AddResponse(Page('[]', 'null'));
  Assert.WillRaise(procedure begin FDataSet.Open; end, EGraphQLError);
end;

procedure TGraphQLQueryTests.Open_NoRows_WithPersistentFields_Opens;
var
  LDef: TFieldDef;
begin
  // Persistent fields come from FieldDefs the way the IDE's Fields Editor makes them
  LDef := FDataSet.FieldDefs.AddFieldDef;
  LDef.Name := 'id'; LDef.DataType := ftWideString; LDef.Size := 20;
  LDef.CreateField(FDataSet);
  FTransport.AddResponse(Page('[]', 'null'));
  FDataSet.Open;
  Assert.IsTrue(FDataSet.Active);
  Assert.AreEqual(0, FDataSet.RecordCount);
  Assert.AreEqual(1, FDataSet.FieldCount);
end;

procedure TGraphQLQueryTests.Dataset_IsReadOnly_ButStillLoadsPages;
begin
  FTransport.AddResponse(Page('[{"id":"a1"}]', '"c1"'));
  FTransport.AddResponse(Page('[{"id":"b2"}]', 'null'));
  FDataSet.Open;
  Assert.IsFalse(FDataSet.CanModify, 'raw query datasets are read-only');
  FDataSet.FetchNextPage;   // must still be able to add rows from the server
  Assert.AreEqual(2, FDataSet.RecordCount);
  Assert.IsFalse(FDataSet.CanModify);
  Assert.WillRaise(procedure begin FDataSet.Edit; end, EDatabaseError);
end;

procedure TGraphQLQueryTests.LastResponse_IsTheWholeServerResponse;
begin
  Assert.IsNull(FDataSet.LastResponse as IInterface, 'nothing requested yet');
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  FDataSet.Open;
  Assert.IsNotNull(FDataSet.LastResponse as IInterface);
  Assert.IsNotNull(FDataSet.LastResponse.Data.GetValue('things'), 'the whole data object, not just the rows');
  Assert.AreEqual(9, Integer(TJSONObject(FDataSet.LastResponse.Data.GetValue('things')).GetValue<Integer>('total')));
end;

procedure TGraphQLQueryTests.LastResponse_AfterAnItemsPathThatMatchesNothing_StillShowsTheResponse;
begin
  FDataSet.ItemsPath := 'wrong.path';
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  Assert.WillRaise(procedure begin FDataSet.Open; end, EGraphQLError);
  // Open failed (no rows at the path), but the response that was received is available
  Assert.IsNotNull(FDataSet.LastResponse as IInterface);
  Assert.IsNotNull(FDataSet.LastResponse.Data.GetValue('things'));
end;

procedure TGraphQLQueryTests.Reopen_StillReadOnlyAndReloads;
begin
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  FTransport.AddResponse(Page('[{"id":"b2"},{"id":"c3"}]', 'null'));
  FDataSet.Open;
  FDataSet.Close;
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.RecordCount);
  Assert.IsFalse(FDataSet.CanModify);
end;

procedure TGraphQLQueryTests.CustomExtractor_NeedsNoItemsPath;
begin
  FDataSet.ItemsPath := '';
  FDataSet.ResponseExtractor := TMockExtractor.Create('[{"id":"1","name":"Zed"}]');
  FTransport.AddResponse('{"data":{}}');
  FDataSet.Open;
  Assert.AreEqual(1, FDataSet.RecordCount);
  Assert.AreEqual('Zed', FDataSet.FieldByName('name').AsString);
end;

procedure TGraphQLQueryTests.EditingAndApplyingNothing_ApplyUpdatesIsNoOp;
begin
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  FDataSet.CachedUpdates := True;
  FDataSet.Open;
  Assert.AreEqual(0, FDataSet.ApplyUpdates(0), 'nothing pending, nothing sent');
  Assert.AreEqual(1, Integer(FTransport.Queries.Count));
end;

procedure TGraphQLQueryTests.Execute_SendsQueryAndVariables_ReturnsResponse;
var
  LResponse: IGraphQLResponse;
begin
  FDataSet.Query.Text := 'mutation($name:String){ create_thing(name:$name){ id } }';
  FDataSet.QueryVariables.Text := '{"name":"Zed"}';
  FTransport.AddResponse('{"data":{"create_thing":{"id":"77"}}}');
  LResponse := FDataSet.Execute;
  Assert.AreEqual(1, Integer(FTransport.Queries.Count));
  Assert.IsTrue(FTransport.Queries[0].Contains('create_thing(name:$name)'));
  Assert.AreEqual('{"name":"Zed"}', FTransport.Variables[0]);
  Assert.AreEqual('77',
    TGraphQLPathExtractor.ResolvePath(LResponse.Data, 'create_thing.id').Value);
  Assert.AreEqual(Trim(FDataSet.Query.Text), Trim(FDataSet.LastQuery));
end;

procedure TGraphQLQueryTests.Execute_DoesNotOpenTheDataset;
begin
  FDataSet.Query.Text := 'mutation { ping }';
  FTransport.AddResponse('{"data":{"ping":true}}');
  FDataSet.Execute;
  Assert.IsFalse(FDataSet.Active, 'Execute must not open the dataset');
  Assert.AreEqual(1, Integer(FTransport.Queries.Count), 'no field-inference request');
end;

procedure TGraphQLQueryTests.Execute_ArgumentVariables_AreMergedAndWin;
var
  LVars: TJSONObject;
begin
  FDataSet.Query.Text := 'mutation($a:Int,$b:Int,$c:Int){ m(a:$a,b:$b,c:$c) }';
  FDataSet.QueryVariables.Text := '{"a":1,"b":2}';
  FTransport.AddResponse('{"data":{"m":true}}');
  LVars := TJSONObject.ParseJSONValue('{"b":3,"c":4}') as TJSONObject;
  try
    FDataSet.Execute(LVars);
    Assert.AreEqual('{"a":1,"b":3,"c":4}', FTransport.Variables[0]);
    Assert.AreEqual(2, LVars.Count, 'the caller''s object must stay intact');
  finally
    LVars.Free;
  end;
end;

procedure TGraphQLQueryTests.Execute_ErrorsInResponse_Raises;
begin
  FDataSet.Query.Text := 'mutation { fail }';
  FTransport.AddResponse('{"errors":[{"message":"boom"}],"data":null}');
  Assert.WillRaise(procedure begin FDataSet.Execute; end, EGraphQLResponseError);
end;

procedure TGraphQLQueryTests.Execute_EmptyQuery_Raises;
begin
  FDataSet.Query.Clear;
  Assert.WillRaise(procedure begin FDataSet.Execute; end, EGraphQLError);
end;

procedure TGraphQLQueryTests.Execute_NoConnection_Raises;
begin
  FDataSet.Connection := nil;
  Assert.WillRaise(procedure begin FDataSet.Execute; end, EGraphQLError);
end;

procedure TGraphQLQueryTests.Execute_OnOpenDataset_LeavesRowsUntouched;
begin
  FTransport.AddResponse(Page('[{"id":"a1"},{"id":"b2"}]', 'null'));
  FDataSet.Open;
  FTransport.AddResponse('{"data":{"things":{"rows":[{"id":"zzz"}]}}}');
  FDataSet.Execute;
  Assert.AreEqual(2, FDataSet.RecordCount, 'rows of an open dataset are not replaced');
  FDataSet.First;
  Assert.AreEqual('a1', FDataSet.FieldByName('id').AsString);
  Assert.IsFalse(FDataSet.CanModify, 'still read-only afterwards');
end;

procedure TGraphQLQueryTests.Execute_ArgumentVariablesAreNotKept_NextCallStartsClean;
var
  LVars: TJSONObject;
begin
  FDataSet.Query.Text := 'mutation($x:Int){ m(x:$x) }';
  FTransport.AddResponse('{"data":{"m":1}}');
  FTransport.AddResponse('{"data":{"m":2}}');
  LVars := TJSONObject.ParseJSONValue('{"x":5}') as TJSONObject;
  try
    FDataSet.Execute(LVars);
  finally
    LVars.Free;
  end;
  FDataSet.Execute;
  Assert.AreEqual('{"x":5}', FTransport.Variables[0]);
  Assert.AreEqual('', FTransport.Variables[1]);
end;

procedure TGraphQLQueryTests.Refresh_ReloadsRows;
begin
  FTransport.AddResponse(Page('[{"id":"a1"}]', 'null'));
  FTransport.AddResponse(Page('[{"id":"z9"},{"id":"y8"}]', 'null'));
  FDataSet.Open;
  FDataSet.Refresh;
  Assert.AreEqual(2, FDataSet.RecordCount);
  FDataSet.First;
  Assert.AreEqual('z9', FDataSet.FieldByName('id').AsString);
  Assert.AreEqual(2, Integer(FTransport.Queries.Count));
end;

{ TFailingResultQuery }

procedure TFailingResultQuery.DoMutationApplied(const ADelta: TGraphQLDelta;
  AMutationIndex: Integer; const AResponse: IGraphQLResponse);
begin
  raise EGraphQLError.Create('write-back failed');
end;

{ TGraphQLQueryWriteBackTests }
const
  UPD_TEMPLATE = 'mutation($id:ID!,$name:String){ upd(id:$id,name:$name){ id } }';

function TGraphQLQueryWriteBackTests.Page(const AItems, ACursor: string): string;
begin
  Result := '{"data":{"things":{"cursor":' + ACursor + ',"rows":' + AItems + '}}}';
end;

procedure TGraphQLQueryWriteBackTests.Setup;
begin
  FTransport  := TQueueTransport.Create;
  FConnection := TGraphQLConnection.Create(nil);
  FConnection.Transport := FTransport;
  FConnection.Endpoint  := ENDPOINT;
  FDataSet := TGraphQLQuery.Create(nil);
  FDataSet.Connection    := FConnection;
  FDataSet.CachedUpdates := True;
  FDataSet.Query.Text    := '{ things { rows { id name } } }';
  FDataSet.ItemsPath     := 'things.rows';
  FDataSet.CursorPath    := 'things.cursor';
  FErrorCount := 0;
  FLastError  := '';
end;

procedure TGraphQLQueryWriteBackTests.TearDown;
begin
  if FDataSet.Active then FDataSet.Close;
  FDataSet.Free;
  FConnection.Free;
end;

procedure TGraphQLQueryWriteBackTests.LoadAndOpen(const AItems, ACursor: string);
begin
  FTransport.AddResponse(Page(AItems, ACursor));
  FDataSet.Open;
  FDataSet.First;
end;

procedure TGraphQLQueryWriteBackTests.CountError(Sender: TObject; const ADelta: TGraphQLDelta;
  AMutationIndex: Integer; const AError: string; var AAction: TGraphQLUpdateErrorAction);
begin
  Inc(FErrorCount);
  FLastError := AError;
end;

procedure TGraphQLQueryWriteBackTests.Update_SendsTemplateWithBoundVariables;
begin
  FDataSet.UpdateMutation.Text := UPD_TEMPLATE;
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  FTransport.AddResponse('{"data":{"upd":{"id":"a1"}}}');
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Anna';
  FDataSet.Post;
  Assert.AreEqual(0, FDataSet.ApplyUpdates(0));
  Assert.AreEqual(2, Integer(FTransport.Queries.Count));
  Assert.IsTrue(FTransport.Queries[1].Contains('upd(id:$id,name:$name)'));
  Assert.AreEqual('{"id":"a1","name":"Anna"}', FTransport.Variables[1]);
  Assert.IsFalse(FDataSet.UpdatesPending, 'accepted rows leave the cached-updates journal');
  Assert.IsTrue(FDataSet.LastQuery.Contains('upd(id:$id,name:$name)'), 'LastQuery is the mutation that was sent');
end;

procedure TGraphQLQueryWriteBackTests.Update_OldPrefix_GivesOriginalValue;
begin
  FDataSet.UpdateMutation.Text := 'mutation($old_id:ID!,$id:ID!){ rekey(from:$old_id,to:$id){ id } }';
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  FTransport.AddResponse('{"data":{"rekey":{"id":"a9"}}}');
  FDataSet.Edit;
  FDataSet.FieldByName('id').AsString := 'a9';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual('{"old_id":"a1","id":"a9"}', FTransport.Variables[1]);
end;

procedure TGraphQLQueryWriteBackTests.Insert_BindsNewRow_OldValuesAreNull;
begin
  FDataSet.InsertMutation.Text := 'mutation($old_name:String,$name:String){ create(a:$old_name,name:$name){ id } }';
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  FTransport.AddResponse('{"data":{"create":{"id":"n9"}}}');
  FDataSet.Append;
  FDataSet.FieldByName('name').AsString := 'Cy';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual('{"old_name":null,"name":"Cy"}', FTransport.Variables[1]);
end;

procedure TGraphQLQueryWriteBackTests.Insert_ResultIsWrittenBackEvenWhenUpdatesAreNotAllowed;
begin
  // Only an insert template: UpdateOptions.EnableUpdate is False, yet the new id must land in the row.
  FDataSet.InsertMutation.Text  := 'mutation($name:String){ create(name:$name){ id } }';
  FDataSet.MutationResults.Text := 'id=create.id';
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  FTransport.AddResponse('{"data":{"create":{"id":"n9"}}}');
  FDataSet.Append;
  FDataSet.FieldByName('name').AsString := 'Cy';
  FDataSet.Post;
  Assert.AreEqual(0, FDataSet.ApplyUpdates(0));
  Assert.AreEqual('{"name":"Cy"}', FTransport.Variables[1]);
  Assert.IsFalse(FDataSet.UpdatesPending);
  Assert.IsTrue(FDataSet.Locate('name', 'Cy', []));
  Assert.AreEqual('n9', FDataSet.FieldByName('id').AsString, 'server id written back');
  Assert.IsFalse(FDataSet.CanModify and FDataSet.UpdateOptions.EnableUpdate,
    'permissions are back to insert-only');
end;

procedure TGraphQLQueryWriteBackTests.Insert_ResultLineWithSpacesAroundEquals_IsWrittenBack;
begin
  FDataSet.InsertMutation.Text  := 'mutation($name:String){ create(name:$name){ id } }';
  FDataSet.MutationResults.Text := 'id = create.id';
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  FTransport.AddResponse('{"data":{"create":{"id":"n9"}}}');
  FDataSet.Append;
  FDataSet.FieldByName('name').AsString := 'Cy';
  FDataSet.Post;
  Assert.AreEqual(0, FDataSet.ApplyUpdates(0));
  Assert.IsTrue(FDataSet.Locate('name', 'Cy', []));
  Assert.AreEqual('n9', FDataSet.FieldByName('id').AsString, 'server id written back');
end;

procedure TGraphQLQueryWriteBackTests.Delete_UsesOriginalValues;
begin
  FDataSet.DeleteMutation.Text := 'mutation($id:ID!){ del(id:$id){ id } }';
  LoadAndOpen('[{"id":"a1","name":"Ann"},{"id":"b2","name":"Bob"}]');
  FTransport.AddResponse('{"data":{"del":{"id":"a1"}}}');
  FDataSet.Delete;
  Assert.AreEqual(0, FDataSet.ApplyUpdates(0));
  Assert.AreEqual('{"id":"a1"}', FTransport.Variables[1]);
  Assert.AreEqual(1, FDataSet.RecordCount);
end;

procedure TGraphQLQueryWriteBackTests.StaticVariable_ComesFromQueryVariables;
begin
  FDataSet.QueryVariables.Text := '{"board":"B1"}';
  FDataSet.UpdateMutation.Text := 'mutation($board:ID!,$id:ID!,$name:String){ upd(b:$board,id:$id,name:$name){ id } }';
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  FTransport.AddResponse('{"data":{"upd":{"id":"a1"}}}');
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Anna';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual('{"board":"B1","id":"a1","name":"Anna"}', FTransport.Variables[1]);
end;

procedure TGraphQLQueryWriteBackTests.UnknownVariable_RaisesNamingTheTemplate;
var
  LMessage: string;
begin
  FDataSet.UpdateMutation.Text := 'mutation($id:ID!,$nope:String){ upd(id:$id,x:$nope){ id } }';
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Anna';
  FDataSet.Post;
  LMessage := '';
  try
    FDataSet.ApplyUpdates(0);
  except
    on E: EGraphQLError do LMessage := E.Message;
  end;
  Assert.IsTrue(LMessage.Contains('UpdateMutation') and LMessage.Contains('$nope'),
    'message should name the template and the variable: ' + LMessage);
  Assert.AreEqual(1, Integer(FTransport.Queries.Count), 'nothing is sent for an unbindable template');
end;

procedure TGraphQLQueryWriteBackTests.Values_AreSentAsTypedJSON;
begin
  FDataSet.UpdateMutation.Text :=
    'mutation($i:Int,$b:Boolean,$f:Float,$n:String,$t:String){ upd(i:$i,b:$b,f:$f,n:$n,t:$t){ id } }';
  LoadAndOpen('[{"id":"a1","i":5,"b":true,"f":1.5,"n":null,"t":"x"}]');
  FTransport.AddResponse('{"data":{"upd":{"id":"a1"}}}');
  FDataSet.Edit;
  FDataSet.FieldByName('i').AsInteger := 6;
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual('{"i":6,"b":true,"f":1.5,"n":null,"t":"x"}', FTransport.Variables[1]);
end;

procedure TGraphQLQueryWriteBackTests.TwoChangedRows_SendTwoRequests;
begin
  FDataSet.UpdateMutation.Text := UPD_TEMPLATE;
  LoadAndOpen('[{"id":"a1","name":"Ann"},{"id":"b2","name":"Bob"}]');
  FTransport.AddResponse('{"data":{"upd":{"id":"a1"}}}');
  FTransport.AddResponse('{"data":{"upd":{"id":"b2"}}}');
  FDataSet.Edit;  FDataSet.FieldByName('name').AsString := 'Anna';  FDataSet.Post;
  FDataSet.Next;
  FDataSet.Edit;  FDataSet.FieldByName('name').AsString := 'Bobby'; FDataSet.Post;
  Assert.AreEqual(0, FDataSet.ApplyUpdates(0));
  Assert.AreEqual(3, Integer(FTransport.Queries.Count));
  Assert.AreEqual('{"id":"a1","name":"Anna"}',  FTransport.Variables[1]);
  Assert.AreEqual('{"id":"b2","name":"Bobby"}', FTransport.Variables[2]);
end;

procedure TGraphQLQueryWriteBackTests.Failure_FiresOnUpdateError_AndRowStaysPending;
begin
  FDataSet.UpdateMutation.Text := UPD_TEMPLATE;
  FDataSet.OnUpdateError := CountError;
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  FTransport.AddResponse('{"errors":[{"message":"nope"}],"data":null}');
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Anna';
  FDataSet.Post;
  Assert.AreEqual(1, FDataSet.ApplyUpdates(10));
  Assert.AreEqual(1, FErrorCount);
  Assert.IsTrue(FLastError.Contains('nope'));
  Assert.IsTrue(FDataSet.UpdatesPending, 'a failed row stays pending');
end;

procedure TGraphQLQueryWriteBackTests.OnlyUpdateTemplate_AllowsEditButNotInsertOrDelete;
begin
  FDataSet.UpdateMutation.Text := UPD_TEMPLATE;
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  Assert.IsTrue(FDataSet.CanModify);
  FDataSet.Edit;
  FDataSet.Cancel;
  // FireDAC refuses with its own EFDException (record inserting / deleting is disabled)
  Assert.WillRaiseAny(procedure begin FDataSet.Append; end);
  Assert.WillRaiseAny(procedure begin FDataSet.Delete; end);
end;

procedure TGraphQLQueryWriteBackTests.OnlyUpdateTemplate_StillLoadsAndRefreshes;
begin
  FDataSet.UpdateMutation.Text := UPD_TEMPLATE;
  LoadAndOpen('[{"id":"a1","name":"Ann"}]', '"c1"');
  FTransport.AddResponse(Page('[{"id":"b2","name":"Bob"}]', 'null'));
  FDataSet.FetchNextPage;
  Assert.AreEqual(2, FDataSet.RecordCount, 'server rows load although inserts are not allowed');
  FTransport.AddResponse(Page('[{"id":"z9","name":"Zed"}]', 'null'));
  FDataSet.Refresh;
  Assert.AreEqual(1, FDataSet.RecordCount);
  FDataSet.First;
  Assert.AreEqual('z9', FDataSet.FieldByName('id').AsString);
  Assert.IsFalse(FDataSet.UpdateOptions.EnableInsert, 'permissions restored after loading');
end;

procedure TGraphQLQueryWriteBackTests.NoTemplates_StaysReadOnly;
begin
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  Assert.IsFalse(FDataSet.CanModify);
end;

procedure TGraphQLQueryWriteBackTests.Insert_ResultIsWrittenIntoAReadOnlyField;
begin
  FDataSet.InsertMutation.Text  := 'mutation($name:String){ create(name:$name){ id } }';
  FDataSet.MutationResults.Text := 'id=create.id';
  LoadAndOpen('[{"id":"a1","name":"Ann"}]');
  FDataSet.FieldByName('id').ReadOnly := True;   // as an app would, to keep the user off the id
  FTransport.AddResponse('{"data":{"create":{"id":"n9"}}}');
  FDataSet.Append;
  FDataSet.FieldByName('name').AsString := 'Cy';
  FDataSet.Post;
  Assert.AreEqual(0, FDataSet.ApplyUpdates(0));
  Assert.IsTrue(FDataSet.Locate('name', 'Cy', []));
  Assert.AreEqual('n9', FDataSet.FieldByName('id').AsString);
  Assert.IsTrue(FDataSet.FieldByName('id').ReadOnly, 'the field is read-only again afterwards');
end;

procedure TGraphQLQueryWriteBackTests.WriteBackFailure_DoesNotLeaveAcceptedRowPending;
var
  LQuery: TFailingResultQuery;
begin
  // The server accepted the mutation; a problem copying results back must not make the row
  // pending again - the next ApplyUpdates would send (and duplicate) it a second time.
  LQuery := TFailingResultQuery.Create(nil);
  try
    LQuery.Connection    := FConnection;
    LQuery.CachedUpdates := True;
    LQuery.Query.Text    := FDataSet.Query.Text;
    LQuery.ItemsPath     := 'things.rows';
    LQuery.UpdateMutation.Text := UPD_TEMPLATE;
    FTransport.AddResponse(Page('[{"id":"a1","name":"Ann"}]', 'null'));
    LQuery.Open;
    FTransport.AddResponse('{"data":{"upd":{"id":"a1"}}}');
    LQuery.Edit;
    LQuery.FieldByName('name').AsString := 'Anna';
    LQuery.Post;
    Assert.WillRaise(procedure begin LQuery.ApplyUpdates(0); end, EGraphQLError);
    Assert.IsFalse(LQuery.UpdatesPending, 'the accepted row must not stay pending');
    Assert.AreEqual(0, LQuery.ApplyUpdates(0));
    Assert.AreEqual(2, Integer(FTransport.Queries.Count), 'nothing is sent a second time');
    LQuery.Close;
  finally
    LQuery.Free;
  end;
end;

{ TGraphQLHardeningTests }

function TGraphQLHardeningTests.Page(const AItems, ACursor: string): string;
begin
  Result := '{"data":{"next":' + ACursor + ',"rows":' + AItems + '}}';
end;

procedure TGraphQLHardeningTests.Setup;
begin
  FTransport           := TQueueTransport.Create;
  FConnection          := TGraphQLConnection.Create(nil);
  FConnection.Endpoint := ENDPOINT;
  FConnection.Transport := FTransport;
  FDataSet             := TGraphQLQuery.Create(nil);
  FDataSet.Connection  := FConnection;
  FDataSet.Query.Text  := 'query($cursor:String){x}';
  FDataSet.ItemsPath   := 'rows';
  FDataSet.CursorPath  := 'next';
end;

procedure TGraphQLHardeningTests.TearDown;
begin
  FDataSet.Free;
  FConnection.Free;
end;

procedure TGraphQLHardeningTests.UseStatus(const ABody: string; AStatus: Integer);
begin
  FConnection.Transport := TMockTransport.Create(ABody, AStatus);
end;

procedure TGraphQLHardeningTests.Execute_HttpErrorWithoutErrorsArray_RaisesNetworkError;
begin
  UseStatus('{"error_message":"Not Authenticated"}', 401);
  Assert.WillRaise(procedure begin FConnection.Execute('query{x}'); end, EGraphQLNetworkError);
end;

procedure TGraphQLHardeningTests.Execute_HttpErrorWithHtmlBody_RaisesNetworkErrorNamingTheStatus;
begin
  UseStatus('<html>Bad gateway</html>', 502);
  try
    FConnection.Execute('query{x}');
    Assert.Fail('expected an exception');
  except
    on E: EGraphQLNetworkError do
      Assert.Contains(E.Message, '502');
  end;
end;

procedure TGraphQLHardeningTests.Execute_HttpErrorWithErrorsArray_ReturnsTheResponse;
begin
  UseStatus('{"errors":[{"message":"bad query"}]}', 400);
  Assert.AreEqual('bad query', FConnection.Execute('query{x}').ErrorMessage);
end;

procedure TGraphQLHardeningTests.ApplyUpdates_HttpError_RowStaysPending;
begin
  FTransport.AddResponse(Page('[{"name":"old"}]', 'null'));
  FDataSet.CachedUpdates := True;
  FDataSet.UpdateMutation.Text := 'mutation($name:String){u(name:$name)}';
  FDataSet.Open;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'new';
  FDataSet.Post;
  UseStatus('{"message":"Internal server error"}', 500);

  Assert.AreEqual(1, FDataSet.ApplyUpdates(-1), 'the failure is counted');
  Assert.IsTrue(FDataSet.UpdatesPending, 'the row is still pending');
end;

procedure TGraphQLHardeningTests.LongerStringOnALaterPage_IsKeptWhole;
begin
  FTransport.AddResponse(Page('[{"name":"short"}]', '"a"'));
  FTransport.AddResponse(Page('[{"name":"' + StringOfChar('x', 300) + '"}]', 'null'));
  FDataSet.Open;
  FDataSet.FetchNextPage;
  FDataSet.Last;
  Assert.AreEqual(300, Integer(Length(FDataSet.FieldByName('name').AsString)));
end;

procedure TGraphQLHardeningTests.StringLongerThanAPersistentField_Raises;
var
  LDef: TFieldDef;
begin
  LDef := FDataSet.FieldDefs.AddFieldDef;
  LDef.Name := 'name';
  LDef.DataType := ftWideString;
  LDef.Size := 10;
  LDef.CreateField(FDataSet);
  FTransport.AddResponse(Page('[{"name":"a value longer than ten"}]', 'null'));
  try
    FDataSet.Open;
    Assert.Fail('a value that does not fit must not be cut silently');
  except
    on E: EGraphQLError do
      Assert.Contains(E.Message, 'name');
  end;
end;

procedure TGraphQLHardeningTests.LongInferredString_DisplayWidthStaysAt255;
begin
  FTransport.AddResponse(Page('[{"name":"short"}]', 'null'));
  FDataSet.Open;
  Assert.AreEqual(255, FDataSet.FieldByName('name').DisplayWidth);
end;

procedure TGraphQLHardeningTests.FractionOnALaterPage_IsLoaded;
begin
  FTransport.AddResponse(Page('[{"n":1}]', '"a"'));
  FTransport.AddResponse(Page('[{"n":2.5}]', 'null'));
  FDataSet.Open;
  FDataSet.FetchNextPage;
  FDataSet.Last;
  Assert.AreEqual(Double(2.5), FDataSet.FieldByName('n').AsFloat, 0.0001);
end;

procedure TGraphQLHardeningTests.PersistentIntegerField_OnAPagedQuery_StillOpens;
var
  LDef: TFieldDef;
begin
  LDef := FDataSet.FieldDefs.AddFieldDef;
  LDef.Name := 'n';
  LDef.DataType := ftInteger;
  LDef.CreateField(FDataSet);
  FTransport.AddResponse(Page('[{"n":1}]', '"a"'));
  FDataSet.Open;
  Assert.AreEqual(1, FDataSet.FieldByName('n').AsInteger);
end;

procedure TGraphQLHardeningTests.WholeNumberInAFloatColumn_IsSentAsInteger;
begin
  FTransport.AddResponse(Page('[{"n":7}]', '"a"'));
  FTransport.AddResponse('{"data":{}}');
  FDataSet.CachedUpdates := True;
  FDataSet.DeleteMutation.Text := 'mutation($n:Int){d(n:$n)}';
  FDataSet.Open;
  FDataSet.Delete;
  FDataSet.ApplyUpdates(-1);
  Assert.AreEqual('{"n":7}', FTransport.Variables.Last);
end;

procedure TGraphQLHardeningTests.NestedJson_KeepsNonAsciiText;
var
  LName: string;
begin
  LName := 'Z' + #$00EB + ' ' + #$20AC;
  FTransport.AddResponse(Page('[{"o":{"name":"' + LName + '"}}]', 'null'));
  FDataSet.Open;
  Assert.AreEqual('{"name":"' + LName + '"}', FDataSet.FieldByName('o').AsString);
end;

procedure TGraphQLHardeningTests.FreedConnection_IsCleared;
begin
  FreeAndNil(FConnection);
  Assert.IsNull(FDataSet.Connection);
end;

procedure TGraphQLHardeningTests.FreedConnection_FetchNextPage_RaisesGraphQLError;
begin
  FTransport.AddResponse(Page('[{"n":1}]', '"a"'));
  FDataSet.Open;
  FreeAndNil(FConnection);
  Assert.WillRaise(procedure begin FDataSet.FetchNextPage; end, EGraphQLError);
end;

initialization
  TDUnitX.RegisterTestFixture(TGraphQLHardeningTests);
  TDUnitX.RegisterTestFixture(TGraphQLQueryWriteBackTests);
  TDUnitX.RegisterTestFixture(TPathExtractorTests);
  TDUnitX.RegisterTestFixture(TGraphQLQueryTests);

end.
