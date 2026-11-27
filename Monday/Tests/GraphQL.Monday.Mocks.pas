{*
 * GraphQL.Monday.Mocks
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * Monday-layer test doubles and shared fixtures for DUnitX test suites.
 *}

unit GraphQL.Monday.Mocks;

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  GraphQL.Core.Transport;

type
  // Captures endpoint and headers per call; returns a configurable sequence of responses.
  // If calls exceed configured responses, the last response repeats.
  TCapturingTransport = class(TInterfacedObject, IGraphQLTransport)
  private
    FResponses:    TArray<TGraphQLRawResponse>;
    FCallCount:    Integer;
    FLastEndpoint: string;
    FLastHeaders:  TArray<TPair<string, string>>;
    FLastRequest:  TGraphQLRequest;
  public
    constructor Create;
    procedure AddResponse(const ABody: string; AStatusCode: Integer = 200);
    function Execute(const AEndpoint: string;
                     const AHeaders: TArray<TPair<string, string>>;
                     const ARequest: TGraphQLRequest): TGraphQLRawResponse;
    function LastHeader(const AName: string): string;
    property CallCount:    Integer         read FCallCount;
    property LastEndpoint: string          read FLastEndpoint;
    property LastRequest:  TGraphQLRequest read FLastRequest;
  end;

implementation

{ TCapturingTransport }

constructor TCapturingTransport.Create;
begin
  inherited Create;
end;

procedure TCapturingTransport.AddResponse(const ABody: string; AStatusCode: Integer);
var
  R: TGraphQLRawResponse;
begin
  R.StatusCode := AStatusCode;
  R.Body       := ABody;
  R.Headers    := [];
  FResponses   := FResponses + [R];
end;

function TCapturingTransport.Execute(const AEndpoint: string;
  const AHeaders: TArray<TPair<string, string>>;
  const ARequest: TGraphQLRequest): TGraphQLRawResponse;
begin
  FLastEndpoint := AEndpoint;
  FLastHeaders  := AHeaders;
  FLastRequest  := ARequest;
  if Length(FResponses) = 0 then
  begin
    Result.StatusCode := 200;
    Result.Body       := '{"data":{}}';
    Result.Headers    := [];
  end
  else if FCallCount < Length(FResponses) then
    Result := FResponses[FCallCount]
  else
    Result := FResponses[High(FResponses)];
  Inc(FCallCount);
end;

function TCapturingTransport.LastHeader(const AName: string): string;
var
  LPair: TPair<string, string>;
begin
  Result := '';
  for LPair in FLastHeaders do
    if SameText(LPair.Key, AName) then
      Exit(LPair.Value);
end;

end.
