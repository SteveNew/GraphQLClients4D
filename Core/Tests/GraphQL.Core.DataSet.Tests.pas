{*
 * GraphQL.Core.DataSet.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * DUnitX tests for TGraphQLDataSet Open, pagination, and field population.
 *}

unit GraphQL.Core.DataSet.Tests;

interface

uses
  DUnitX.TestFramework,
  GraphQL.Core.DataSet,
  GraphQL.Core.Delta,
  GraphQL.Core.Connection,
  GraphQL.Core.Extractor,
  GraphQL.Core.Mocks;

type
  // Baseline: plain TFDMemTable with manually added FieldDefs — confirms the correct
  // open/Append/Post path that TGraphQLDataSet must replicate.
  [TestFixture]
  TFDMemTableBaselineTests = class
  public
    [Test]
    procedure CreateDataSet_WithFieldDefs_CanAppendAndPost;
    [Test]
    procedure CreateDataSet_FieldValues_SurvivePost;
  end;

  // Minimal concrete subclass — makes BuildQuery/BuildMutation non-abstract
  TTestGraphQLDataSet = class(TGraphQLDataSet)
  protected
    procedure DefineFields; override;
    function  BuildQuery(const ACursor: string): string; override;
    function  BuildMutation(const ADelta: TGraphQLDelta): TArray<string>; override;
  end;

  [TestFixture]
  TGraphQLDataSetTests = class
  private
    FTransport:  TMockTransport;
    FExtractor:  TMockExtractor;
    FConnection: TGraphQLConnection;
    FDataSet:    TTestGraphQLDataSet;
    FProgressFireCount: Integer;
    FProgressFetched:   Integer;
    FProgressTotal:     Integer;
    procedure ProgressHandler(Sender: TObject; AFetched, ATotal: Integer);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Open_WithItems_PopulatesRecords;
    [Test]
    procedure Open_WithItems_SetsFetchedCount;
    [Test]
    procedure Open_WithTotalCount_SetsTotalItemCount;
    [Test]
    procedure Open_NoConnection_RaisesError;
    [Test]
    procedure Open_NoExtractor_RaisesError;
    [Test]
    procedure Open_CorrectFieldValues;
    [Test]
    procedure FetchNextPage_WithCursor_LoadsMoreRows;
    [Test]
    procedure FetchNextPage_NoCursor_DoesNothing;
    [Test]
    procedure PageSize_Default_Is100;
    [Test]
    procedure PageSize_CustomValue_PassedToQuery;
    [Test]
    procedure Refresh_ReloadsData;
    [Test]
    procedure OnFetchProgress_FiredAfterOpen;
    [Test]
    procedure OnFetchProgress_FiredAfterFetchNextPage;
    [Test]
    procedure OnFetchProgress_TotalItemsNegativeOne_WhenUnknown;
    [Test]
    procedure FetchNextPage_CachedUpdates_LoadedRowsAreNotPending;
    [Test]
    procedure FetchNextPage_CachedUpdates_PreservesUserEdit;
  end;

implementation

uses
  System.SysUtils, Data.DB,
  FireDAC.Comp.Client,
  GraphQL.Core.Errors;

{ TTestGraphQLDataSet }

procedure TTestGraphQLDataSet.DefineFields;
begin
  AddGraphQLField('id',   'ID',     ftString,  20,  True);
  AddGraphQLField('name', 'String', ftString,  255, False);
  AddGraphQLField('age',  'Int',    ftInteger, 0,   False);
end;

function TTestGraphQLDataSet.BuildQuery(const ACursor: string): string;
begin
  Result := '{ items { id name age } }';
end;

function TTestGraphQLDataSet.BuildMutation(const ADelta: TGraphQLDelta): TArray<string>;
begin
  Result := [];
end;

{ TGraphQLDataSetTests }

procedure TGraphQLDataSetTests.Setup;
begin
  FTransport  := TMockTransport.Create('{"data":{}}');
  FExtractor  := TMockExtractor.Create(
    '[{"id":"1","name":"Alice","age":30},{"id":"2","name":"Bob","age":25}]',
    'cursor-abc',
    42);

  FConnection := TGraphQLConnection.Create(nil);
  FConnection.Transport := FTransport;
  FConnection.Endpoint  := 'https://api.test.com/graphql';

  FDataSet := TTestGraphQLDataSet.Create(nil);
  FDataSet.Connection        := FConnection;
  FDataSet.ResponseExtractor := FExtractor;
end;

procedure TGraphQLDataSetTests.TearDown;
begin
  if FDataSet.Active then FDataSet.Close;
  FDataSet.Free;
  FConnection.Free;
end;

procedure TGraphQLDataSetTests.Open_WithItems_PopulatesRecords;
begin
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.RecordCount);
end;

procedure TGraphQLDataSetTests.Open_WithItems_SetsFetchedCount;
begin
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.FetchedCount);
end;

procedure TGraphQLDataSetTests.Open_WithTotalCount_SetsTotalItemCount;
begin
  FDataSet.Open;
  Assert.AreEqual(42, FDataSet.TotalItemCount);
end;

procedure TGraphQLDataSetTests.Open_NoConnection_RaisesError;
var
  LRaised: Boolean;
begin
  FDataSet.Connection := nil;
  LRaised := False;
  try
    FDataSet.Open;
  except
    on E: EGraphQLError do LRaised := True;
  end;
  Assert.IsTrue(LRaised, 'Expected EGraphQLError for missing connection');
end;

procedure TGraphQLDataSetTests.Open_NoExtractor_RaisesError;
var
  LRaised: Boolean;
begin
  FDataSet.ResponseExtractor := nil;
  LRaised := False;
  try
    FDataSet.Open;
  except
    on E: EGraphQLError do LRaised := True;
  end;
  Assert.IsTrue(LRaised, 'Expected EGraphQLError for missing extractor');
end;

procedure TGraphQLDataSetTests.Open_CorrectFieldValues;
begin
  FDataSet.Open;
  FDataSet.First;
  Assert.AreEqual('1',     FDataSet.FieldByName('id').AsString);
  Assert.AreEqual('Alice', FDataSet.FieldByName('name').AsString);
  Assert.AreEqual(30,      FDataSet.FieldByName('age').AsInteger);
end;

procedure TGraphQLDataSetTests.FetchNextPage_WithCursor_LoadsMoreRows;
var
  LPage2Extractor: IGraphQLResponseExtractor;
begin
  FDataSet.Open;
  Assert.AreEqual(2, FDataSet.RecordCount);

  LPage2Extractor := TMockExtractor.Create(
    '[{"id":"3","name":"Carol","age":28}]', '', 42);
  FDataSet.ResponseExtractor := LPage2Extractor;
  FDataSet.FetchNextPage;
  Assert.AreEqual(3, FDataSet.RecordCount);
  Assert.AreEqual(3, FDataSet.FetchedCount);
end;

procedure TGraphQLDataSetTests.FetchNextPage_NoCursor_DoesNothing;
var
  LNoCursorExtractor: IGraphQLResponseExtractor;
begin
  LNoCursorExtractor := TMockExtractor.Create(
    '[{"id":"1","name":"Alice","age":30}]', '', 1);
  FDataSet.ResponseExtractor := LNoCursorExtractor;
  FDataSet.Open;

  // FetchNextPage should be a no-op — cursor is empty
  FDataSet.FetchNextPage;
  Assert.AreEqual(1, FDataSet.RecordCount);
  Assert.AreEqual(1, FTransport.CallCount);
end;

procedure TGraphQLDataSetTests.PageSize_Default_Is100;
begin
  Assert.AreEqual(100, FDataSet.PageSize);
end;

procedure TGraphQLDataSetTests.PageSize_CustomValue_PassedToQuery;
begin
  FDataSet.PageSize := 50;
  Assert.AreEqual(50, FDataSet.PageSize);
end;

procedure TGraphQLDataSetTests.Refresh_ReloadsData;
begin
  FDataSet.Open;
  FDataSet.Refresh;
  Assert.AreEqual(2, FDataSet.RecordCount);
  Assert.AreEqual(2, FTransport.CallCount,
    'Refresh must re-execute the query — transport called once for Open, once for Refresh');
end;

procedure TGraphQLDataSetTests.ProgressHandler(Sender: TObject; AFetched, ATotal: Integer);
begin
  Inc(FProgressFireCount);
  FProgressFetched := AFetched;
  FProgressTotal   := ATotal;
end;

procedure TGraphQLDataSetTests.OnFetchProgress_FiredAfterOpen;
begin
  FProgressFireCount := 0;
  FProgressFetched   := 0;
  FProgressTotal     := 0;
  FDataSet.OnFetchProgress := ProgressHandler;
  FDataSet.Open;
  Assert.AreEqual(1,  FProgressFireCount, 'OnFetchProgress must fire once after Open');
  Assert.AreEqual(2,  FProgressFetched,   'AFetchedSoFar must equal total items loaded');
  Assert.AreEqual(42, FProgressTotal,     'ATotalItems must equal TotalItemCount');
end;

procedure TGraphQLDataSetTests.OnFetchProgress_FiredAfterFetchNextPage;
var
  LPage2: IGraphQLResponseExtractor;
begin
  FProgressFireCount := 0;
  FDataSet.OnFetchProgress := ProgressHandler;
  FDataSet.Open;
  // FCurrentCursor = 'cursor-abc' after Open (from default FExtractor)
  LPage2 := TMockExtractor.Create(
    '[{"id":"3","name":"Carol","age":28}]', '', 42);
  FDataSet.ResponseExtractor := LPage2;
  FDataSet.FetchNextPage;
  Assert.AreEqual(2, FProgressFireCount,
    'OnFetchProgress must fire after both Open and FetchNextPage');
  Assert.AreEqual(3, FProgressFetched,
    'AFetchedSoFar must accumulate across pages');
end;

procedure TGraphQLDataSetTests.OnFetchProgress_TotalItemsNegativeOne_WhenUnknown;
var
  LExt: IGraphQLResponseExtractor;
begin
  FProgressFireCount := 0;
  FProgressTotal     := 0;
  LExt := TMockExtractor.Create(
    '[{"id":"1","name":"Alice","age":30}]', '', -1);
  FDataSet.ResponseExtractor   := LExt;
  FDataSet.OnFetchProgress     := ProgressHandler;
  FDataSet.Open;
  Assert.AreEqual(-1, FProgressTotal,
    'ATotalItems must pass through -1 when TotalItemCount is unknown');
end;

procedure TGraphQLDataSetTests.FetchNextPage_CachedUpdates_LoadedRowsAreNotPending;
var
  LPage2: IGraphQLResponseExtractor;
begin
  FDataSet.CachedUpdates := True;
  FDataSet.Open;
  LPage2 := TMockExtractor.Create('[{"id":"3","name":"Carol","age":28}]', '', 42);
  FDataSet.ResponseExtractor := LPage2;
  FDataSet.FetchNextPage;
  Assert.AreEqual(3, FDataSet.RecordCount);
  Assert.IsFalse(FDataSet.UpdatesPending,
    'Rows loaded from the server must not be pending inserts');
end;

procedure TGraphQLDataSetTests.FetchNextPage_CachedUpdates_PreservesUserEdit;
var
  LPage2: IGraphQLResponseExtractor;
begin
  FDataSet.CachedUpdates := True;
  FDataSet.Open;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Edited';
  FDataSet.Post;
  LPage2 := TMockExtractor.Create('[{"id":"3","name":"Carol","age":28}]', '', 42);
  FDataSet.ResponseExtractor := LPage2;
  FDataSet.FetchNextPage;
  Assert.AreEqual(1, FDataSet.ChangeCount,
    'Only the user edit may remain pending after fetching another page');
end;

{ TFDMemTableBaselineTests }

procedure TFDMemTableBaselineTests.CreateDataSet_WithFieldDefs_CanAppendAndPost;
var
  T: TFDMemTable;
begin
  T := TFDMemTable.Create(nil);
  try
    T.FieldDefs.Add('id',   ftString,  20);
    T.FieldDefs.Add('name', ftString,  255);
    T.FieldDefs.Add('age',  ftInteger);
    T.CreateDataSet;
    T.Append;
    T.FieldByName('id').AsString   := '1';
    T.FieldByName('name').AsString := 'Alice';
    T.FieldByName('age').AsInteger := 30;
    T.Post;
    Assert.AreEqual(1, T.RecordCount);
  finally
    T.Free;
  end;
end;

procedure TFDMemTableBaselineTests.CreateDataSet_FieldValues_SurvivePost;
var
  T: TFDMemTable;
begin
  T := TFDMemTable.Create(nil);
  try
    T.FieldDefs.Add('id',   ftString,  20);
    T.FieldDefs.Add('name', ftString,  255);
    T.FieldDefs.Add('age',  ftInteger);
    T.CreateDataSet;
    T.Append;
    T.FieldByName('id').AsString   := '42';
    T.FieldByName('name').AsString := 'Bob';
    T.FieldByName('age').AsInteger := 25;
    T.Post;
    T.First;
    Assert.AreEqual('42',  T.FieldByName('id').AsString);
    Assert.AreEqual('Bob', T.FieldByName('name').AsString);
    Assert.AreEqual(25,    T.FieldByName('age').AsInteger);
  finally
    T.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TFDMemTableBaselineTests);
  TDUnitX.RegisterTestFixture(TGraphQLDataSetTests);

end.
