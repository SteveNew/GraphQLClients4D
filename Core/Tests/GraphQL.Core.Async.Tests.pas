{*
 * GraphQL.Core.Async.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * OpenAsync: which thread sees what, and what happens when something goes away mid-load.
 *}

unit GraphQL.Core.Async.Tests;

interface

uses
  System.Classes, System.SysUtils, System.SyncObjs, System.Diagnostics, System.Generics.Collections,
  Data.DB,
  DUnitX.TestFramework,
  GraphQL.Core.Transport,
  GraphQL.Core.Connection,
  GraphQL.Core.Query,
  GraphQL.Core.Errors;

type
  // Holds every request until Release, so a test can act while the load is running
  TGateTransport = class(TInterfacedObject, IGraphQLTransport)
  private
    FGate:     TEvent;
    FEntered:  TEvent;
    FAnswered: Integer;
    FBody:     string;
  public
    constructor Create;
    destructor  Destroy; override;
    function Execute(const AEndpoint: string;
                     const AHeaders:  TArray<TPair<string, string>>;
                     const ARequest:  TGraphQLRequest): TGraphQLRawResponse;
    procedure Release;
    procedure ReleaseAfter(AMilliseconds: Integer);
    function  WaitUntilEntered: Boolean;
    property Answered: Integer read FAnswered;
    property Body: string read FBody write FBody;
  end;

  [TestFixture]
  TGraphQLAsyncTests = class
  private
    FTransport:       TGateTransport;
    FTransportRef:    IGraphQLTransport;
    FConnection:      TGraphQLConnection;
    FDataSet:         TGraphQLQuery;
    FSource:          TDataSource;
    FCompleted:       Integer;
    FAfterOpen:       Integer;
    FError:           string;
    FOffMainThread:   TList<string>;   // what was called on another thread
    FInAfterOpen:     TEvent;
    FLeaveAfterOpen:  TEvent;
    procedure NoteThread(const AWhat: string);
    procedure HandleComplete(Sender: TObject; const AError: string);
    procedure HandleAfterOpen(Sender: TObject; const AError: string);
    procedure HandleProgress(Sender: TObject; AFetchedSoFar, ATotalItems: Integer);
    procedure HandleStateChange(Sender: TObject);
    procedure HandleDataChange(Sender: TObject; Field: TField);
    procedure PumpUntilCompleted;
    procedure PumpFor(AMilliseconds: Integer);
    procedure HoldInAfterOpen(ADataSet: TDataSet);
  public
    [Setup]    procedure Setup;
    [TearDown] procedure TearDown;

    [Test] procedure OpenAsync_LoadsRows_AndCallsBackOnTheMainThread;
    [Test] procedure OpenAsync_BoundDataSource_IsOnlyNotifiedOnTheMainThread;
    [Test] procedure OpenAsync_Progress_IsReportedOnTheMainThread;
    [Test] procedure OpenAsync_Failure_ReportsTheMessageAndEnablesControls;
    [Test] procedure Free_WhileLoading_WaitsForTheLoadAndSkipsTheCallbacks;
    [Test] procedure FreeConnection_WhileLoading_WaitsForTheLoad;
    [Test] procedure OpenAsync_Twice_Raises;
    [Test] procedure Open_WhileLoading_Raises;
    [Test] procedure Close_WhileLoading_Raises;
  end;

implementation

const
  ROWS_BODY = '{"data":{"rows":[{"id":"a1"},{"id":"b2"}]}}';

{ TGateTransport }

constructor TGateTransport.Create;
begin
  inherited Create;
  FGate    := TEvent.Create(nil, True, False, '');
  FEntered := TEvent.Create(nil, True, False, '');
  FBody    := ROWS_BODY;
end;

destructor TGateTransport.Destroy;
begin
  FEntered.Free;
  FGate.Free;
  inherited;
end;

function TGateTransport.Execute(const AEndpoint: string;
  const AHeaders: TArray<TPair<string, string>>; const ARequest: TGraphQLRequest): TGraphQLRawResponse;
begin
  FEntered.SetEvent;
  FGate.WaitFor(5000);
  Result.StatusCode := 200;
  Result.Body       := FBody;
  Result.Headers    := [];
  TInterlocked.Increment(FAnswered);
end;

procedure TGateTransport.Release;
begin
  FGate.SetEvent;
end;

procedure TGateTransport.ReleaseAfter(AMilliseconds: Integer);
begin
  TThread.CreateAnonymousThread(
    procedure
    begin
      Sleep(AMilliseconds);
      FGate.SetEvent;
    end).Start;
end;

function TGateTransport.WaitUntilEntered: Boolean;
begin
  Result := FEntered.WaitFor(5000) = wrSignaled;
end;

{ TGraphQLAsyncTests }

procedure TGraphQLAsyncTests.Setup;
begin
  FTransport    := TGateTransport.Create;
  FTransportRef := FTransport;
  FConnection   := TGraphQLConnection.Create(nil);
  FConnection.Endpoint  := 'http://test';
  FConnection.Transport := FTransportRef;
  FDataSet := TGraphQLQuery.Create(nil);
  FDataSet.Connection := FConnection;
  FDataSet.Query.Text := 'query{x}';
  FDataSet.ItemsPath  := 'rows';
  FSource := TDataSource.Create(nil);
  FCompleted     := 0;
  FAfterOpen     := 0;
  FError         := '';
  FOffMainThread := TList<string>.Create;
  FInAfterOpen    := TEvent.Create(nil, True, False, '');
  FLeaveAfterOpen := TEvent.Create(nil, True, False, '');
end;

procedure TGraphQLAsyncTests.TearDown;
begin
  FTransport.Release;
  FLeaveAfterOpen.SetEvent;
  FreeAndNil(FDataSet);
  FreeAndNil(FSource);
  FreeAndNil(FConnection);
  PumpFor(20);
  FTransportRef := nil;
  FreeAndNil(FOffMainThread);
  FreeAndNil(FInAfterOpen);
  FreeAndNil(FLeaveAfterOpen);
end;

// The standard AfterOpen runs inside the load, with the dataset already active
procedure TGraphQLAsyncTests.HoldInAfterOpen(ADataSet: TDataSet);
begin
  FInAfterOpen.SetEvent;
  FLeaveAfterOpen.WaitFor(5000);
end;

procedure TGraphQLAsyncTests.NoteThread(const AWhat: string);
begin
  if TThread.CurrentThread.ThreadID <> MainThreadID then
    FOffMainThread.Add(AWhat);
end;

procedure TGraphQLAsyncTests.HandleComplete(Sender: TObject; const AError: string);
begin
  NoteThread('completion callback');
  FError := AError;
  Inc(FCompleted);
end;

procedure TGraphQLAsyncTests.HandleAfterOpen(Sender: TObject; const AError: string);
begin
  NoteThread('OnAfterOpen');
  Inc(FAfterOpen);
end;

procedure TGraphQLAsyncTests.HandleProgress(Sender: TObject; AFetchedSoFar, ATotalItems: Integer);
begin
  NoteThread('OnFetchProgress ' + IntToStr(AFetchedSoFar));
  FError := FError + 'progress ' + IntToStr(AFetchedSoFar) + ';';
end;

procedure TGraphQLAsyncTests.HandleStateChange(Sender: TObject);
begin
  NoteThread('OnStateChange');
end;

procedure TGraphQLAsyncTests.HandleDataChange(Sender: TObject; Field: TField);
begin
  NoteThread('OnDataChange');
end;

// A console program has no message loop: CheckSynchronize runs what was queued
procedure TGraphQLAsyncTests.PumpUntilCompleted;
var
  LWatch: TStopwatch;
begin
  LWatch := TStopwatch.StartNew;
  while (FCompleted = 0) and (LWatch.ElapsedMilliseconds < 5000) do
    CheckSynchronize(10);
  Assert.AreEqual(1, FCompleted, 'the completion callback never ran');
end;

procedure TGraphQLAsyncTests.PumpFor(AMilliseconds: Integer);
var
  LWatch: TStopwatch;
begin
  LWatch := TStopwatch.StartNew;
  while LWatch.ElapsedMilliseconds < AMilliseconds do
    CheckSynchronize(5);
end;

procedure TGraphQLAsyncTests.OpenAsync_LoadsRows_AndCallsBackOnTheMainThread;
begin
  FDataSet.OnAfterOpen := HandleAfterOpen;
  FTransport.Release;
  FDataSet.OpenAsync(HandleComplete);
  PumpUntilCompleted;
  Assert.AreEqual('', FError);
  Assert.AreEqual(2, Integer(FDataSet.RecordCount));
  Assert.AreEqual(1, FAfterOpen);
  Assert.AreEqual('', string.Join(', ', FOffMainThread.ToArray));
end;

procedure TGraphQLAsyncTests.OpenAsync_BoundDataSource_IsOnlyNotifiedOnTheMainThread;
begin
  FSource.DataSet       := FDataSet;
  FSource.OnStateChange := HandleStateChange;
  FSource.OnDataChange  := HandleDataChange;
  FTransport.Release;
  FDataSet.OpenAsync(HandleComplete);
  PumpUntilCompleted;
  Assert.AreEqual('', string.Join(', ', FOffMainThread.ToArray));
  Assert.IsTrue(FSource.State = dsBrowse, 'the data source must see the open dataset afterwards');
  Assert.IsFalse(FDataSet.ControlsDisabled);
end;

procedure TGraphQLAsyncTests.OpenAsync_Progress_IsReportedOnTheMainThread;
begin
  FDataSet.OnFetchProgress := HandleProgress;
  FTransport.Release;
  FDataSet.OpenAsync(HandleComplete);
  PumpUntilCompleted;
  PumpFor(20);
  Assert.AreEqual('', string.Join(', ', FOffMainThread.ToArray));
end;

procedure TGraphQLAsyncTests.OpenAsync_Failure_ReportsTheMessageAndEnablesControls;
begin
  FTransport.Body := '{"errors":[{"message":"no such thing"}]}';
  FTransport.Release;
  FDataSet.OpenAsync(HandleComplete);
  PumpUntilCompleted;
  Assert.IsTrue(FError.Contains('no such thing'), FError);
  Assert.IsFalse(FDataSet.ControlsDisabled);
  Assert.AreEqual('', string.Join(', ', FOffMainThread.ToArray));
end;

procedure TGraphQLAsyncTests.Free_WhileLoading_WaitsForTheLoadAndSkipsTheCallbacks;
begin
  FDataSet.OpenAsync(HandleComplete);
  Assert.IsTrue(FTransport.WaitUntilEntered);
  FTransport.ReleaseAfter(100);
  FreeAndNil(FDataSet);
  Assert.AreEqual(1, FTransport.Answered, 'Free returned while the request was still running');
  PumpFor(50);
  Assert.AreEqual(0, FCompleted, 'nobody to call back for a freed dataset');
end;

procedure TGraphQLAsyncTests.FreeConnection_WhileLoading_WaitsForTheLoad;
begin
  FDataSet.OpenAsync(HandleComplete);
  Assert.IsTrue(FTransport.WaitUntilEntered);
  FTransport.ReleaseAfter(100);
  FreeAndNil(FConnection);
  Assert.AreEqual(1, FTransport.Answered, 'Free returned while the request was still running');
  PumpUntilCompleted;
  Assert.AreEqual('', FError);
  Assert.IsNull(FDataSet.Connection);
  Assert.AreEqual(2, Integer(FDataSet.RecordCount));
  Assert.IsFalse(FDataSet.ControlsDisabled);
end;

procedure TGraphQLAsyncTests.OpenAsync_Twice_Raises;
begin
  FDataSet.OpenAsync(HandleComplete);
  Assert.IsTrue(FTransport.WaitUntilEntered);
  Assert.WillRaise(procedure begin FDataSet.OpenAsync; end, EGraphQLError);
  FTransport.Release;
  PumpUntilCompleted;
end;

procedure TGraphQLAsyncTests.Open_WhileLoading_Raises;
begin
  FDataSet.OpenAsync(HandleComplete);
  Assert.IsTrue(FTransport.WaitUntilEntered);
  Assert.WillRaise(procedure begin FDataSet.Open; end, EGraphQLError);
  FTransport.Release;
  PumpUntilCompleted;
end;

procedure TGraphQLAsyncTests.Close_WhileLoading_Raises;
begin
  FDataSet.AfterOpen := HoldInAfterOpen;
  FTransport.Release;
  FDataSet.OpenAsync(HandleComplete);
  Assert.IsTrue(FInAfterOpen.WaitFor(5000) = wrSignaled);
  Assert.WillRaise(procedure begin FDataSet.Close; end, EGraphQLError);
  FLeaveAfterOpen.SetEvent;
  PumpUntilCompleted;
  FDataSet.Close;
  Assert.IsFalse(FDataSet.Active, 'closing works again once the load is over');
end;

initialization
  TDUnitX.RegisterTestFixture(TGraphQLAsyncTests);

end.
