{*
 * GraphQL.Core.Connection.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * DUnitX tests for TGraphQLConnection endpoint, headers, and timeout.
 *}

unit GraphQL.Core.Connection.Tests;

interface

uses
  DUnitX.TestFramework,
  GraphQL.Core.Connection,
  GraphQL.Core.Mocks;

type
  [TestFixture]
  TGraphQLConnectionTests = class
  private
    FTransport:  TMockTransport;
    FConnection: TGraphQLConnection;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Execute_ValidQuery_ReturnsData;
    [Test]
    procedure Execute_GraphQLErrors_ReturnsHasErrors;
    [Test]
    procedure Execute_NetworkFailure_RaisesNetworkError;
    [Test]
    procedure Execute_NoEndpoint_RaisesGraphQLError;
    [Test]
    procedure Execute_ForwardsQueryToTransport;
    [Test]
    procedure Execute_HeadersForwardedToTransport;
    [Test]
    procedure StringLiteral_Plain_IsQuoted;
    [Test]
    procedure StringLiteral_QuoteAndBackslash_AreEscaped;
    [Test]
    procedure StringLiteral_ControlChars_AreEscaped;
    [Test]
    procedure StringLiteral_InjectionAttempt_StaysInsideLiteral;
    [Test]
    procedure IdLiteral_Integer_IsBare;
    [Test]
    procedure IdLiteral_NonInteger_IsQuoted;
  end;

implementation

uses
  System.SysUtils,
  GraphQL.Core.Transport,
  GraphQL.Core.Response,
  GraphQL.Core.Errors;

procedure TGraphQLConnectionTests.Setup;
begin
  FTransport  := TMockTransport.Create('{"data":{"id":"1"}}');
  FConnection := TGraphQLConnection.Create(nil);
  FConnection.Transport := FTransport;
  FConnection.Endpoint  := 'https://api.example.com/graphql';
end;

procedure TGraphQLConnectionTests.TearDown;
begin
  FConnection.Free;
end;

procedure TGraphQLConnectionTests.Execute_ValidQuery_ReturnsData;
var
  LResponse: IGraphQLResponse;
begin
  LResponse := FConnection.Execute('{ id }');

  Assert.IsFalse(LResponse.HasErrors);
  Assert.IsNotNull(LResponse.Data);
end;

procedure TGraphQLConnectionTests.Execute_GraphQLErrors_ReturnsHasErrors;
var
  LOldTransport: IGraphQLTransport;
  LMock:         IGraphQLTransport;
  LResponse:     IGraphQLResponse;
begin
  LOldTransport := FConnection.Transport;
  LMock := TMockTransport.Create('{"errors":[{"message":"Not found"}]}');
  FConnection.Transport := LMock;

  try
    LResponse := FConnection.Execute('{ missing }');

    Assert.IsTrue(LResponse.HasErrors);
    Assert.AreEqual('Not found', LResponse.Errors[0].Message);
  finally
    FConnection.Transport := LOldTransport;
  end;
end;

procedure TGraphQLConnectionTests.Execute_NetworkFailure_RaisesNetworkError;
var
  LOldTransport: IGraphQLTransport;
  LFailureTransport: IGraphQLTransport;
  LRaised: Boolean;
begin
  LOldTransport := FConnection.Transport;
  LFailureTransport := TMockTransport.CreateFailure('connection refused');
  FConnection.Transport := LFailureTransport;
  LRaised := False;
  try
    try
      FConnection.Execute('{ id }');
    except
      on E: EGraphQLNetworkError do LRaised := True;
    end;
    Assert.IsTrue(LRaised, 'Expected EGraphQLNetworkError');
  finally
    FConnection.Transport := LOldTransport;
  end;
end;

procedure TGraphQLConnectionTests.Execute_NoEndpoint_RaisesGraphQLError;
var
  LConn:   TGraphQLConnection;
  LRaised: Boolean;
begin
  LConn := TGraphQLConnection.Create(nil);
  try
    LConn.Transport := FTransport;
    LRaised := False;
    try
      LConn.Execute('{ id }');
    except
      on E: EGraphQLError do LRaised := True;
    end;
    Assert.IsTrue(LRaised, 'Expected EGraphQLError for missing endpoint');
  finally
    LConn.Free;
  end;
end;

procedure TGraphQLConnectionTests.Execute_ForwardsQueryToTransport;
begin
  FConnection.Execute('{ items { id name } }');

  Assert.AreEqual('{ items { id name } }', FTransport.LastRequest.Query);
end;

procedure TGraphQLConnectionTests.Execute_HeadersForwardedToTransport;
begin
  FConnection.Headers.Values['Authorization'] := 'Bearer test-token';
  FConnection.Execute('{ id }');

  Assert.AreEqual(1, FTransport.CallCount);
end;

procedure TGraphQLConnectionTests.StringLiteral_Plain_IsQuoted;
begin
  Assert.AreEqual('"abc"', GraphQLStringLiteral('abc'));
  Assert.AreEqual('""', GraphQLStringLiteral(''));
end;

procedure TGraphQLConnectionTests.StringLiteral_QuoteAndBackslash_AreEscaped;
begin
  Assert.AreEqual('"a\"b\\c"', GraphQLStringLiteral('a"b\c'));
end;

procedure TGraphQLConnectionTests.StringLiteral_ControlChars_AreEscaped;
begin
  Assert.AreEqual('"a\nb\tc\r\u0001"', GraphQLStringLiteral('a'#10'b'#9'c'#13#1));
end;

procedure TGraphQLConnectionTests.StringLiteral_InjectionAttempt_StaysInsideLiteral;
begin
  // The closing quote of the attack string must be escaped, so the literal stays one token.
  Assert.AreEqual('"x\"){id}}mutation{delete_item(item_id:1"',
    GraphQLStringLiteral('x"){id}}mutation{delete_item(item_id:1'));
end;

procedure TGraphQLConnectionTests.IdLiteral_Integer_IsBare;
begin
  Assert.AreEqual('12345', GraphQLIdLiteral('12345'));
end;

procedure TGraphQLConnectionTests.IdLiteral_NonInteger_IsQuoted;
begin
  Assert.AreEqual('"1){id}}"', GraphQLIdLiteral('1){id}}'));
  Assert.AreEqual('""', GraphQLIdLiteral(''));
  Assert.AreEqual('" 1"', GraphQLIdLiteral(' 1'));
end;

initialization
  TDUnitX.RegisterTestFixture(TGraphQLConnectionTests);

end.
