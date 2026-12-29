{*
 * GraphQL.Core.ApplyUpdates.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * DUnitX tests for TGraphQLDataSet.ApplyUpdates and OnUpdateError.
 *}

unit GraphQL.Core.ApplyUpdates.Tests;

interface

uses
  DUnitX.TestFramework,
  GraphQL.Core.DataSet,
  GraphQL.Core.Delta,
  GraphQL.Core.Connection,
  GraphQL.Core.Extractor,
  GraphQL.Core.Response,
  GraphQL.Core.Transport,
  System.Generics.Collections,
  GraphQL.Core.Mocks;

type
  // Fails every request whose query contains FailMarker; succeeds otherwise.
  TSelectiveFailTransport = class(TInterfacedObject, IGraphQLTransport)
  private
    FFailMarker: string;
    FCallCount:  Integer;
  public
    constructor Create(const AFailMarker: string);
    function Execute(const AEndpoint: string;
                     const AHeaders: TArray<TPair<string, string>>;
                     const ARequest: TGraphQLRequest): TGraphQLRawResponse;
    property FailMarker: string  read FFailMarker write FFailMarker;
    property CallCount:  Integer read FCallCount;
  end;

  // Subclass that captures what BuildMutation receives and returns a configurable string
  TCapturingDataSet = class(TGraphQLDataSet)
  private
    FLastDelta:              TGraphQLDelta;
    FMutationToReturn:       string;
    FBuildMutationCallCount: Integer;
    FMutationPerRow:         Boolean;
    FAppliedCount:           Integer;
    FLastAppliedOperation:   TGraphQLOperation;
  protected
    procedure DefineFields; override;
    function  BuildQuery(const ACursor: string): string; override;
    function  BuildMutation(const ADelta: TGraphQLDelta): TArray<string>; override;
    procedure DoMutationApplied(const ADelta: TGraphQLDelta;
                                AMutationIndex: Integer;
                                const AResponse: IGraphQLResponse); override;
  public
    // When True, BuildMutation returns 'mutation { row_<id> }' so a transport can
    // single out one row.
    property MutationPerRow:         Boolean       write FMutationPerRow;
    property AppliedCount:           Integer       read FAppliedCount;
    property LastAppliedOperation:   TGraphQLOperation read FLastAppliedOperation;
    property LastDelta:              TGraphQLDelta read FLastDelta;
    property MutationToReturn:       string        write FMutationToReturn;
    property BuildMutationCallCount: Integer       read FBuildMutationCallCount;
  end;

  [TestFixture]
  TApplyUpdatesTests = class
  private
    FTransport:    TMockTransport;
    FConnection:   TGraphQLConnection;
    FDataSet:      TCapturingDataSet;
    FErrorFired:   Boolean;
    FErrorMessage: string;
    FErrorAction:  TGraphQLUpdateErrorAction;
    procedure HandleUpdateError(Sender: TObject;
                                const ADelta: TGraphQLDelta;
                                AMutationIndex: Integer;
                                const AError: string;
                                var AAction: TGraphQLUpdateErrorAction);
    procedure OpenWithItems(const AItemsJSON: string = '[]');
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure ApplyUpdates_NoChanges_ReturnsZero;
    [Test]
    procedure ApplyUpdates_Update_CallsBuildMutation;
    [Test]
    procedure ApplyUpdates_Update_SendsMutationToTransport;
    [Test]
    procedure ApplyUpdates_AllSucceed_CommitsUpdates;
    [Test]
    procedure ApplyUpdates_GraphQLError_FiresOnUpdateError;
    [Test]
    procedure ApplyUpdates_SkipAction_ReturnsErrorCount;
    [Test]
    procedure ApplyUpdates_AbortAction_Reraises;
    [Test]
    procedure ApplyUpdates_ExceedsMaxErrors_Raises;
    [Test]
    procedure ApplyUpdates_Append_DeltaHasGoInsert;
    [Test]
    procedure ApplyUpdates_Delete_DeltaHasGoDelete;
    [Test]
    procedure ApplyUpdates_ChangedField_InFieldChanges;
    [Test]
    procedure ApplyUpdates_KeyField_InKeyFields;
    [Test]
    procedure ApplyUpdates_PartialFailure_OnlyFailedRowStaysPending;
    [Test]
    procedure ApplyUpdates_PartialFailure_RetryResendsOnlyFailedRow;
    [Test]
    procedure ApplyUpdates_Success_CallsDoMutationApplied;
    [Test]
    procedure ApplyUpdates_NegativeMaxErrors_NeverStopsOnErrors;
    [Test]
    procedure NavigatorCommand_ApplyUpdates_UsesGraphQLApplyUpdates;
    [Test]
    procedure NavigatorCommand_ApplyUpdates_EnabledOnlyWhenPending;
  end;

implementation

uses
  System.SysUtils, Data.DB,
  GraphQL.Core.Errors;

{ TCapturingDataSet }

procedure TCapturingDataSet.DefineFields;
begin
  AddGraphQLField('id',   'ID',     ftString,  20,  True);
  AddGraphQLField('name', 'String', ftString,  255, False);
  AddGraphQLField('age',  'Int',    ftInteger, 0,   False);
end;

function TCapturingDataSet.BuildQuery(const ACursor: string): string;
begin
  Result := '{ items { id name age } }';
end;

function TCapturingDataSet.BuildMutation(const ADelta: TGraphQLDelta): TArray<string>;
begin
  FLastDelta := ADelta;
  Inc(FBuildMutationCallCount);
  if FMutationPerRow then
    Result := ['mutation { row_' + string(ADelta.KeyFields[0].NewValue) + ' }']
  else
    Result := [FMutationToReturn];
end;

procedure TCapturingDataSet.DoMutationApplied(const ADelta: TGraphQLDelta;
  AMutationIndex: Integer; const AResponse: IGraphQLResponse);
begin
  Inc(FAppliedCount);
  FLastAppliedOperation := ADelta.Operation;
end;

{ TSelectiveFailTransport }

constructor TSelectiveFailTransport.Create(const AFailMarker: string);
begin
  inherited Create;
  FFailMarker := AFailMarker;
end;

function TSelectiveFailTransport.Execute(const AEndpoint: string;
  const AHeaders: TArray<TPair<string, string>>;
  const ARequest: TGraphQLRequest): TGraphQLRawResponse;
begin
  Inc(FCallCount);
  Result.StatusCode := 200;
  Result.Headers    := [];
  if (FFailMarker <> '') and ARequest.Query.Contains(FFailMarker) then
    Result.Body := '{"errors":[{"message":"boom"}]}'
  else
    Result.Body := '{"data":{}}';
end;

{ TApplyUpdatesTests }

procedure TApplyUpdatesTests.Setup;
begin
  FTransport  := TMockTransport.Create('{"data":{}}');
  FConnection := TGraphQLConnection.Create(nil);
  FConnection.Transport := FTransport;
  FConnection.Endpoint  := 'https://api.test.com/graphql';
  FDataSet := TCapturingDataSet.Create(nil);
  FDataSet.Connection       := FConnection;
  FDataSet.CachedUpdates    := True;
  FDataSet.MutationToReturn := 'mutation { noop }';
  FErrorFired   := False;
  FErrorMessage := '';
  FErrorAction  := TGraphQLUpdateErrorAction.uaSkip;
end;

procedure TApplyUpdatesTests.TearDown;
begin
  if FDataSet.Active then FDataSet.Close;
  FDataSet.Free;
  FConnection.Free;
end;

procedure TApplyUpdatesTests.HandleUpdateError(Sender: TObject;
  const ADelta: TGraphQLDelta; AMutationIndex: Integer;
  const AError: string; var AAction: TGraphQLUpdateErrorAction);
begin
  FErrorFired   := True;
  FErrorMessage := AError;
  AAction       := FErrorAction;
end;

procedure TApplyUpdatesTests.OpenWithItems(const AItemsJSON: string);
var
  LExtractor: IGraphQLResponseExtractor;
begin
  LExtractor := TMockExtractor.Create(AItemsJSON, '', -1);
  FDataSet.ResponseExtractor := LExtractor;
  FDataSet.Open;
end;

procedure TApplyUpdatesTests.ApplyUpdates_NoChanges_ReturnsZero;
begin
  OpenWithItems('[]');
  Assert.AreEqual(0, FDataSet.ApplyUpdates(0));
  Assert.AreEqual(0, FDataSet.BuildMutationCallCount);
end;

procedure TApplyUpdatesTests.ApplyUpdates_Update_CallsBuildMutation;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Updated';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual(1, FDataSet.BuildMutationCallCount);
  Assert.AreEqual(TGraphQLOperation.goUpdate, FDataSet.LastDelta.Operation);
end;

procedure TApplyUpdatesTests.ApplyUpdates_Update_SendsMutationToTransport;
begin
  FDataSet.MutationToReturn := 'mutation { update_item }';
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Changed';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual('mutation { update_item }', FTransport.LastRequest.Query);
end;

procedure TApplyUpdatesTests.ApplyUpdates_AllSucceed_CommitsUpdates;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Changed';
  FDataSet.Post;
  Assert.IsTrue(FDataSet.UpdatesPending, 'Expected pending updates before ApplyUpdates');
  FDataSet.ApplyUpdates(0);
  Assert.IsFalse(FDataSet.UpdatesPending, 'Expected updates committed after success');
end;

procedure TApplyUpdatesTests.ApplyUpdates_GraphQLError_FiresOnUpdateError;
var
  LErrorTransport: IGraphQLTransport;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Changed';
  FDataSet.Post;
  LErrorTransport := TMockTransport.Create('{"errors":[{"message":"Forbidden"}]}');
  FConnection.Transport := LErrorTransport;
  FDataSet.OnUpdateError := HandleUpdateError;
  FDataSet.ApplyUpdates(10);
  Assert.IsTrue(FErrorFired, 'Expected OnUpdateError to fire');
  Assert.AreEqual('Forbidden', FErrorMessage);
end;

procedure TApplyUpdatesTests.ApplyUpdates_SkipAction_ReturnsErrorCount;
var
  LErrorTransport: IGraphQLTransport;
  LResult:         Integer;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Changed';
  FDataSet.Post;
  LErrorTransport := TMockTransport.Create('{"errors":[{"message":"err"}]}');
  FConnection.Transport := LErrorTransport;
  FDataSet.OnUpdateError := HandleUpdateError;
  FErrorAction := TGraphQLUpdateErrorAction.uaSkip;
  LResult := FDataSet.ApplyUpdates(10);
  Assert.AreEqual(1, LResult);
end;

procedure TApplyUpdatesTests.ApplyUpdates_AbortAction_Reraises;
var
  LErrorTransport: IGraphQLTransport;
  LRaised:         Boolean;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Changed';
  FDataSet.Post;
  LErrorTransport := TMockTransport.Create('{"errors":[{"message":"Forbidden"}]}');
  FConnection.Transport := LErrorTransport;
  FDataSet.OnUpdateError := HandleUpdateError;
  FErrorAction := TGraphQLUpdateErrorAction.uaAbort;
  LRaised := False;
  try
    FDataSet.ApplyUpdates(10);
  except
    on E: EGraphQLResponseError do LRaised := True;
  end;
  Assert.IsTrue(LRaised, 'Expected EGraphQLResponseError for uaAbort');
end;

procedure TApplyUpdatesTests.ApplyUpdates_ExceedsMaxErrors_Raises;
var
  LErrorTransport: IGraphQLTransport;
  LRaised:         Boolean;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Changed';
  FDataSet.Post;
  LErrorTransport := TMockTransport.Create('{"errors":[{"message":"err"}]}');
  FConnection.Transport := LErrorTransport;
  LRaised := False;
  try
    FDataSet.ApplyUpdates(0);  // 1 error > 0 max → raises
  except
    on E: EGraphQLError do LRaised := True;
  end;
  Assert.IsTrue(LRaised, 'Expected EGraphQLError when max errors exceeded');
end;

procedure TApplyUpdatesTests.ApplyUpdates_Append_DeltaHasGoInsert;
begin
  OpenWithItems('[]');
  FDataSet.Append;
  FDataSet.FieldByName('id').AsString    := '99';
  FDataSet.FieldByName('name').AsString  := 'New';
  FDataSet.FieldByName('age').AsInteger  := 0;
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual(TGraphQLOperation.goInsert, FDataSet.LastDelta.Operation);
end;

procedure TApplyUpdatesTests.ApplyUpdates_Delete_DeltaHasGoDelete;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Delete;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual(TGraphQLOperation.goDelete, FDataSet.LastDelta.Operation);
end;

procedure TApplyUpdatesTests.ApplyUpdates_ChangedField_InFieldChanges;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Bob';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual(1, Integer(Length(FDataSet.LastDelta.FieldChanges)));
  Assert.AreEqual('name', FDataSet.LastDelta.FieldChanges[0].FieldName);
  Assert.AreEqual('Bob', string(FDataSet.LastDelta.FieldChanges[0].NewValue));
end;

procedure TApplyUpdatesTests.ApplyUpdates_KeyField_InKeyFields;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  // Explicitly mark 'id' as a key field via ProviderFlags
  FDataSet.FieldByName('id').ProviderFlags := [pfInKey];
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Updated';
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.IsTrue(Length(FDataSet.LastDelta.KeyFields) > 0, 'Expected id in KeyFields');
  Assert.AreEqual('id', FDataSet.LastDelta.KeyFields[0].FieldName);
end;

procedure TApplyUpdatesTests.ApplyUpdates_PartialFailure_OnlyFailedRowStaysPending;
var
  LTransport: TSelectiveFailTransport;
  LIntf:      IGraphQLTransport;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30},{"id":"2","name":"Bob","age":25}]');
  FDataSet.MutationPerRow := True;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'A2';
  FDataSet.Post;
  FDataSet.Next;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'B2';
  FDataSet.Post;

  LTransport := TSelectiveFailTransport.Create('row_2');
  LIntf := LTransport;
  FConnection.Transport := LIntf;
  Assert.AreEqual(1, FDataSet.ApplyUpdates(10));

  Assert.AreEqual(1, FDataSet.ChangeCount,
    'Row 1 was accepted by the server and must no longer be pending');
  Assert.IsTrue(FDataSet.UpdatesPending, 'Failed row 2 must stay pending');
end;

procedure TApplyUpdatesTests.ApplyUpdates_PartialFailure_RetryResendsOnlyFailedRow;
var
  LTransport: TSelectiveFailTransport;
  LIntf:      IGraphQLTransport;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30},{"id":"2","name":"Bob","age":25}]');
  FDataSet.MutationPerRow := True;
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'A2';
  FDataSet.Post;
  FDataSet.Next;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'B2';
  FDataSet.Post;

  LTransport := TSelectiveFailTransport.Create('row_2');
  LIntf := LTransport;
  FConnection.Transport := LIntf;
  FDataSet.ApplyUpdates(10);
  Assert.AreEqual(2, LTransport.CallCount, 'First pass sends both rows');

  LTransport.FailMarker := '';
  Assert.AreEqual(0, FDataSet.ApplyUpdates(10));
  Assert.AreEqual(3, LTransport.CallCount,
    'Retry must send only the row that failed, not row 1 again');
  Assert.IsFalse(FDataSet.UpdatesPending);
end;

procedure TApplyUpdatesTests.ApplyUpdates_Success_CallsDoMutationApplied;
begin
  OpenWithItems('[]');
  FDataSet.Append;
  FDataSet.FieldByName('id').AsString   := '99';
  FDataSet.FieldByName('name').AsString := 'New';
  FDataSet.FieldByName('age').AsInteger := 1;
  FDataSet.Post;
  FDataSet.ApplyUpdates(0);
  Assert.AreEqual(1, FDataSet.AppliedCount);
  Assert.AreEqual(TGraphQLOperation.goInsert, FDataSet.LastAppliedOperation);
end;

procedure TApplyUpdatesTests.ApplyUpdates_NegativeMaxErrors_NeverStopsOnErrors;
var
  LTransport: IGraphQLTransport;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Changed';
  FDataSet.Post;
  LTransport := TMockTransport.Create('{"errors":[{"message":"err"}]}');
  FConnection.Transport := LTransport;
  Assert.AreEqual(1, FDataSet.ApplyUpdates(-1), 'Negative max must not raise');
  Assert.IsTrue(FDataSet.UpdatesPending, 'Failed row stays pending');
end;

procedure TApplyUpdatesTests.NavigatorCommand_ApplyUpdates_UsesGraphQLApplyUpdates;
var
  LCommands: IDataSetCommandSupport;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Changed';
  FDataSet.Post;
  // This is exactly what TDBNavigator's Apply Updates button does (MaxErrors = -1)
  Assert.IsTrue(Supports(FDataSet, IDataSetCommandSupport, LCommands));
  LCommands.ExecuteCommand(sApplyUpdatesDataSetCommand, [-1]);
  Assert.AreEqual(1, FDataSet.BuildMutationCallCount, 'BuildMutation must be called');
  Assert.AreEqual('mutation { noop }', FTransport.LastRequest.Query,
    'The mutation must reach the transport');
  Assert.IsFalse(FDataSet.UpdatesPending);
end;

procedure TApplyUpdatesTests.NavigatorCommand_ApplyUpdates_EnabledOnlyWhenPending;
var
  LCommands: IDataSetCommandSupport;
begin
  OpenWithItems('[{"id":"1","name":"Alice","age":30}]');
  Supports(FDataSet, IDataSetCommandSupport, LCommands);
  Assert.IsFalse(dcEnabled in LCommands.GetCommandStates(sApplyUpdatesDataSetCommand));
  FDataSet.First;
  FDataSet.Edit;
  FDataSet.FieldByName('name').AsString := 'Changed';
  FDataSet.Post;
  Assert.IsTrue(dcEnabled in LCommands.GetCommandStates(sApplyUpdatesDataSetCommand));
end;

initialization
  TDUnitX.RegisterTestFixture(TApplyUpdatesTests);

end.
