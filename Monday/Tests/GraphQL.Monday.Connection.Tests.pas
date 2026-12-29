{*
 * GraphQL.Monday.Connection.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * DUnitX tests for TMondayConnection auth, retry, and board discovery.
 *}

unit GraphQL.Monday.Connection.Tests;

interface

uses
  DUnitX.TestFramework,
  GraphQL.Monday.Connection,
  GraphQL.Monday.Mocks;

type
  // Subclass with zero-delay retries so 429 tests run instantly
  TFastMondayConnection = class(TMondayConnection)
  protected
    function RetryDelayMs(AAttempt: Integer): Integer; override;
  end;

  [TestFixture]
  TMondayConnectionTests = class
  private
    FConn:    TFastMondayConnection;
    FCapture: TCapturingTransport;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure ApiToken_SetsAuthorizationHeader;
    [Test]
    procedure ApiToken_SetsApiVersionHeader;
    [Test]
    procedure ApiToken_ClearedToEmpty_RemovesAuthorizationHeader;
    [Test]
    procedure Execute_UsesFixedEndpoint;
    [Test]
    procedure Execute_SendsAuthorizationHeader;
    [Test]
    procedure Execute_SendsApiVersionHeader;
    [Test]
    procedure ApiVersion_DefaultsTo202610;
    [Test]
    procedure Execute_429WithHtmlBody_IsStillARateLimit;
    [Test]
    procedure Execute_429_AllRetries_RaisesRateLimitError;
    [Test]
    procedure Execute_429_AllRetries_CallsTransport3Times;
    [Test]
    procedure Execute_ParsesComplexityBudgetUsed;
    // Connected / Boards
    [Test]
    procedure Connected_Default_IsFalse;
    [Test]
    procedure Connected_Default_BoardsIsEmpty;
    [Test]
    procedure Connected_True_NoToken_RemainsDisconnected;
    [Test]
    procedure Connected_True_ParsesBoardList;
    [Test]
    procedure Connected_SetFalse_ClearsBoards;
    [Test]
    procedure SetApiToken_WhenConnected_Disconnects;
  end;

implementation

uses
  System.SysUtils,
  GraphQL.Monday.Errors;

{ TFastMondayConnection }

function TFastMondayConnection.RetryDelayMs(AAttempt: Integer): Integer;
begin
  Result := 0;
end;

{ TMondayConnectionTests }

procedure TMondayConnectionTests.Setup;
begin
  FCapture      := TCapturingTransport.Create;
  FConn         := TFastMondayConnection.Create(nil);
  FConn.Transport := FCapture;
end;

procedure TMondayConnectionTests.TearDown;
begin
  FConn.Free;
  FCapture := nil;  // freed by interface release inside FConn.Free
end;

procedure TMondayConnectionTests.ApiToken_SetsAuthorizationHeader;
begin
  FConn.ApiToken := 'my-secret-token';
  Assert.AreEqual('my-secret-token', FConn.Headers.Values['Authorization']);
end;

procedure TMondayConnectionTests.ApiToken_ClearedToEmpty_RemovesAuthorizationHeader;
begin
  FConn.ApiToken := 'old-token';
  FConn.ApiToken := '';
  FCapture.AddResponse('{"data":{}}');
  FConn.Execute('{ id }');
  Assert.AreEqual('', FCapture.LastHeader('Authorization'),
    'A cleared token must not keep being sent');
end;

procedure TMondayConnectionTests.ApiToken_SetsApiVersionHeader;
begin
  FConn.ApiToken := 'any-token';
  Assert.AreEqual(MONDAY_API_VERSION, FConn.Headers.Values['API-Version']);
end;

procedure TMondayConnectionTests.Execute_UsesFixedEndpoint;
begin
  FCapture.AddResponse('{"data":{}}');
  FConn.Execute('{ id }');
  Assert.AreEqual(MONDAY_ENDPOINT, FCapture.LastEndpoint);
end;

procedure TMondayConnectionTests.Execute_SendsAuthorizationHeader;
begin
  FConn.ApiToken := 'Bearer my-key';
  FCapture.AddResponse('{"data":{}}');
  FConn.Execute('{ id }');
  Assert.AreEqual('Bearer my-key', FCapture.LastHeader('Authorization'));
end;

procedure TMondayConnectionTests.Execute_SendsApiVersionHeader;
begin
  FCapture.AddResponse('{"data":{}}');
  FConn.Execute('{ id }');
  Assert.AreEqual(MONDAY_API_VERSION, FCapture.LastHeader('API-Version'));
end;

procedure TMondayConnectionTests.ApiVersion_DefaultsTo202610;
begin
  Assert.AreEqual('2026-10', FConn.ApiVersion);
end;

procedure TMondayConnectionTests.Execute_429WithHtmlBody_IsStillARateLimit;
begin
  FCapture.AddResponse('<html>Too Many Requests</html>', 429);
  Assert.WillRaise(procedure begin FConn.Execute('{ id }'); end, EMondayRateLimitError);
  Assert.AreEqual(3, FCapture.CallCount);
end;

procedure TMondayConnectionTests.Execute_429_AllRetries_RaisesRateLimitError;
var
  LRaised: Boolean;
begin
  FCapture.AddResponse('{"errors":[{"message":"Rate limit exceeded"}]}', 429);
  LRaised := False;
  try
    FConn.Execute('{ id }');
  except
    on E: EMondayRateLimitError do LRaised := True;
  end;
  Assert.IsTrue(LRaised, 'Expected EMondayRateLimitError after 3 retries');
end;

procedure TMondayConnectionTests.Execute_429_AllRetries_CallsTransport3Times;
begin
  FCapture.AddResponse('{"errors":[{"message":"Rate limit exceeded"}]}', 429);
  try
    FConn.Execute('{ id }');
  except
    on EMondayRateLimitError do ;
  end;
  Assert.AreEqual(3, FCapture.CallCount);
end;

procedure TMondayConnectionTests.Execute_ParsesComplexityBudgetUsed;
begin
  FCapture.AddResponse('{"data":{"complexity":{"after":9500000}}}');
  FConn.Execute('{ complexity { after } }');
  Assert.AreEqual(9500000, FConn.ComplexityBudgetUsed);
end;

procedure TMondayConnectionTests.Connected_Default_IsFalse;
begin
  Assert.IsFalse(FConn.Connected);
end;

procedure TMondayConnectionTests.Connected_Default_BoardsIsEmpty;
begin
  Assert.AreEqual(0, Integer(Length(FConn.Boards)));
end;

procedure TMondayConnectionTests.Connected_True_NoToken_RemainsDisconnected;
begin
  FConn.Connected := True;
  Assert.IsFalse(FConn.Connected);
  Assert.AreEqual(0, Integer(Length(FConn.Boards)));
end;

procedure TMondayConnectionTests.Connected_True_ParsesBoardList;
begin
  FConn.ApiToken := 'test-token';
  FCapture.AddResponse(
    '{"data":{"boards":[{"id":"111","name":"Alpha"},{"id":"222","name":"Beta"}]}}');
  FConn.Connected := True;
  Assert.IsTrue(FConn.Connected);
  Assert.AreEqual(2, Integer(Length(FConn.Boards)));
  Assert.AreEqual(Int64(111), FConn.Boards[0].Id);
  Assert.AreEqual('Alpha',    FConn.Boards[0].Name);
  Assert.AreEqual(Int64(222), FConn.Boards[1].Id);
  Assert.AreEqual('Beta',     FConn.Boards[1].Name);
end;

procedure TMondayConnectionTests.Connected_SetFalse_ClearsBoards;
begin
  FConn.ApiToken := 'test-token';
  FCapture.AddResponse(
    '{"data":{"boards":[{"id":"111","name":"Alpha"}]}}');
  FConn.Connected := True;
  FConn.Connected := False;
  Assert.IsFalse(FConn.Connected);
  Assert.AreEqual(0, Integer(Length(FConn.Boards)));
end;

procedure TMondayConnectionTests.SetApiToken_WhenConnected_Disconnects;
begin
  FConn.ApiToken := 'token-one';
  FCapture.AddResponse(
    '{"data":{"boards":[{"id":"111","name":"Alpha"}]}}');
  FConn.Connected := True;
  Assert.IsTrue(FConn.Connected);
  FConn.ApiToken := 'token-two';
  Assert.IsFalse(FConn.Connected);
  Assert.AreEqual(0, Integer(Length(FConn.Boards)));
end;

initialization
  TDUnitX.RegisterTestFixture(TMondayConnectionTests);

end.
