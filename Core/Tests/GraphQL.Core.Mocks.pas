{*
 * GraphQL.Core.Mocks
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * TMockTransport and TCapturingTransport — injectable test doubles for IGraphQLTransport.
 *}

unit GraphQL.Core.Mocks;

interface

uses
  System.SysUtils, System.JSON, System.Generics.Collections,
  GraphQL.Core.Transport,
  GraphQL.Core.Extractor,
  GraphQL.Core.Errors;

type
  TMockExtractor = class(TInterfacedObject, IGraphQLResponseExtractor)
  private
    FItemsJSON:  string;
    FCursor:     string;
    FTotalCount: Integer;
  public
    constructor Create(const AItemsJSON: string;
                       const ACursor: string = '';
                       ATotalCount: Integer = -1);
    function ExtractItems(AData: TJSONObject): TJSONArray;
    function ExtractCursor(AData: TJSONObject): string;
    function ExtractTotalCount(AData: TJSONObject): Integer;
  end;

  TMockTransport = class(TInterfacedObject, IGraphQLTransport)
  private
    FResponseBody:   string;
    FStatusCode:     Integer;
    FRaiseOnExecute: Boolean;
    FLastRequest:    TGraphQLRequest;
    FCallCount:      Integer;
  public
    constructor Create(const AResponseBody: string; AStatusCode: Integer = 200);
    constructor CreateFailure(const AErrorMessage: string);
    function Execute(const AEndpoint: string;
                     const AHeaders:  TArray<TPair<string, string>>;
                     const ARequest:  TGraphQLRequest): TGraphQLRawResponse;
    property LastRequest: TGraphQLRequest read FLastRequest;
    property CallCount:   Integer         read FCallCount;
  end;

implementation

{ TMockExtractor }

constructor TMockExtractor.Create(const AItemsJSON, ACursor: string;
                                   ATotalCount: Integer);
begin
  inherited Create;
  FItemsJSON  := AItemsJSON;
  FCursor     := ACursor;
  FTotalCount := ATotalCount;
end;

function TMockExtractor.ExtractItems(AData: TJSONObject): TJSONArray;
begin
  Result := TJSONObject.ParseJSONValue(FItemsJSON) as TJSONArray;
end;

function TMockExtractor.ExtractCursor(AData: TJSONObject): string;
begin
  Result := FCursor;
end;

function TMockExtractor.ExtractTotalCount(AData: TJSONObject): Integer;
begin
  Result := FTotalCount;
end;

{ TMockTransport }

constructor TMockTransport.Create(const AResponseBody: string; AStatusCode: Integer);
begin
  inherited Create;
  FResponseBody := AResponseBody;
  FStatusCode   := AStatusCode;
end;

constructor TMockTransport.CreateFailure(const AErrorMessage: string);
begin
  inherited Create;
  FRaiseOnExecute := True;
  FResponseBody   := AErrorMessage;
end;

function TMockTransport.Execute(const AEndpoint: string;
                                const AHeaders:  TArray<TPair<string, string>>;
                                const ARequest:  TGraphQLRequest): TGraphQLRawResponse;
begin
  Inc(FCallCount);
  FLastRequest := ARequest;
  if FRaiseOnExecute then
    raise EGraphQLNetworkError.Create(FResponseBody);
  Result.StatusCode := FStatusCode;
  Result.Body       := FResponseBody;
  Result.Headers    := [];
end;

end.
