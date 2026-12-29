{*
 * GraphQL.Monday.DataSet.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * DUnitX tests for TMondayDataSet field mapping, filtering, and mutations.
 *}

unit GraphQL.Monday.DataSet.Tests;

interface

uses
  DUnitX.TestFramework,
  GraphQL.Monday.DataSet,
  GraphQL.Monday.Schema,
  GraphQL.Monday.Connection,
  GraphQL.Monday.Mocks;

type
  [TestFixture]
  TMondayDataSetTests = class
  private
    FCapture: TCapturingTransport;
    FConn:    TMondayConnection;
    FDataSet: TMondayDataSet;
    procedure AddSchemaAndItems;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Open_PopulatesRecords;
    [Test]
    procedure Open_SetsFieldsFromSchema;
    [Test]
    procedure Open_FirstRecord_HasCorrectValues;
    [Test]
    procedure Open_SetsTotalItemCount;
    [Test]
    procedure Open_AutoFetchAll_LoadsAllPages;
    [Test]
    procedure OpenAsync_AutoFetchAll_LoadsAllPagesOnTheLoadingThread;
    [Test]
    procedure Open_SchemaCache_SecondOpenDoesNotRefetchSchema;
    [Test]
    procedure ApplyUpdates_Update_SendsChangeMultipleColumnValues;
    [Test]
    procedure ApplyUpdates_Insert_SendsCreateItem;
    [Test]
    procedure ApplyUpdates_Delete_SendsDeleteItem;
    [Test]
    procedure ApplyUpdates_Insert_WritesServerIdBackToRow;
    // Structured column writes
    [Test]
    procedure ApplyUpdates_StatusColumn_SendsLabelObject;
    [Test]
    procedure ApplyUpdates_DateColumn_SendsIsoDateObject;
    [Test]
    procedure ApplyUpdates_NumbersColumn_SendsInvariantNumber;
    [Test]
    procedure ApplyUpdates_CheckboxColumn_SendsCheckedObject;
    [Test]
    procedure ApplyUpdates_ClearedStatus_SendsNull;
    [Test]
    procedure ApplyUpdates_UnsupportedColumnType_RaisesClearError;
    [Test]
    procedure Open_UnsupportedColumnType_FieldIsReadOnlyButLoaded;
    [Test]
    procedure Open_WritableColumnTypes_AreNotReadOnly;
    // Status label colours
    [Test]
    procedure TryGetStatusColor_UsesTheFieldValueOfTheCurrentRecord;
    [Test]
    procedure TryGetStatusColor_ExplicitLabel_NonStatusFieldAndBeforeOpen_AreFalse;
    // Persistent fields / design-time field definitions
    [Test]
    procedure LoadFieldDefs_FillsFieldDefsWithoutOpening;
    [Test]
    procedure LoadFieldDefs_WhileActive_Raises;
    [Test]
    procedure PersistentFields_CreatedFromFieldDefs_BindAndLoadOnOpen;
    [Test]
    procedure PersistentFields_Subset_OnlyThoseFieldsExist;
    [Test]
    procedure LoadFieldDefs_SurvivesDesignTimeFieldDefsUpdate;
    // Unicode
    [Test]
    procedure Open_UnicodeText_SurvivesInNameAndColumn;
    [Test]
    procedure Open_TextFields_AreWideStringFields;
    [Test]
    procedure ApplyUpdates_Insert_UnicodeNameReachesMutationIntact;
    // Open / Refresh through the TDataSet virtuals
    [Test]
    procedure ActiveTrue_LoadsDataLikeOpen;
    [Test]
    procedure Refresh_ViaTDataSet_ReloadsAndHonoursAutoFetchAll;
    [Test]
    procedure Refresh_DiscardsPendingChanges;
    // Query-string escaping
    [Test]
    procedure Escaping_InsertItemName_QuoteAndBackslashEscaped;
    [Test]
    procedure Escaping_UpdateValue_NewlineEscapedForGraphQL;
    [Test]
    procedure Escaping_FilterValue_QuoteEscaped;
    [Test]
    procedure Escaping_FilterColumnId_QuoteEscaped;
    [Test]
    procedure Escaping_Cursor_QuoteEscaped;
    // FilterRules
    [Test]
    procedure FilterRules_SingleRule_QueryIncludesColumnId;
    [Test]
    procedure FilterRules_SingleRule_MultipleValues_ProducesJsonArray;
    [Test]
    procedure FilterRules_IsEmpty_SendsEmptyCompareValue;
    [Test]
    procedure FilterRules_MultipleRules_AllIncluded;
    [Test]
    procedure FilterRules_Active_QueryOmitsItemsCount;
    [Test]
    procedure FilterRules_StatusLabel_ResolvesToIndex;
    [Test]
    procedure FilterRules_StatusMultipleLabels_AllResolvedToIntegers;
    // PageSize
    [Test]
    procedure PageSize_Default_QueryContainsLimit100;
    [Test]
    procedure PageSize_Custom_QueryContainsCustomLimit;
    // Refresh
    [Test]
    procedure Refresh_RequeriesTransport;
    // Group filter (item 4 — no source changes; group is a FilterRules pseudo-column)
    [Test]
    procedure GroupFilter_AnyOf_QueryContainsGroupRule;
    [Test]
    procedure GroupFilter_NotAnyOf_OperatorSerialised;
    // Column selection (item 7)
    [Test]
    procedure Columns_Empty_QueryHasNoIdsFilter;
    [Test]
    procedure Columns_Set_QueryContainsIdsFilter;
    [Test]
    procedure Columns_IdAndNameAlwaysPresent;
    // Column titles
    [Test]
    procedure Columns_Title_ResolvesToColumnId;
    [Test]
    procedure Columns_TitleAndIdMixed_NoDuplicates;
    [Test]
    procedure Columns_AmbiguousTitle_RaisesAskingForId;
    [Test]
    procedure Columns_UnknownName_Raises;
    [Test]
    procedure DisplayLabel_IsColumnTitle_FieldNameStaysId;
    [Test]
    procedure UseColumnTitles_False_LeavesLabelsAsFieldNames;
    // SchemaMaxAgeMinutes (item 8)
    [Test]
    procedure SchemaMaxAge_DatasetOverridesConnection;
    [Test]
    procedure SchemaMaxAge_InheritFromConnection;
    [Test]
    procedure SchemaMaxAge_ZeroOnConnection_NeverExpires;
    // Value fidelity and connection lifetime
    [Test]
    procedure Open_LongTextColumn_IsNotTruncated;
    [Test]
    procedure Open_DateColumnWithTime_KeepsTheDate;
    [Test]
    procedure FreedConnection_IsCleared;
  end;

implementation

uses
  System.SysUtils,
  Data.DB,
  System.Classes,
  GraphQL.Core.Errors;

type
  // Reaches the protected TComponent.SetDesigning to simulate design time.
  TDesignCracker = class(TMondayDataSet);

const
  BOARD_ID = 12345;

  SCHEMA_JSON =
    '{"data":{"boards":[{"columns":[' +
    '{"id":"name","title":"Name","type":"name","settings":{}},' +
    '{"id":"status","title":"Status","type":"status","settings":' +
      '{"labels":[{"id":0,"label":"Working on it"},{"id":1,"label":"Done"},{"id":2,"label":"Stuck"}]}}' +
    '],"items_count":2}]}}';

  ITEMS_JSON =
    '{"data":{"boards":[{"items_page":{"cursor":"","items":[' +
    '{"id":"111","name":"Item 1","column_values":[' +
    '{"id":"status","text":"Done","value":"{}"}' +
    ']},' +
    '{"id":"222","name":"Item 2","column_values":[' +
    '{"id":"status","text":"Working","value":"{}"}' +
    ']}' +
    ']},"items_count":2}]}}';

  ITEMS_PAGE1_JSON =
    '{"data":{"boards":[{"items_page":{"cursor":"next_page","items":[' +
    '{"id":"111","name":"Item 1","column_values":[]}' +
    ']},"items_count":2}]}}';

  ITEMS_PAGE2_JSON =
    '{"data":{"boards":[{"items_page":{"cursor":"","items":[' +
    '{"id":"222","name":"Item 2","column_values":[]}' +
    ']},"items_count":2}]}}';

  // Board with a renamed name column, a status column and two columns sharing a title
  TITLES_SCHEMA_JSON =
    '{"data":{"boards":[{"columns":[' +
    '{"id":"name","title":"Task","type":"name","settings":{}},' +
    '{"id":"status_1","title":"Project Status","type":"status","settings":' +
      '{"labels":[{"id":0,"label":"Working on it"},{"id":1,"label":"Done"}]}},' +
    '{"id":"text_a","title":"Notes","type":"text","settings":{}},' +
    '{"id":"text_b","title":"Notes","type":"text","settings":{}}' +
    '],"items_count":1}]}}';

  TITLES_ITEMS_JSON =
    '{"data":{"boards":[{"items_page":{"cursor":"","items":[' +
    '{"id":"1","name":"Item","column_values":[' +
    '{"id":"status_1","text":"Done","value":null},' +
    '{"id":"text_a","text":"a","value":null},' +
    '{"id":"text_b","text":"b","value":null}]}' +
    ']},"items_count":1}]}}';

  // One column of each writable kind plus a people column (not writable from text)
  MIXED_SCHEMA_JSON =
    '{"data":{"boards":[{"columns":[' +
    '{"id":"name","title":"Name","type":"name","settings":{}},' +
    '{"id":"status","title":"Status","type":"status","settings":{}},' +
    '{"id":"due","title":"Due","type":"date","settings":{}},' +
    '{"id":"amount","title":"Amount","type":"numbers","settings":{}},' +
    '{"id":"done","title":"Done","type":"checkbox","settings":{}},' +
    '{"id":"owner","title":"Owner","type":"people","settings":{}}' +
    '],"items_count":1}]}}';

  MIXED_ITEMS_JSON =
    '{"data":{"boards":[{"items_page":{"cursor":"","items":[' +
    '{"id":"111","name":"Item 1","column_values":[' +
    '{"id":"status","text":"Done","value":null},' +
    '{"id":"owner","text":"Ann","value":null}]}' +
    ']},"items_count":1}]}}';

  COLORS_SCHEMA_JSON =
    '{"data":{"boards":[{"columns":[' +
    '{"id":"name","title":"Name","type":"name","settings":{}},' +
    '{"id":"status","title":"Status","type":"status","settings":{"labels":[' +
      '{"id":0,"label":"Working on it"},' +
      '{"id":1,"label":"Done","color":"done_green"},' +
      '{"id":2,"label":"Stuck","hex":"#df2f4a"}]}}' +
    '],"items_count":2}]}}';

  COLORS_ITEMS_JSON =
    '{"data":{"boards":[{"items_page":{"cursor":"","items":[' +
    '{"id":"1","name":"A","column_values":[{"id":"status","text":"Done","value":null}]},' +
    '{"id":"2","name":"B","column_values":[{"id":"status","text":"Stuck","value":null}]}' +
    ']},"items_count":2}]}}';

  UPDATE_SUCCESS ='{"data":{"change_multiple_column_values":{"id":"111"}}}';
  CREATE_SUCCESS = '{"data":{"create_item":{"id":"999"}}}';
  DELETE_SUCCESS = '{"data":{"delete_item":{"id":"111"}}}';

  // No items_count — simulates the API response to a filtered query
  ITEMS_JSON_FILTERED =
    '{"data":{"boards":[{"items_page":{"cursor":"","items":[' +
    '{"id":"111","name":"Item 1","column_values":[' +
    '{"id":"status","text":"Done","value":"{}"}' +
    ']}' +
    ']}}]}}';

{ TMondayDataSetTests }

procedure TMondayDataSetTests.AddSchemaAndItems;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
end;

procedure TMondayDataSetTests.Setup;
begin
  FCapture := TCapturingTransport.Create;
  FConn    := TMondayConnection.Create(nil);
  FConn.Transport := FCapture;
  FDataSet := TMondayDataSet.Create(nil);
  FDataSet.Connection    := FConn;
  FDataSet.CachedUpdates := True;
  FDataSet.BoardId       := BOARD_ID;
end;

procedure TMondayDataSetTests.TearDown;
begin
  if FDataSet.Active then FDataSet.Close;
  FDataSet.Free;
  FConn.Free;
  FCapture := nil;
end;

procedure TMondayDataSetTests.Open_PopulatesRecords;
begin
  AddSchemaAndItems;
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.RecordCount);
end;

procedure TMondayDataSetTests.Open_SetsFieldsFromSchema;
begin
  AddSchemaAndItems;
  FDataSet.Open;
  // id + name (always added) + status (from schema; 'name' column skipped) = 3 fields
  Assert.AreEqual(3, FDataSet.FieldCount);
  Assert.IsNotNull(FDataSet.FindField('id'),     'Expected id field');
  Assert.IsNotNull(FDataSet.FindField('name'),   'Expected name field');
  Assert.IsNotNull(FDataSet.FindField('status'), 'Expected status field');
end;

procedure TMondayDataSetTests.Open_FirstRecord_HasCorrectValues;
begin
  AddSchemaAndItems;
  FDataSet.Open;
  FDataSet.First;
  Assert.AreEqual('111',    FDataSet.FieldByName('id').AsString);
  Assert.AreEqual('Item 1', FDataSet.FieldByName('name').AsString);
  Assert.AreEqual('Done',   FDataSet.FieldByName('status').AsString);
end;

procedure TMondayDataSetTests.Open_SetsTotalItemCount;
begin
  AddSchemaAndItems;
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.TotalItemCount);
end;

procedure TMondayDataSetTests.Open_AutoFetchAll_LoadsAllPages;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_PAGE1_JSON);
  FCapture.AddResponse(ITEMS_PAGE2_JSON);
  FDataSet.AutoFetchAll := True;
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.RecordCount,
    'AutoFetchAll should load records from both pages');
  Assert.AreEqual(3, FCapture.CallCount,
    'Expected 3 transport calls: 1 schema + 1 page-1 + 1 page-2');
end;

// AutoFetchAll calls FetchNextPage from the loading thread, which must be let through
procedure TMondayDataSetTests.OpenAsync_AutoFetchAll_LoadsAllPagesOnTheLoadingThread;
var
  I: Integer;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_PAGE1_JSON);
  FCapture.AddResponse(ITEMS_PAGE2_JSON);
  FDataSet.AutoFetchAll := True;
  FDataSet.OpenAsync;
  for I := 1 to 500 do
  begin
    if not FDataSet.Loading then
      Break;
    CheckSynchronize(10);
  end;
  Assert.IsFalse(FDataSet.Loading);
  Assert.AreEqual(2, Integer(FDataSet.RecordCount));
end;

procedure TMondayDataSetTests.Open_SchemaCache_SecondOpenDoesNotRefetchSchema;
begin
  FCapture.AddResponse(SCHEMA_JSON);  // schema — first Open only
  FCapture.AddResponse(ITEMS_JSON);   // items  — first Open
  FCapture.AddResponse(ITEMS_JSON);   // items  — second Open (schema cached)
  FDataSet.Open;
  FDataSet.Close;
  FDataSet.Open;
  Assert.AreEqual(3, FCapture.CallCount,
    'Schema should be cached: 3 calls total (1 schema + 2 items fetches)');
end;

procedure TMondayDataSetTests.ApplyUpdates_Update_SendsChangeMultipleColumnValues;
begin
  AddSchemaAndItems;
  FCapture.AddResponse(UPDATE_SUCCESS);
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('status').AsString := 'In Progress';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(
    Pos('change_multiple_column_values', FCapture.LastRequest.Query) > 0,
    'Update mutation must use change_multiple_column_values');
  Assert.IsTrue(
    Pos('111', FCapture.LastRequest.Query) > 0,
    'Update mutation must reference item id 111');
end;

procedure TMondayDataSetTests.ApplyUpdates_Insert_SendsCreateItem;
begin
  AddSchemaAndItems;
  FCapture.AddResponse(CREATE_SUCCESS);
  FDataSet.Open;
  FDataSet.Append;
  FDataSet.FieldByName('name').AsString   := 'New Item';
  FDataSet.FieldByName('status').AsString := 'Pending';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(
    Pos('create_item', FCapture.LastRequest.Query) > 0,
    'Insert mutation must use create_item');
  Assert.IsTrue(
    Pos('New Item', FCapture.LastRequest.Query) > 0,
    'Insert mutation must include the item name');
end;

procedure TMondayDataSetTests.ApplyUpdates_StatusColumn_SendsLabelObject;
begin
  FCapture.AddResponse(MIXED_SCHEMA_JSON);
  FCapture.AddResponse(MIXED_ITEMS_JSON);
  FCapture.AddResponse(UPDATE_SUCCESS);
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('status').AsString := 'Stuck';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(Pos('{\"status\":{\"label\":\"Stuck\"}}', FCapture.LastRequest.Query) > 0,
    'Status must be sent as {"label":...}: ' + FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.ApplyUpdates_DateColumn_SendsIsoDateObject;
begin
  FCapture.AddResponse(MIXED_SCHEMA_JSON);
  FCapture.AddResponse(MIXED_ITEMS_JSON);
  FCapture.AddResponse(UPDATE_SUCCESS);
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('due').AsDateTime := EncodeDate(2026, 3, 7);
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(Pos('{\"due\":{\"date\":\"2026-03-07\"}}', FCapture.LastRequest.Query) > 0,
    'Date must be sent as {"date":"yyyy-mm-dd"}: ' + FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.ApplyUpdates_NumbersColumn_SendsInvariantNumber;
begin
  FCapture.AddResponse(MIXED_SCHEMA_JSON);
  FCapture.AddResponse(MIXED_ITEMS_JSON);
  FCapture.AddResponse(UPDATE_SUCCESS);
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('amount').AsFloat := 12.5;
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(Pos('{\"amount\":\"12.5\"}', FCapture.LastRequest.Query) > 0,
    'Number must use a dot decimal separator: ' + FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.ApplyUpdates_CheckboxColumn_SendsCheckedObject;
begin
  FCapture.AddResponse(MIXED_SCHEMA_JSON);
  FCapture.AddResponse(MIXED_ITEMS_JSON);
  FCapture.AddResponse(UPDATE_SUCCESS);
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('done').AsBoolean := True;
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(Pos('{\"done\":{\"checked\":\"true\"}}', FCapture.LastRequest.Query) > 0,
    'Checkbox must be sent as {"checked":"true"}: ' + FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.ApplyUpdates_ClearedStatus_SendsNull;
begin
  FCapture.AddResponse(MIXED_SCHEMA_JSON);
  FCapture.AddResponse(MIXED_ITEMS_JSON);
  FCapture.AddResponse(UPDATE_SUCCESS);
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('status').Clear;
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(Pos('{\"status\":null}', FCapture.LastRequest.Query) > 0,
    'A cleared status must be sent as null: ' + FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.ApplyUpdates_UnsupportedColumnType_RaisesClearError;
begin
  FCapture.AddResponse(MIXED_SCHEMA_JSON);
  FCapture.AddResponse(MIXED_ITEMS_JSON);
  FDataSet.Open;
  FDataSet.First;
  // The field is read-only by default; lift that to reach the mutation-side guard.
  FDataSet.FieldByName('owner').ReadOnly := False;
  FDataSet.Edit;
  FDataSet.FieldByName('owner').AsString := 'Bob';
  FDataSet.Post;
  Assert.WillRaise(
    procedure begin FDataSet.ApplyUpdates(0); end,
    EGraphQLError);
end;

procedure TMondayDataSetTests.Open_UnsupportedColumnType_FieldIsReadOnlyButLoaded;
begin
  FCapture.AddResponse(MIXED_SCHEMA_JSON);
  FCapture.AddResponse(MIXED_ITEMS_JSON);
  FDataSet.Open;
  FDataSet.First;
  Assert.IsTrue(FDataSet.FieldByName('owner').ReadOnly, 'people column must be read-only');
  Assert.AreEqual('Ann', FDataSet.FieldByName('owner').AsString,
    'Server data must still load into a read-only field');
  FDataSet.Edit;
  Assert.WillRaise(
    procedure begin FDataSet.FieldByName('owner').AsString := 'Bob'; end,
    EDatabaseError);
  FDataSet.Cancel;
end;

procedure TMondayDataSetTests.Open_WritableColumnTypes_AreNotReadOnly;
var
  LName: string;
begin
  FCapture.AddResponse(MIXED_SCHEMA_JSON);
  FCapture.AddResponse(MIXED_ITEMS_JSON);
  FDataSet.Open;
  for LName in ['id', 'name', 'status', 'due', 'amount', 'done'] do
    Assert.IsFalse(FDataSet.FieldByName(LName).ReadOnly, LName + ' must stay editable');
end;

procedure TMondayDataSetTests.ApplyUpdates_Insert_WritesServerIdBackToRow;
begin
  AddSchemaAndItems;
  FCapture.AddResponse(CREATE_SUCCESS);
  FDataSet.Open;
  FDataSet.Append;
  FDataSet.FieldByName('name').AsString := 'New Item';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  FDataSet.Last;
  Assert.AreEqual('New Item', FDataSet.FieldByName('name').AsString);
  Assert.AreEqual('999', FDataSet.FieldByName('id').AsString,
    'create_item response id must be written back to the new row');
  Assert.IsFalse(FDataSet.UpdatesPending, 'Write-back must not leave a pending change');
end;

procedure TMondayDataSetTests.TryGetStatusColor_UsesTheFieldValueOfTheCurrentRecord;
var
  LColor: TMondayLabelColor;
begin
  FCapture.AddResponse(COLORS_SCHEMA_JSON);
  FCapture.AddResponse(COLORS_ITEMS_JSON);
  FDataSet.Open;
  FDataSet.First;   // status = Done
  Assert.IsTrue(FDataSet.TryGetStatusColor('status', LColor));
  Assert.AreEqual(Cardinal($00C875), LColor.Fill);
  FDataSet.Next;    // status = Stuck
  Assert.IsTrue(FDataSet.TryGetStatusColor('status', LColor));
  Assert.AreEqual(Cardinal($DF2F4A), LColor.Fill);
  Assert.AreEqual(2, FCapture.CallCount, 'painting lookups must not make requests (schema + items only)');
end;

procedure TMondayDataSetTests.TryGetStatusColor_ExplicitLabel_NonStatusFieldAndBeforeOpen_AreFalse;
var
  LColor: TMondayLabelColor;
begin
  Assert.IsFalse(FDataSet.TryGetStatusColor('status', 'Done', LColor), 'before the schema is fetched');
  FCapture.AddResponse(COLORS_SCHEMA_JSON);
  FCapture.AddResponse(COLORS_ITEMS_JSON);
  FDataSet.Open;
  Assert.IsTrue(FDataSet.TryGetStatusColor('status', 'Done', LColor));
  Assert.IsFalse(FDataSet.TryGetStatusColor('status', 'No such label', LColor));
  Assert.IsFalse(FDataSet.TryGetStatusColor('name', 'Done', LColor), 'name is not a status column');
  Assert.IsFalse(FDataSet.TryGetStatusColor('status', '', LColor));
end;

procedure TMondayDataSetTests.LoadFieldDefs_FillsFieldDefsWithoutOpening;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FDataSet.LoadFieldDefs;
  Assert.IsFalse(FDataSet.Active);
  Assert.AreEqual(3, FDataSet.FieldDefs.Count, 'id + name + status');
  Assert.AreEqual(1, FCapture.CallCount, 'Only the schema may be fetched, no items');
end;

procedure TMondayDataSetTests.LoadFieldDefs_WhileActive_Raises;
begin
  AddSchemaAndItems;
  FDataSet.Open;
  Assert.WillRaise(procedure begin FDataSet.LoadFieldDefs; end, EGraphQLError);
end;

// What the IDE's Fields Editor does for "Add all fields": create a TField from every
// FieldDef. Opening afterwards must bind to those persistent fields and fill them.
procedure TMondayDataSetTests.PersistentFields_CreatedFromFieldDefs_BindAndLoadOnOpen;
var
  I: Integer;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FDataSet.LoadFieldDefs;
  for I := 0 to FDataSet.FieldDefs.Count - 1 do
    FDataSet.FieldDefs[I].CreateField(FDataSet);
  Assert.AreEqual(3, FDataSet.FieldCount, 'Persistent fields before open');

  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  Assert.AreEqual(3, FDataSet.FieldCount);
  Assert.AreEqual(2, FDataSet.RecordCount);
  FDataSet.First;
  Assert.AreEqual('111',  FDataSet.FieldByName('id').AsString);
  Assert.AreEqual('Done', FDataSet.FieldByName('status').AsString);
end;

procedure TMondayDataSetTests.PersistentFields_Subset_OnlyThoseFieldsExist;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FDataSet.LoadFieldDefs;
  FDataSet.FieldDefs.Find('id').CreateField(FDataSet);
  FDataSet.FieldDefs.Find('status').CreateField(FDataSet);

  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.FieldCount, 'Only the persistent fields are exposed');
  Assert.IsNull(FDataSet.FindField('name'));
  FDataSet.First;
  Assert.AreEqual('Done', FDataSet.FieldByName('status').AsString);
end;

// The Fields Editor calls FieldDefs.Update at design time; that must not wipe the
// definitions LoadFieldDefs created, nor try to reach the network.
procedure TMondayDataSetTests.LoadFieldDefs_SurvivesDesignTimeFieldDefsUpdate;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FDataSet.LoadFieldDefs;
  TDesignCracker(FDataSet).SetDesigning(True);
  try
    FDataSet.FieldDefs.Updated := False;
    FDataSet.FieldDefs.Update;
    Assert.AreEqual(3, FDataSet.FieldDefs.Count);
    Assert.AreEqual(1, FCapture.CallCount, 'No extra requests at design time');
  finally
    TDesignCracker(FDataSet).SetDesigning(False);
  end;
end;

procedure TMondayDataSetTests.Open_UnicodeText_SurvivesInNameAndColumn;
const
  // emoji (surrogate pair), CJK, Cyrillic, accented Latin
  NAME_TEXT   = 'Task ' + #$D83D#$DE00 + ' ' + #$65E5#$672C#$8A9E + ' ' + #$41F#$440#$438#$432#$435#$442 + ' caf' + #$E9;
  STATUS_TEXT = 'Done ' + #$2705;
var
  LItems: string;
begin
  LItems :=
    '{"data":{"boards":[{"items_page":{"cursor":"","items":[' +
    '{"id":"111","name":"' + NAME_TEXT + '","column_values":[' +
    '{"id":"status","text":"' + STATUS_TEXT + '","value":"{}"}' +
    ']}]},"items_count":1}]}}';
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(LItems);
  FDataSet.Open;
  FDataSet.First;
  Assert.AreEqual(NAME_TEXT,   FDataSet.FieldByName('name').AsString);
  Assert.AreEqual(STATUS_TEXT, FDataSet.FieldByName('status').AsString);
end;

procedure TMondayDataSetTests.Open_TextFields_AreWideStringFields;
begin
  AddSchemaAndItems;
  FDataSet.Open;
  Assert.AreEqual(Ord(ftWideString), Ord(FDataSet.FieldByName('name').DataType));
  Assert.AreEqual(Ord(ftWideString), Ord(FDataSet.FieldByName('status').DataType));
  Assert.AreEqual(Ord(ftWideString), Ord(FDataSet.FieldByName('id').DataType));
end;

procedure TMondayDataSetTests.ApplyUpdates_Insert_UnicodeNameReachesMutationIntact;
const
  NAME_TEXT = 'Launch ' + #$D83D#$DE80 + ' ' + #$65E5#$672C#$8A9E;
begin
  AddSchemaAndItems;
  FCapture.AddResponse(CREATE_SUCCESS);
  FDataSet.Open;
  FDataSet.Append;
  FDataSet.FieldByName('name').AsString := NAME_TEXT;
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(Pos('item_name:"' + NAME_TEXT + '"', FCapture.LastRequest.Query) > 0,
    'Unicode characters must reach the mutation unchanged: ' + FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.Columns_Title_ResolvesToColumnId;
begin
  FCapture.AddResponse(TITLES_SCHEMA_JSON);
  FCapture.AddResponse(TITLES_ITEMS_JSON);
  FDataSet.Columns.Add('project status');   // title, different case
  FDataSet.Open;
  Assert.IsNotNull(FDataSet.FindField('status_1'), 'Title must resolve to the column id');
  Assert.IsNull(FDataSet.FindField('text_a'), 'Unlisted columns are not defined');
  Assert.IsTrue(Pos('column_values(ids:["status_1"])', FCapture.LastRequest.Query) > 0,
    'The query must use the resolved id: ' + FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.Columns_TitleAndIdMixed_NoDuplicates;
begin
  FCapture.AddResponse(TITLES_SCHEMA_JSON);
  FCapture.AddResponse(TITLES_ITEMS_JSON);
  FDataSet.Columns.Add('Project Status');
  FDataSet.Columns.Add('status_1');         // same column again, by id
  FDataSet.Columns.Add('  text_a  ');       // padded id
  FDataSet.Open;
  Assert.IsTrue(Pos('column_values(ids:["status_1","text_a"])', FCapture.LastRequest.Query) > 0,
    FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.Columns_AmbiguousTitle_RaisesAskingForId;
var
  LMessage: string;
begin
  FCapture.AddResponse(TITLES_SCHEMA_JSON);
  FCapture.AddResponse(TITLES_ITEMS_JSON);
  FDataSet.Columns.Add('Notes');            // matches text_a and text_b
  LMessage := '';
  try
    FDataSet.Open;
  except
    on E: EGraphQLError do LMessage := E.Message;
  end;
  Assert.IsTrue(Pos('more than one', LMessage) > 0, 'Got: ' + LMessage);
  Assert.IsFalse(FDataSet.Active);
end;

procedure TMondayDataSetTests.Columns_UnknownName_Raises;
var
  LMessage: string;
begin
  FCapture.AddResponse(TITLES_SCHEMA_JSON);
  FCapture.AddResponse(TITLES_ITEMS_JSON);
  FDataSet.Columns.Add('Does not exist');
  LMessage := '';
  try
    FDataSet.Open;
  except
    on E: EGraphQLError do LMessage := E.Message;
  end;
  Assert.IsTrue(Pos('Does not exist', LMessage) > 0, 'Got: ' + LMessage);
end;

procedure TMondayDataSetTests.DisplayLabel_IsColumnTitle_FieldNameStaysId;
begin
  FCapture.AddResponse(TITLES_SCHEMA_JSON);
  FCapture.AddResponse(TITLES_ITEMS_JSON);
  FDataSet.Open;
  Assert.AreEqual('ID',             FDataSet.FieldByName('id').DisplayLabel);
  Assert.AreEqual('Task',           FDataSet.FieldByName('name').DisplayLabel,
    'The board''s own title for the name column');
  Assert.AreEqual('Project Status', FDataSet.FieldByName('status_1').DisplayLabel);
  Assert.AreEqual('status_1',       FDataSet.FieldByName('status_1').FieldName);
  Assert.AreEqual('Done',           FDataSet.FieldByName('status_1').AsString);
end;

procedure TMondayDataSetTests.UseColumnTitles_False_LeavesLabelsAsFieldNames;
begin
  FCapture.AddResponse(TITLES_SCHEMA_JSON);
  FCapture.AddResponse(TITLES_ITEMS_JSON);
  FDataSet.UseColumnTitles := False;
  FDataSet.Open;
  Assert.AreEqual('status_1', FDataSet.FieldByName('status_1').DisplayLabel);
  Assert.AreEqual('name',     FDataSet.FieldByName('name').DisplayLabel);
end;

procedure TMondayDataSetTests.ActiveTrue_LoadsDataLikeOpen;
begin
  AddSchemaAndItems;
  FDataSet.Active := True;
  Assert.AreEqual(2, FDataSet.RecordCount);
  Assert.AreEqual('Item 1', FDataSet.FieldByName('name').AsString);
  Assert.AreEqual(2, FDataSet.TotalItemCount);
end;

procedure TMondayDataSetTests.Refresh_ViaTDataSet_ReloadsAndHonoursAutoFetchAll;
var
  LDataSet: Data.DB.TDataSet;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_PAGE1_JSON);
  FCapture.AddResponse(ITEMS_PAGE2_JSON);
  FCapture.AddResponse(ITEMS_PAGE1_JSON);
  FCapture.AddResponse(ITEMS_PAGE2_JSON);
  FDataSet.AutoFetchAll := True;
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.RecordCount);
  // What TDBNavigator's Refresh button does: call through the TDataSet type
  LDataSet := FDataSet;
  LDataSet.Refresh;
  Assert.AreEqual(2, FDataSet.RecordCount, 'Refresh must not duplicate rows');
  Assert.AreEqual(5, FCapture.CallCount,
    'schema + 2 pages on Open, then 2 pages on Refresh (AutoFetchAll honoured)');
end;

procedure TMondayDataSetTests.Refresh_DiscardsPendingChanges;
begin
  AddSchemaAndItems;
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('status').AsString := 'Changed';
  FDataSet.Post;
  Assert.IsTrue(FDataSet.UpdatesPending);
  FDataSet.Refresh;
  Assert.IsFalse(FDataSet.UpdatesPending, 'Refresh reloads from the server');
  FDataSet.First;
  Assert.AreEqual('Done', FDataSet.FieldByName('status').AsString);
  Assert.AreEqual(2, FDataSet.RecordCount);
end;

procedure TMondayDataSetTests.Escaping_InsertItemName_QuoteAndBackslashEscaped;
begin
  AddSchemaAndItems;
  FCapture.AddResponse(CREATE_SUCCESS);
  FDataSet.Open;
  FDataSet.Append;
  FDataSet.FieldByName('name').AsString := 'He said "hi"\';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(
    Pos('item_name:"He said \"hi\"\\",', FCapture.LastRequest.Query) > 0,
    'Quote and backslash in item name must be escaped: ' + FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.Escaping_UpdateValue_NewlineEscapedForGraphQL;
begin
  AddSchemaAndItems;
  FCapture.AddResponse(UPDATE_SUCCESS);
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('status').AsString := 'a'#10'b';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  // JSON already encodes LF as \n; as a GraphQL string literal that becomes \\n
  Assert.IsTrue(Pos('a\\nb', FCapture.LastRequest.Query) > 0,
    'Newline must be double-escaped inside column_values: ' + FCapture.LastRequest.Query);
  Assert.IsFalse(Pos(#10, FCapture.LastRequest.Query) > 0,
    'No raw line feed may reach the query');
end;

procedure TMondayDataSetTests.Escaping_FilterValue_QuoteEscaped;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  with FDataSet.FilterRules.Add do
  begin
    ColumnId     := 'name';
    CompareValue := 'a"b';
    Operator     := TMondayFilterOperator.foContainsText;
  end;
  FDataSet.Open;
  Assert.IsTrue(Pos('compare_value:["a\"b"]', FCapture.LastRequest.Query) > 0,
    FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.Escaping_FilterColumnId_QuoteEscaped;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  with FDataSet.FilterRules.Add do
  begin
    ColumnId := 'x"y';
    Operator := TMondayFilterOperator.foIsEmpty;
  end;
  FDataSet.Open;
  Assert.IsTrue(Pos('column_id:"x\"y"', FCapture.LastRequest.Query) > 0,
    FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.Escaping_Cursor_QuoteEscaped;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(
    '{"data":{"boards":[{"items_page":{"cursor":"cu\"r","items":[]},"items_count":0}]}}');
  FCapture.AddResponse(ITEMS_PAGE2_JSON);
  FDataSet.Open;
  FDataSet.FetchNextPage;
  Assert.IsTrue(Pos('cursor:"cu\"r"', FCapture.LastRequest.Query) > 0,
    FCapture.LastRequest.Query);
end;

procedure TMondayDataSetTests.ApplyUpdates_Delete_SendsDeleteItem;
begin
  AddSchemaAndItems;
  FCapture.AddResponse(DELETE_SUCCESS);
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Delete;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(
    Pos('delete_item', FCapture.LastRequest.Query) > 0,
    'Delete mutation must use delete_item');
  Assert.IsTrue(
    Pos('111', FCapture.LastRequest.Query) > 0,
    'Delete mutation must reference item id 111');
end;

procedure TMondayDataSetTests.FilterRules_SingleRule_QueryIncludesColumnId;
var
  LRule: TMondayFilterRule;
begin
  LRule             := FDataSet.FilterRules.Add;
  LRule.ColumnId    := 'status';
  LRule.CompareValue := 'Done';
  LRule.Operator    := TMondayFilterOperator.foAnyOf;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON_FILTERED);
  FDataSet.Open;
  Assert.IsTrue(
    Pos('"status"', FCapture.LastRequest.Query) > 0,
    'Query must include the column_id for the filter rule');
  Assert.IsTrue(
    Pos('rules:', FCapture.LastRequest.Query) > 0,
    'Query must include rules: in query_params');
end;

procedure TMondayDataSetTests.FilterRules_SingleRule_MultipleValues_ProducesJsonArray;
var
  LRule:  TMondayFilterRule;
  LQuery: string;
begin
  // Use a text column (name) so values stay as quoted strings in the array
  LRule              := FDataSet.FilterRules.Add;
  LRule.ColumnId     := 'name';
  LRule.CompareValue := 'Alpha,Beta';
  LRule.Operator     := TMondayFilterOperator.foAnyOf;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON_FILTERED);
  FDataSet.Open;
  LQuery := FCapture.LastRequest.Query;
  Assert.IsTrue(Pos('"Alpha"', LQuery) > 0, 'First value must appear quoted');
  Assert.IsTrue(Pos('"Beta"',  LQuery) > 0, 'Second value must appear quoted');
  Assert.IsTrue(Pos('compare_value', LQuery) > 0, 'compare_value key must appear');
end;

procedure TMondayDataSetTests.FilterRules_IsEmpty_SendsEmptyCompareValue;
var
  LRule: TMondayFilterRule;
  LQuery: string;
begin
  LRule           := FDataSet.FilterRules.Add;
  LRule.ColumnId  := 'status';
  LRule.Operator  := TMondayFilterOperator.foIsEmpty;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON_FILTERED);
  FDataSet.Open;
  LQuery := FCapture.LastRequest.Query;
  Assert.IsTrue(Pos('is_empty', LQuery) > 0,        'Operator must be is_empty');
  // compare_value is non-null in monday's schema, also for is_empty
  Assert.IsTrue(Pos('compare_value:[]', LQuery) > 0, 'compare_value must be an empty list for is_empty');
end;

procedure TMondayDataSetTests.FilterRules_MultipleRules_AllIncluded;
var
  LRule: TMondayFilterRule;
  LQuery: string;
begin
  LRule           := FDataSet.FilterRules.Add;
  LRule.ColumnId  := 'status';
  LRule.CompareValue := 'Done';
  LRule.Operator  := TMondayFilterOperator.foAnyOf;

  LRule           := FDataSet.FilterRules.Add;
  LRule.ColumnId  := 'priority';
  LRule.CompareValue := 'High';
  LRule.Operator  := TMondayFilterOperator.foAnyOf;

  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON_FILTERED);
  FDataSet.Open;
  LQuery := FCapture.LastRequest.Query;
  Assert.IsTrue(Pos('"status"',   LQuery) > 0, 'First rule column_id must appear');
  Assert.IsTrue(Pos('"priority"', LQuery) > 0, 'Second rule column_id must appear');
end;

procedure TMondayDataSetTests.FilterRules_Active_QueryOmitsItemsCount;
var
  LRule: TMondayFilterRule;
begin
  LRule           := FDataSet.FilterRules.Add;
  LRule.ColumnId  := 'status';
  LRule.CompareValue := 'Done';
  LRule.Operator  := TMondayFilterOperator.foAnyOf;

  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON_FILTERED);
  FDataSet.Open;
  Assert.IsTrue(
    Pos('items_count', FCapture.LastRequest.Query) = 0,
    'Query must omit items_count when FilterRules are active');
end;

procedure TMondayDataSetTests.FilterRules_StatusLabel_ResolvesToIndex;
var
  LRule:  TMondayFilterRule;
  LQuery: string;
begin
  // User sets label text; schema resolution converts it to the integer index
  LRule              := FDataSet.FilterRules.Add;
  LRule.ColumnId     := 'status';
  LRule.CompareValue := 'Done';
  LRule.Operator     := TMondayFilterOperator.foAnyOf;

  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON_FILTERED);
  FDataSet.Open;
  LQuery := FCapture.LastRequest.Query;
  Assert.IsTrue(Pos('compare_value:[1]',      LQuery) > 0,
    '"Done" must resolve to integer index 1');
  Assert.IsTrue(Pos('compare_value:["Done"]', LQuery) = 0,
    'Label text must NOT appear as a quoted string in the query');
end;

procedure TMondayDataSetTests.FilterRules_StatusMultipleLabels_AllResolvedToIntegers;
var
  LRule:  TMondayFilterRule;
  LQuery: string;
begin
  LRule              := FDataSet.FilterRules.Add;
  LRule.ColumnId     := 'status';
  LRule.CompareValue := 'Done,Stuck';
  LRule.Operator     := TMondayFilterOperator.foAnyOf;

  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON_FILTERED);
  FDataSet.Open;
  LQuery := FCapture.LastRequest.Query;
  Assert.IsTrue(Pos('compare_value:[1,2]', LQuery) > 0,
    '"Done,Stuck" must resolve to [1,2]');
end;

procedure TMondayDataSetTests.PageSize_Default_QueryContainsLimit100;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  Assert.IsTrue(Pos('limit:100', FCapture.LastRequest.Query) > 0,
    'Default PageSize must produce limit:100 in the query');
end;

procedure TMondayDataSetTests.PageSize_Custom_QueryContainsCustomLimit;
begin
  FDataSet.PageSize := 25;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  Assert.IsTrue(Pos('limit:25', FCapture.LastRequest.Query) > 0,
    'PageSize=25 must produce limit:25 in the query');
end;

procedure TMondayDataSetTests.Refresh_RequeriesTransport;
begin
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  // Schema is cached — Refresh only re-executes the items query
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Refresh;
  Assert.AreEqual(2, FDataSet.RecordCount);
  Assert.AreEqual(3, FCapture.CallCount,
    'Refresh re-fetches items; schema served from cache (3 calls total)');
end;

procedure TMondayDataSetTests.GroupFilter_AnyOf_QueryContainsGroupRule;
var
  LRule: TMondayFilterRule;
begin
  LRule              := FDataSet.FilterRules.Add;
  LRule.ColumnId     := 'group';
  LRule.CompareValue := 'new_group12345';
  LRule.Operator     := TMondayFilterOperator.foAnyOf;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON_FILTERED);
  FDataSet.Open;
  Assert.IsTrue(Pos('column_id:"group"', FCapture.LastRequest.Query) > 0,
    'Group filter must use column_id:"group" in the rules array');
  Assert.IsTrue(Pos('any_of', FCapture.LastRequest.Query) > 0,
    'foAnyOf must serialise to any_of');
end;

procedure TMondayDataSetTests.GroupFilter_NotAnyOf_OperatorSerialised;
var
  LRule: TMondayFilterRule;
begin
  LRule              := FDataSet.FilterRules.Add;
  LRule.ColumnId     := 'group';
  LRule.CompareValue := 'new_group12345';
  LRule.Operator     := TMondayFilterOperator.foNotAnyOf;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON_FILTERED);
  FDataSet.Open;
  Assert.IsTrue(Pos('not_any_of', FCapture.LastRequest.Query) > 0,
    'foNotAnyOf must serialise to not_any_of');
end;

procedure TMondayDataSetTests.Columns_Empty_QueryHasNoIdsFilter;
begin
  // Default: Columns is empty → all column_values fetched, no ids: argument
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  Assert.IsTrue(Pos('column_values(ids:[', FCapture.LastRequest.Query) = 0,
    'Empty Columns must not add ids:[ filter to column_values');
end;

procedure TMondayDataSetTests.Columns_Set_QueryContainsIdsFilter;
begin
  FDataSet.Columns.Add('status');
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  Assert.IsTrue(Pos('column_values(ids:["status"])', FCapture.LastRequest.Query) > 0,
    'Columns=[status] must narrow query to column_values(ids:["status"])');
end;

procedure TMondayDataSetTests.Columns_IdAndNameAlwaysPresent;
begin
  // Even when Columns only lists 'status', id and name must always be defined
  FDataSet.Columns.Add('status');
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  Assert.IsNotNull(FDataSet.FindField('id'),
    'id must always be a dataset field regardless of Columns setting');
  Assert.IsNotNull(FDataSet.FindField('name'),
    'name must always be a dataset field regardless of Columns setting');
end;

procedure TMondayDataSetTests.SchemaMaxAge_DatasetOverridesConnection;
begin
  // Connection says never expire (0), but dataset overrides with 1 minute TTL
  FConn.SchemaMaxAgeMinutes    := 0;
  FDataSet.SchemaMaxAgeMinutes := 1;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  // Backdate schema by 2 minutes — exceeds the 1-minute dataset TTL
  FDataSet.Schema.SetLastFetchTime(BOARD_ID, Now - 2 / (24 * 60));
  FDataSet.Close;
  FCapture.AddResponse(SCHEMA_JSON);  // schema must be re-fetched
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  Assert.AreEqual(4, FCapture.CallCount,
    'Dataset SchemaMaxAgeMinutes=1 overrides Connection=0: schema re-fetched (4 calls)');
end;

procedure TMondayDataSetTests.SchemaMaxAge_InheritFromConnection;
begin
  // Dataset inherits (-1) and connection has 1-minute TTL
  FConn.SchemaMaxAgeMinutes    := 1;
  FDataSet.SchemaMaxAgeMinutes := -1;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  FDataSet.Schema.SetLastFetchTime(BOARD_ID, Now - 2 / (24 * 60));
  FDataSet.Close;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  Assert.AreEqual(4, FCapture.CallCount,
    'Dataset SchemaMaxAgeMinutes=-1 inherits Connection=1: schema re-fetched (4 calls)');
end;

procedure TMondayDataSetTests.SchemaMaxAge_ZeroOnConnection_NeverExpires;
begin
  // Both at defaults: dataset=-1 (inherit), connection=0 (never expire)
  FConn.SchemaMaxAgeMinutes    := 0;
  FDataSet.SchemaMaxAgeMinutes := -1;
  FCapture.AddResponse(SCHEMA_JSON);
  FCapture.AddResponse(ITEMS_JSON);
  FDataSet.Open;
  // Extreme backdate — must not matter when effective TTL is 0
  FDataSet.Schema.SetLastFetchTime(BOARD_ID, Now - 9999 / (24 * 60));
  FDataSet.Close;
  FCapture.AddResponse(ITEMS_JSON);  // only items — schema NOT re-fetched
  FDataSet.Open;
  Assert.AreEqual(3, FCapture.CallCount,
    'Effective TTL=0 (never expire): schema must not be re-fetched (3 calls)');
end;

procedure TMondayDataSetTests.Open_LongTextColumn_IsNotTruncated;
begin
  FCapture.AddResponse('{"data":{"boards":[{"columns":[' +
    '{"id":"notes","title":"Notes","type":"long_text","settings":{}}],"items_count":1}]}}');
  FCapture.AddResponse('{"data":{"boards":[{"items_page":{"cursor":"","items":[' +
    '{"id":"1","name":"a","column_values":[{"id":"notes","text":"' + StringOfChar('x', 2000) +
    '","value":null}]}]},"items_count":1}]}}');
  FDataSet.Open;
  Assert.AreEqual(2000, Integer(Length(FDataSet.FieldByName('notes').AsString)));
end;

procedure TMondayDataSetTests.Open_DateColumnWithTime_KeepsTheDate;
begin
  FCapture.AddResponse(MIXED_SCHEMA_JSON);
  FCapture.AddResponse('{"data":{"boards":[{"items_page":{"cursor":"","items":[' +
    '{"id":"1","name":"a","column_values":[{"id":"due","text":"2026-12-29 14:00","value":null}]}' +
    ']},"items_count":1}]}}');
  FDataSet.Open;
  Assert.IsFalse(FDataSet.FieldByName('due').IsNull);
  Assert.AreEqual(EncodeDate(2026, 12, 29), FDataSet.FieldByName('due').AsDateTime, 0.0001);
end;

procedure TMondayDataSetTests.FreedConnection_IsCleared;
begin
  FreeAndNil(FConn);
  Assert.IsNull(FDataSet.Connection);
  Assert.IsNull(FDataSet.Schema);
end;

initialization
  TDUnitX.RegisterTestFixture(TMondayDataSetTests);

end.
