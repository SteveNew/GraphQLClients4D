{*
 * GraphQL.Core.Connection
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * TGraphQLConnection — TComponent wrapping endpoint, headers, and timeout for a GraphQL API.
 *}

unit GraphQL.Core.Connection;

interface

uses
  System.Classes, System.SysUtils, System.JSON,
  System.Generics.Collections,
  GraphQL.Core.Transport,
  GraphQL.Core.Response,
  GraphQL.Core.Errors;

// Returns AValue as a quoted GraphQL string literal ("..."), escaping backslash,
// double quote and control characters. Use it for every user/server-supplied
// value interpolated into a hand-built query string.
function GraphQLStringLiteral(const AValue: string): string;

// Returns AValue as a GraphQL ID literal: bare when it is a plain integer,
// otherwise a quoted string literal. Never lets raw text into the query.
function GraphQLIdLiteral(const AValue: string): string;

type
  TGraphQLConnection = class(TComponent)
  private
    FEndpoint:  string;
    FHeaders:   TStringList;
    FTransport: IGraphQLTransport;
    FTimeout:   Integer;
    FLoadWaiters: TList<TNotifyEvent>;   // datasets loading on a background thread
    function GetHeaders: TStrings;
    function BuildHeaderArray: TArray<TPair<string, string>>;
    function GetOrCreateTransport: IGraphQLTransport;
  protected
    // Turns the raw HTTP answer into a response. A status of 300 or higher raises
    // EGraphQLNetworkError, unless the body carries a GraphQL errors[] array.
    function ParseResponse(const ARaw: TGraphQLRawResponse): IGraphQLResponse; virtual;
  public
    constructor Create(AOwner: TComponent); override;
    destructor  Destroy; override;
    // Waits for the datasets that are loading through this connection
    procedure BeforeDestruction; override;
    // Used by datasets around a background load (main thread only): AWait must block until
    // the load has ended and then remove itself.
    procedure AddLoadWaiter(AWait: TNotifyEvent);
    procedure RemoveLoadWaiter(AWait: TNotifyEvent);
    function Execute(const AQuery: string;
                     AVariables: TJSONObject = nil): IGraphQLResponse; virtual;
    property Transport: IGraphQLTransport read FTransport write FTransport;
  published
    property Endpoint: string  read FEndpoint  write FEndpoint;
    property Headers:  TStrings read GetHeaders;
    property Timeout:  Integer  read FTimeout   write FTimeout default 30000;
  end;

implementation

function GraphQLStringLiteral(const AValue: string): string;
var
  LBuilder: TStringBuilder;
  C:        Char;
begin
  LBuilder := TStringBuilder.Create;
  try
    LBuilder.Append('"');
    for C in AValue do
      case C of
        '"':  LBuilder.Append('\"');
        '\':  LBuilder.Append('\\');
        #8:   LBuilder.Append('\b');
        #9:   LBuilder.Append('\t');
        #10:  LBuilder.Append('\n');
        #12:  LBuilder.Append('\f');
        #13:  LBuilder.Append('\r');
      else
        if C < #32 then
          LBuilder.Append('\u').Append(IntToHex(Ord(C), 4))
        else
          LBuilder.Append(C);
      end;
    LBuilder.Append('"');
    Result := LBuilder.ToString;
  finally
    LBuilder.Free;
  end;
end;

function GraphQLIdLiteral(const AValue: string): string;
var
  LNum: Int64;
begin
  if TryStrToInt64(AValue, LNum) and (IntToStr(LNum) = AValue) then
    Result := AValue
  else
    Result := GraphQLStringLiteral(AValue);
end;

{ TGraphQLConnection }

constructor TGraphQLConnection.Create(AOwner: TComponent);
begin
  inherited;
  FHeaders     := TStringList.Create;
  FLoadWaiters := TList<TNotifyEvent>.Create;
  FTimeout     := 30000;
end;

destructor TGraphQLConnection.Destroy;
begin
  FLoadWaiters.Free;
  FHeaders.Free;
  inherited;
end;

procedure TGraphQLConnection.BeforeDestruction;
begin
  while (FLoadWaiters <> nil) and (FLoadWaiters.Count > 0) do
    FLoadWaiters.Last()(Self);
  inherited;
end;

procedure TGraphQLConnection.AddLoadWaiter(AWait: TNotifyEvent);
begin
  FLoadWaiters.Add(AWait);
end;

procedure TGraphQLConnection.RemoveLoadWaiter(AWait: TNotifyEvent);
begin
  FLoadWaiters.Remove(AWait);
end;

function TGraphQLConnection.GetHeaders: TStrings;
begin
  Result := FHeaders;
end;

function TGraphQLConnection.BuildHeaderArray: TArray<TPair<string, string>>;
var
  I: Integer;
begin
  SetLength(Result, FHeaders.Count);
  for I := 0 to FHeaders.Count - 1 do
    Result[I] := TPair<string, string>.Create(
      FHeaders.Names[I], FHeaders.ValueFromIndex[I]);
end;

function TGraphQLConnection.GetOrCreateTransport: IGraphQLTransport;
begin
  if FTransport = nil then
    FTransport := THTTPTransport.Create(FTimeout);
  Result := FTransport;
end;

function TGraphQLConnection.Execute(const AQuery: string;
                                     AVariables: TJSONObject): IGraphQLResponse;
var
  LRequest: TGraphQLRequest;
  LRaw:     TGraphQLRawResponse;
begin
  if FEndpoint = '' then
    raise EGraphQLError.Create('TGraphQLConnection.Endpoint is not set');

  LRequest.Query     := AQuery;
  LRequest.Variables := AVariables;
  LRaw    := GetOrCreateTransport.Execute(FEndpoint, BuildHeaderArray, LRequest);
  Result  := ParseResponse(LRaw);
end;

function TGraphQLConnection.ParseResponse(const ARaw: TGraphQLRawResponse): IGraphQLResponse;
var
  LFailed: Boolean;
begin
  LFailed := ARaw.StatusCode >= 300;
  try
    Result := ParseGraphQLResponse(ARaw);
  except
    on E: Exception do
    begin
      if not LFailed then
        raise;
      Result := nil;   // an error page: report the status below
    end;
  end;
  // Without errors[] nothing else would notice the failure, and a write would count as saved
  if LFailed and ((Result = nil) or not Result.HasErrors) then
    raise EGraphQLNetworkError.CreateFmt('HTTP %d: %s', [ARaw.StatusCode, Copy(ARaw.Body, 1, 500)]);
end;

end.
