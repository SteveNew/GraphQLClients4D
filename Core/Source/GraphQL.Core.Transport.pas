{*
 * GraphQL.Core.Transport
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * IGraphQLTransport — injectable HTTP seam; THTTPTransport (real) and TMockTransport (tests).
 *}

unit GraphQL.Core.Transport;

interface

uses
  System.SysUtils, System.Classes, System.JSON,
  System.Generics.Collections,
  System.Net.HttpClient, System.Net.URLClient,
  GraphQL.Core.Errors;

type
  TGraphQLRequest = record
    Query:     string;
    Variables: TJSONObject; // not owned — caller manages lifetime
  end;

  TGraphQLRawResponse = record
    StatusCode: Integer;
    Body:       string;
    Headers:    TArray<TPair<string, string>>;
  end;

  IGraphQLTransport = interface
    ['{11B204CC-62DB-40CC-B14A-2720EE610E39}']
    function Execute(const AEndpoint: string;
                     const AHeaders:  TArray<TPair<string, string>>;
                     const ARequest:  TGraphQLRequest): TGraphQLRawResponse;
  end;

  THTTPTransport = class(TInterfacedObject, IGraphQLTransport)
  private
    FTimeoutMs: Integer;
  public
    constructor Create(ATimeoutMs: Integer = 30000);
    function Execute(const AEndpoint: string;
                     const AHeaders:  TArray<TPair<string, string>>;
                     const ARequest:  TGraphQLRequest): TGraphQLRawResponse;
  end;

implementation

{ THTTPTransport }

constructor THTTPTransport.Create(ATimeoutMs: Integer);
begin
  inherited Create;
  FTimeoutMs := ATimeoutMs;
end;

function THTTPTransport.Execute(const AEndpoint: string;
                                const AHeaders:  TArray<TPair<string, string>>;
                                const ARequest:  TGraphQLRequest): TGraphQLRawResponse;
var
  LClient:   THTTPClient;
  LBody:     TStringStream;
  LResponse: IHTTPResponse;
  LPayload:  TJSONObject;
  LPair:     TPair<string, string>;
  LHeader:   TNameValuePair;
  I:         Integer;
begin
  LClient := THTTPClient.Create;
  try
    LClient.ResponseTimeout   := FTimeoutMs;
    LClient.ConnectionTimeout := FTimeoutMs;

    for LPair in AHeaders do
      LClient.CustomHeaders[LPair.Key] := LPair.Value;

    LPayload := TJSONObject.Create;
    try
      LPayload.AddPair('query', ARequest.Query);
      if ARequest.Variables <> nil then
        LPayload.AddPair('variables', ARequest.Variables.Clone as TJSONObject);
      LBody := TStringStream.Create(LPayload.ToJSON, TEncoding.UTF8);
    finally
      LPayload.Free;
    end;

    try
      try
        LResponse := LClient.Post(AEndpoint, LBody,
          nil, [TNameValuePair.Create('Content-Type', 'application/json')]);
      except
        on E: Exception do
          raise EGraphQLNetworkError.CreateFmt('HTTP transport failure: %s', [E.Message]);
      end;

      Result.StatusCode := LResponse.StatusCode;
      Result.Body       := LResponse.ContentAsString(TEncoding.UTF8);
      SetLength(Result.Headers, Length(LResponse.Headers));
      for I := 0 to Length(LResponse.Headers) - 1 do
      begin
        LHeader          := LResponse.Headers[I];
        Result.Headers[I]:= TPair<string, string>.Create(LHeader.Name, LHeader.Value);
      end;
    finally
      LBody.Free;
    end;
  finally
    LClient.Free;
  end;
end;

end.
