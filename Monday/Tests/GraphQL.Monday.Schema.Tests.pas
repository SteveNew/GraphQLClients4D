{*
 * GraphQL.Monday.Schema.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * DUnitX tests for TMondayBoardSchema caching and status label resolution.
 *}

unit GraphQL.Monday.Schema.Tests;

interface

uses
  DUnitX.TestFramework,
  GraphQL.Monday.Schema,
  GraphQL.Monday.Connection,
  GraphQL.Core.Mocks;

type
  [TestFixture]
  TMondaySchemaTests = class
  private
    FTransport: TMockTransport;
    FConn:      TMondayConnection;
    FSchema:    TMondayBoardSchema;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure GetColumns_ValidBoard_ReturnsThreeColumns;
    [Test]
    procedure GetColumns_ValidBoard_MapsNameColumnToString;
    [Test]
    procedure GetColumns_ValidBoard_MapsDateColumnToDate;
    [Test]
    procedure GetColumns_ValidBoard_TitleAndIdCorrect;
    [Test]
    procedure GetColumns_SecondCall_UsesCache;
    [Test]
    procedure Invalidate_ClearsCache_RefetchesOnNextCall;
    [Test]
    procedure GetColumns_ApiError_RaisesEGraphQLError;
    [Test]
    procedure GetColumns_EmptyColumns_ReturnsEmpty;
    // Column type lookup
    [Test]
    procedure GetColumnType_StatusColumn_ReturnsStatus;
    [Test]
    procedure GetColumnType_DateColumn_ReturnsDate;
    [Test]
    procedure GetColumnType_UnknownColumn_ReturnsEmpty;
    // Status label lookup
    [Test]
    procedure GetStatusLabels_StatusColumn_ReturnsDoneLabel;
    [Test]
    procedure GetStatusLabels_StatusColumn_ReturnsCorrectIndex;
    [Test]
    procedure GetStatusLabels_NonStatusColumn_ReturnsNil;
    // Label colours
    [Test]
    procedure TryGetLabelColor_KnownLabel_ReturnsFillAndBorder;
    [Test]
    procedure TryGetLabelColor_NoBorder_BorderEqualsFill;
    [Test]
    procedure TryGetLabelColor_ShortHexBorder_IsExpanded;
    [Test]
    procedure TryGetLabelColor_LabelWithoutColor_ReturnsFalse;
    [Test]
    procedure TryGetLabelColor_UnknownLabelOrColumn_ReturnsFalse;
    [Test]
    procedure TryGetLabelColor_BoardNotFetched_ReturnsFalseWithoutRequest;
    [Test]
    procedure TryGetLabelColor_AfterInvalidate_ReturnsFalse;
    [Test]
    procedure FindStatusIndex_KnownLabel_ReturnsIndex;
    [Test]
    procedure FindStatusIndex_UnknownLabel_ReturnsEmpty;
    [Test]
    procedure FindStatusIndex_MultipleStatusColumns_IndependentMaps;
    [Test]
    procedure Invalidate_ClearsLabelCache;
    // Schema TTL
    [Test]
    procedure GetColumns_WithinTTL_UsesCache;
    [Test]
    procedure GetColumns_TTLElapsed_Refetches;
    [Test]
    procedure GetColumns_ZeroTTL_NeverExpires;
    [Test]
    procedure GetColumns_TTLIgnored_WhenCacheEmpty;
    [Test]
    procedure Invalidate_ClearsFetchTime;
  end;

implementation

uses
  System.SysUtils,
  System.Generics.Collections,
  Data.DB,
  GraphQL.Core.Transport,
  GraphQL.Core.Errors;

const
  BOARD_ID = 12345;

  // settings_str is a JSON-string-within-JSON, so inner quotes are escaped
  SCHEMA_JSON =
    '{"data":{"boards":[{"columns":[' +
    '{"id":"name","title":"Name","type":"name","settings_str":""},' +
    '{"id":"status","title":"Status","type":"status","settings_str":' +
      '"{\"labels\":{\"0\":\"Working on it\",\"1\":\"Done\",\"2\":\"Stuck\"}}"},' +
    '{"id":"date","title":"Date","type":"date","settings_str":""}' +
    '],"items_count":42}]}}';

  // labels_colors is keyed by the label index; label 2 has no colour entry, label 1 no border
  SCHEMA_COLORS_JSON =
    '{"data":{"boards":[{"columns":[' +
    '{"id":"name","title":"Name","type":"name","settings_str":""},' +
    '{"id":"status","title":"Status","type":"status","settings_str":' +
      '"{\"labels\":{\"0\":\"Working on it\",\"1\":\"Done\",\"2\":\"Stuck\"},' +
      '\"labels_colors\":{\"0\":{\"color\":\"#fdab3d\",\"border\":\"#E99729\",\"var_name\":\"orange\"},' +
      '\"1\":{\"color\":\"#00c875\"}}}"},' +
    '{"id":"date","title":"Date","type":"date","settings_str":""}' +
    '],"items_count":3}]}}';

  // From a real board: monday.com writes the border of a dark label as the short "#000"
  SCHEMA_SHORT_HEX_JSON =
    '{"data":{"boards":[{"columns":[' +
    '{"id":"priority_1","title":"Priority","type":"status","settings_str":' +
      '"{\"done_colors\":[1],\"labels\":{\"7\":\"Low\",\"10\":\"Critical\"},' +
      '\"labels_positions_v2\":{\"7\":3,\"10\":0},' +
      '\"labels_colors\":{\"7\":{\"color\":\"#579bfc\",\"border\":\"#4387e8\",\"var_name\":\"bright-blue\"},' +
      '\"10\":{\"color\":\"#333333\",\"border\":\"#000\",\"var_name\":\"soft-black\"}}}"}' +
    '],"items_count":1}]}}';

  SCHEMA_TWO_STATUS_JSON =
    '{"data":{"boards":[{"columns":[' +
    '{"id":"status","title":"Status","type":"status","settings_str":' +
      '"{\"labels\":{\"0\":\"Todo\",\"1\":\"Done\"}}"},' +
    '{"id":"priority","title":"Priority","type":"status","settings_str":' +
      '"{\"labels\":{\"0\":\"Low\",\"1\":\"High\",\"2\":\"Critical\"}}"}' +
    '],"items_count":5}]}}';

{ TMondaySchemaTests }

procedure TMondaySchemaTests.Setup;
begin
  FTransport := TMockTransport.Create(SCHEMA_JSON);
  FConn      := TMondayConnection.Create(nil);
  FConn.Transport := FTransport;
  FSchema    := TMondayBoardSchema.Create(FConn);
end;

procedure TMondaySchemaTests.TearDown;
begin
  FSchema.Free;
  FConn.Free;
  FTransport := nil;
end;

procedure TMondaySchemaTests.GetColumns_ValidBoard_ReturnsThreeColumns;
begin
  Assert.AreEqual(3, Integer(Length(FSchema.GetColumns(BOARD_ID))));
end;

procedure TMondaySchemaTests.GetColumns_ValidBoard_MapsNameColumnToString;
var
  LCols: TArray<TMondayColumnDef>;
begin
  LCols := FSchema.GetColumns(BOARD_ID);
  Assert.AreEqual(Ord(ftWideString), Ord(LCols[0].FieldType));
end;

procedure TMondaySchemaTests.GetColumns_ValidBoard_MapsDateColumnToDate;
var
  LCols: TArray<TMondayColumnDef>;
begin
  LCols := FSchema.GetColumns(BOARD_ID);
  Assert.AreEqual(Ord(ftDate), Ord(LCols[2].FieldType));
end;

procedure TMondaySchemaTests.GetColumns_ValidBoard_TitleAndIdCorrect;
var
  LCols: TArray<TMondayColumnDef>;
begin
  LCols := FSchema.GetColumns(BOARD_ID);
  Assert.AreEqual('name',   LCols[0].Id);
  Assert.AreEqual('Name',   LCols[0].Title);
  Assert.AreEqual('status', LCols[1].Id);
  Assert.AreEqual('date',   LCols[2].Id);
end;

procedure TMondaySchemaTests.GetColumns_SecondCall_UsesCache;
begin
  FSchema.GetColumns(BOARD_ID);
  FSchema.GetColumns(BOARD_ID);
  Assert.AreEqual(1, FTransport.CallCount,
    'Second GetColumns call should hit cache — transport called only once');
end;

procedure TMondaySchemaTests.Invalidate_ClearsCache_RefetchesOnNextCall;
begin
  FSchema.GetColumns(BOARD_ID);
  FSchema.Invalidate(BOARD_ID);
  FSchema.GetColumns(BOARD_ID);
  Assert.AreEqual(2, FTransport.CallCount,
    'After Invalidate, GetColumns should re-fetch from transport');
end;

procedure TMondaySchemaTests.GetColumns_ApiError_RaisesEGraphQLError;
var
  LErrorTransport: IGraphQLTransport;
  LRaised:         Boolean;
begin
  LErrorTransport := TMockTransport.Create('{"errors":[{"message":"Board not found"}]}');
  FConn.Transport := LErrorTransport;
  LRaised := False;
  try
    FSchema.GetColumns(99999);
  except
    on E: EGraphQLError do LRaised := True;
  end;
  Assert.IsTrue(LRaised, 'Expected EGraphQLError when API returns an errors array');
end;

procedure TMondaySchemaTests.GetColumns_EmptyColumns_ReturnsEmpty;
var
  LEmptyTransport: IGraphQLTransport;
begin
  LEmptyTransport := TMockTransport.Create(
    '{"data":{"boards":[{"columns":[],"items_count":0}]}}');
  FConn.Transport := LEmptyTransport;
  Assert.AreEqual(0, Integer(Length(FSchema.GetColumns(BOARD_ID + 1))));
end;

procedure TMondaySchemaTests.GetColumnType_StatusColumn_ReturnsStatus;
begin
  Assert.AreEqual('status', FSchema.GetColumnType(BOARD_ID, 'status'));
end;

procedure TMondaySchemaTests.GetColumnType_DateColumn_ReturnsDate;
begin
  Assert.AreEqual('date', FSchema.GetColumnType(BOARD_ID, 'date'));
end;

procedure TMondaySchemaTests.GetColumnType_UnknownColumn_ReturnsEmpty;
begin
  Assert.AreEqual('', FSchema.GetColumnType(BOARD_ID, 'nonexistent'));
end;

procedure TMondaySchemaTests.GetStatusLabels_StatusColumn_ReturnsDoneLabel;
var
  LLabels: TDictionary<string, string>;
begin
  LLabels := FSchema.GetStatusLabels(BOARD_ID, 'status');
  Assert.IsNotNull(LLabels, 'Status column must have a label map');
  Assert.IsTrue(LLabels.ContainsKey('Done'), 'Label map must contain "Done"');
end;

procedure TMondaySchemaTests.GetStatusLabels_StatusColumn_ReturnsCorrectIndex;
var
  LLabels: TDictionary<string, string>;
  LIndex:  string;
begin
  LLabels := FSchema.GetStatusLabels(BOARD_ID, 'status');
  Assert.IsNotNull(LLabels);
  Assert.IsTrue(LLabels.TryGetValue('Done', LIndex), '"Done" must be in label map');
  Assert.AreEqual('1', LIndex, '"Done" must map to index "1"');
end;

procedure TMondaySchemaTests.GetStatusLabels_NonStatusColumn_ReturnsNil;
begin
  Assert.IsNull(FSchema.GetStatusLabels(BOARD_ID, 'date'),
    'Non-status column must return nil from GetStatusLabels');
end;

procedure TMondaySchemaTests.TryGetLabelColor_KnownLabel_ReturnsFillAndBorder;
var
  LTransport: TMockTransport;
  LConn:      TMondayConnection;
  LSchema:    TMondayBoardSchema;
  LColor:     TMondayLabelColor;
begin
  LTransport := TMockTransport.Create(SCHEMA_COLORS_JSON);
  LConn := TMondayConnection.Create(nil);
  LConn.Transport := LTransport;
  LSchema := TMondayBoardSchema.Create(LConn);
  try
    LSchema.GetColumns(BOARD_ID);
    Assert.IsTrue(LSchema.TryGetLabelColor(BOARD_ID, 'status', 'Working on it', LColor));
    Assert.AreEqual(Cardinal($FDAB3D), LColor.Fill);
    Assert.AreEqual(Cardinal($E99729), LColor.Border);
  finally
    LSchema.Free;
    LConn.Free;
  end;
end;

procedure TMondaySchemaTests.TryGetLabelColor_NoBorder_BorderEqualsFill;
var
  LTransport: TMockTransport;
  LConn:      TMondayConnection;
  LSchema:    TMondayBoardSchema;
  LColor:     TMondayLabelColor;
begin
  LTransport := TMockTransport.Create(SCHEMA_COLORS_JSON);
  LConn := TMondayConnection.Create(nil);
  LConn.Transport := LTransport;
  LSchema := TMondayBoardSchema.Create(LConn);
  try
    LSchema.GetColumns(BOARD_ID);
    Assert.IsTrue(LSchema.TryGetLabelColor(BOARD_ID, 'status', 'Done', LColor));
    Assert.AreEqual(Cardinal($00C875), LColor.Fill);
    Assert.AreEqual(LColor.Fill, LColor.Border);
  finally
    LSchema.Free;
    LConn.Free;
  end;
end;

procedure TMondaySchemaTests.TryGetLabelColor_ShortHexBorder_IsExpanded;
var
  LTransport: TMockTransport;
  LConn:      TMondayConnection;
  LSchema:    TMondayBoardSchema;
  LColor:     TMondayLabelColor;
begin
  LTransport := TMockTransport.Create(SCHEMA_SHORT_HEX_JSON);
  LConn := TMondayConnection.Create(nil);
  LConn.Transport := LTransport;
  LSchema := TMondayBoardSchema.Create(LConn);
  try
    LSchema.GetColumns(BOARD_ID);
    Assert.IsTrue(LSchema.TryGetLabelColor(BOARD_ID, 'priority_1', 'Critical', LColor));
    Assert.AreEqual(Cardinal($333333), LColor.Fill);
    Assert.AreEqual(Cardinal($000000), LColor.Border, '#000 means #000000, not "no border"');
    Assert.IsTrue(LSchema.TryGetLabelColor(BOARD_ID, 'priority_1', 'Low', LColor));
    Assert.AreEqual(Cardinal($4387E8), LColor.Border);
  finally
    LSchema.Free;
    LConn.Free;
  end;
end;

procedure TMondaySchemaTests.TryGetLabelColor_LabelWithoutColor_ReturnsFalse;
var
  LTransport: TMockTransport;
  LConn:      TMondayConnection;
  LSchema:    TMondayBoardSchema;
  LColor:     TMondayLabelColor;
begin
  LTransport := TMockTransport.Create(SCHEMA_COLORS_JSON);
  LConn := TMondayConnection.Create(nil);
  LConn.Transport := LTransport;
  LSchema := TMondayBoardSchema.Create(LConn);
  try
    LSchema.GetColumns(BOARD_ID);
    Assert.IsFalse(LSchema.TryGetLabelColor(BOARD_ID, 'status', 'Stuck', LColor),
      'a label with no labels_colors entry has no colour');
  finally
    LSchema.Free;
    LConn.Free;
  end;
end;

procedure TMondaySchemaTests.TryGetLabelColor_UnknownLabelOrColumn_ReturnsFalse;
var
  LTransport: TMockTransport;
  LConn:      TMondayConnection;
  LSchema:    TMondayBoardSchema;
  LColor:     TMondayLabelColor;
begin
  LTransport := TMockTransport.Create(SCHEMA_COLORS_JSON);
  LConn := TMondayConnection.Create(nil);
  LConn.Transport := LTransport;
  LSchema := TMondayBoardSchema.Create(LConn);
  try
    LSchema.GetColumns(BOARD_ID);
    Assert.IsFalse(LSchema.TryGetLabelColor(BOARD_ID, 'status', 'No such label', LColor));
    Assert.IsFalse(LSchema.TryGetLabelColor(BOARD_ID, 'date', 'Done', LColor), 'not a status column');
    Assert.IsFalse(LSchema.TryGetLabelColor(BOARD_ID, 'nope', 'Done', LColor));
  finally
    LSchema.Free;
    LConn.Free;
  end;
end;

procedure TMondaySchemaTests.TryGetLabelColor_BoardNotFetched_ReturnsFalseWithoutRequest;
var
  LColor: TMondayLabelColor;
begin
  // Used while painting: it must never trigger a schema request
  Assert.IsFalse(FSchema.TryGetLabelColor(BOARD_ID, 'status', 'Done', LColor));
  Assert.AreEqual(0, FTransport.CallCount);
end;

procedure TMondaySchemaTests.TryGetLabelColor_AfterInvalidate_ReturnsFalse;
var
  LTransport: TMockTransport;
  LConn:      TMondayConnection;
  LSchema:    TMondayBoardSchema;
  LColor:     TMondayLabelColor;
begin
  LTransport := TMockTransport.Create(SCHEMA_COLORS_JSON);
  LConn := TMondayConnection.Create(nil);
  LConn.Transport := LTransport;
  LSchema := TMondayBoardSchema.Create(LConn);
  try
    LSchema.GetColumns(BOARD_ID);
    Assert.IsTrue(LSchema.TryGetLabelColor(BOARD_ID, 'status', 'Done', LColor));
    LSchema.Invalidate(BOARD_ID);
    Assert.IsFalse(LSchema.TryGetLabelColor(BOARD_ID, 'status', 'Done', LColor));
  finally
    LSchema.Free;
    LConn.Free;
  end;
end;

procedure TMondaySchemaTests.FindStatusIndex_KnownLabel_ReturnsIndex;
begin
  Assert.AreEqual('1', FSchema.FindStatusIndex(BOARD_ID, 'status', 'Done'));
  Assert.AreEqual('0', FSchema.FindStatusIndex(BOARD_ID, 'status', 'Working on it'));
  Assert.AreEqual('2', FSchema.FindStatusIndex(BOARD_ID, 'status', 'Stuck'));
end;

procedure TMondaySchemaTests.FindStatusIndex_UnknownLabel_ReturnsEmpty;
begin
  Assert.AreEqual('', FSchema.FindStatusIndex(BOARD_ID, 'status', 'No such label'));
end;

procedure TMondaySchemaTests.FindStatusIndex_MultipleStatusColumns_IndependentMaps;
var
  LTransport: TMockTransport;
  LConn:      TMondayConnection;
  LSchema:    TMondayBoardSchema;
begin
  LTransport := TMockTransport.Create(SCHEMA_TWO_STATUS_JSON);
  LConn      := TMondayConnection.Create(nil);
  LSchema    := TMondayBoardSchema.Create(LConn);
  try
    LConn.Transport := LTransport;
    // 'status' column: Todo=0, Done=1
    Assert.AreEqual('1', LSchema.FindStatusIndex(BOARD_ID, 'status',   'Done'));
    Assert.AreEqual('0', LSchema.FindStatusIndex(BOARD_ID, 'status',   'Todo'));
    // 'priority' column: Low=0, High=1, Critical=2 — independent of 'status'
    Assert.AreEqual('1', LSchema.FindStatusIndex(BOARD_ID, 'priority', 'High'));
    Assert.AreEqual('2', LSchema.FindStatusIndex(BOARD_ID, 'priority', 'Critical'));
    Assert.AreEqual('',  LSchema.FindStatusIndex(BOARD_ID, 'priority', 'Done'),
      '"Done" must not appear in priority column');
  finally
    LSchema.Free;
    LConn.Free;
  end;
end;

procedure TMondaySchemaTests.Invalidate_ClearsLabelCache;
begin
  // Populate cache
  Assert.AreEqual('1', FSchema.FindStatusIndex(BOARD_ID, 'status', 'Done'));
  FSchema.Invalidate(BOARD_ID);
  // After invalidate, GetStatusLabels must trigger a re-fetch
  // (MockTransport always returns the same JSON so the result is the same,
  //  but this verifies no stale entry is served from cache without re-fetch)
  Assert.AreEqual(1, FTransport.CallCount, 'First call should have fetched once');
  FSchema.GetStatusLabels(BOARD_ID, 'status');  // triggers re-fetch
  Assert.AreEqual(2, FTransport.CallCount, 'Re-fetch should occur after Invalidate');
end;

procedure TMondaySchemaTests.GetColumns_WithinTTL_UsesCache;
begin
  FSchema.GetColumns(BOARD_ID, 60);
  // Backdate by 30 minutes — still within the 60-minute TTL
  FSchema.SetLastFetchTime(BOARD_ID, Now - 30 / (24 * 60));
  FSchema.GetColumns(BOARD_ID, 60);
  Assert.AreEqual(1, FTransport.CallCount,
    'Within TTL: second GetColumns must serve from cache (1 transport call total)');
end;

procedure TMondaySchemaTests.GetColumns_TTLElapsed_Refetches;
begin
  FSchema.GetColumns(BOARD_ID, 60);
  // Backdate by 61 minutes — TTL has elapsed
  FSchema.SetLastFetchTime(BOARD_ID, Now - 61 / (24 * 60));
  FSchema.GetColumns(BOARD_ID, 60);
  Assert.AreEqual(2, FTransport.CallCount,
    'After TTL: GetColumns must re-fetch from transport (2 calls total)');
end;

procedure TMondaySchemaTests.GetColumns_ZeroTTL_NeverExpires;
begin
  FSchema.GetColumns(BOARD_ID);
  // AMaxAgeMinutes = 0 (default) means never expire
  FSchema.SetLastFetchTime(BOARD_ID, Now - 9999 / (24 * 60));
  FSchema.GetColumns(BOARD_ID);  // 0 = never check age
  Assert.AreEqual(1, FTransport.CallCount,
    'AMaxAgeMinutes=0 must never invalidate the cache regardless of age');
end;

procedure TMondaySchemaTests.GetColumns_TTLIgnored_WhenCacheEmpty;
begin
  // TTL check must not crash when board has never been fetched (no entry in FFetchTimes)
  FSchema.GetColumns(BOARD_ID, 60);
  Assert.AreEqual(1, FTransport.CallCount,
    'First GetColumns with TTL must fetch normally when cache is empty');
end;

procedure TMondaySchemaTests.Invalidate_ClearsFetchTime;
begin
  FSchema.GetColumns(BOARD_ID, 1);
  FSchema.Invalidate(BOARD_ID);
  // Backdate is irrelevant — cache is gone; next call must fetch unconditionally
  FSchema.GetColumns(BOARD_ID, 1);
  Assert.AreEqual(2, FTransport.CallCount,
    'After Invalidate the fetch time is cleared; next call must re-fetch');
end;

initialization
  TDUnitX.RegisterTestFixture(TMondaySchemaTests);

end.
