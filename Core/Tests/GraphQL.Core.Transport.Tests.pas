{*
 * GraphQL.Core.Transport.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * DUnitX tests for THTTPTransport request formatting and error handling.
 *}

unit GraphQL.Core.Transport.Tests;

interface

uses
  DUnitX.TestFramework, System.Generics.Collections;

type
  [TestFixture]
  TGraphQLResponseParseTests = class
  public
    [Test]
    procedure Parse_ValidDataResponse_ExposesDataNode;
    [Test]
    procedure Parse_ErrorResponse_HasErrorsTrue;
    [Test]
    procedure Parse_BothDataAndErrors_ExposesAll;
    [Test]
    procedure Parse_InvalidJSON_RaisesResponseError;
    [Test]
    procedure Parse_MultipleErrors_ConcatenatesErrorMessage;
    [Test]
    procedure RawHeader_KnownHeader_ReturnsValue;
    [Test]
    procedure RawHeader_UnknownHeader_ReturnsEmpty;
  end;

implementation

uses
  System.SysUtils,
  GraphQL.Core.Transport,
  GraphQL.Core.Response,
  GraphQL.Core.Errors;

function MakeRaw(const ABody: string; AStatus: Integer = 200): TGraphQLRawResponse;
begin
  Result.StatusCode := AStatus;
  Result.Body       := ABody;
  Result.Headers    := [];
end;

function MakeRawWithHeader(const ABody, AKey, AValue: string): TGraphQLRawResponse;
begin
  Result.StatusCode := 200;
  Result.Body       := ABody;
  Result.Headers    := [TPair<string, string>.Create(AKey, AValue)];
end;

{ TGraphQLResponseParseTests }

procedure TGraphQLResponseParseTests.Parse_ValidDataResponse_ExposesDataNode;
var
  LResp: IGraphQLResponse;
begin
  LResp := ParseGraphQLResponse(MakeRaw('{"data":{"id":"1","name":"Test"}}'));

  Assert.IsFalse(LResp.HasErrors);
  Assert.IsNotNull(LResp.Data);
  Assert.AreEqual('1', LResp.Data.GetValue<string>('id'));
end;

procedure TGraphQLResponseParseTests.Parse_ErrorResponse_HasErrorsTrue;
var
  LResp: IGraphQLResponse;
begin
  LResp := ParseGraphQLResponse(
    MakeRaw('{"errors":[{"message":"Board not found","path":["boards"]}]}'));

  Assert.IsTrue(LResp.HasErrors);
  Assert.AreEqual(1, Integer(Length(LResp.Errors)));
  Assert.AreEqual('Board not found', LResp.Errors[0].Message);
end;

procedure TGraphQLResponseParseTests.Parse_BothDataAndErrors_ExposesAll;
var
  LResp: IGraphQLResponse;
begin
  LResp := ParseGraphQLResponse(
    MakeRaw('{"data":{"id":"1"},"errors":[{"message":"Partial failure"}]}'));

  Assert.IsTrue(LResp.HasErrors);
  Assert.IsNotNull(LResp.Data);
end;

procedure TGraphQLResponseParseTests.Parse_InvalidJSON_RaisesResponseError;
var
  LRaised: Boolean;
begin
  LRaised := False;
  try
    ParseGraphQLResponse(MakeRaw('not json'));
  except
    on E: EGraphQLResponseError do LRaised := True;
  end;
  Assert.IsTrue(LRaised, 'Expected EGraphQLResponseError');
end;

procedure TGraphQLResponseParseTests.Parse_MultipleErrors_ConcatenatesErrorMessage;
var
  LResp: IGraphQLResponse;
begin
  LResp := ParseGraphQLResponse(
    MakeRaw('{"errors":[{"message":"First"},{"message":"Second"}]}'));

  Assert.AreEqual('First; Second', LResp.ErrorMessage);
end;

procedure TGraphQLResponseParseTests.RawHeader_KnownHeader_ReturnsValue;
var
  LResp: IGraphQLResponse;
begin
  LResp := ParseGraphQLResponse(
    MakeRawWithHeader('{"data":{}}', 'X-RateLimit-Remaining', '42'));

  Assert.AreEqual('42', LResp.RawHeader('X-RateLimit-Remaining'));
end;

procedure TGraphQLResponseParseTests.RawHeader_UnknownHeader_ReturnsEmpty;
var
  LResp: IGraphQLResponse;
begin
  LResp := ParseGraphQLResponse(MakeRaw('{"data":{}}'));

  Assert.AreEqual('', LResp.RawHeader('X-Missing'));
end;

initialization
  TDUnitX.RegisterTestFixture(TGraphQLResponseParseTests);

end.
