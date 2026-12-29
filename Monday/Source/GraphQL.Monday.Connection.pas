{*
 * GraphQL.Monday.Connection
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * TMondayConnection — fixed monday.com endpoint, auth headers, 429 retry, and board discovery.
 *}

unit GraphQL.Monday.Connection;

interface

uses
  System.Classes, System.SysUtils, System.JSON,
  GraphQL.Core.Connection,
  GraphQL.Core.Response,
  GraphQL.Core.Transport,
  GraphQL.Monday.Errors;

const
  MONDAY_ENDPOINT    = 'https://api.monday.com/v2';
  MONDAY_API_VERSION = '2026-10';

type
  TMondayBoardInfo = record
    Id:   Int64;
    Name: string;
  end;

  TMondayConnection = class(TGraphQLConnection)
  private
    FApiToken:             string;
    FApiVersion:           string;
    FComplexityBudgetUsed: Integer;
    FConnected:            Boolean;
    FBoards:               TArray<TMondayBoardInfo>;
    FSchemaMaxAgeMinutes:  Integer;
    procedure SetApiToken(const AValue: string);
    procedure SetConnected(AValue: Boolean);
    procedure UpdateComplexity(const AResponse: IGraphQLResponse);
  protected
    function RetryDelayMs(AAttempt: Integer): Integer; virtual;
    function ParseResponse(const ARaw: TGraphQLRawResponse): IGraphQLResponse; override;
  public
    constructor Create(AOwner: TComponent); override;
    function Execute(const AQuery: string;
                     AVariables: TJSONObject = nil): IGraphQLResponse; override;
    property ComplexityBudgetUsed: Integer                  read FComplexityBudgetUsed;
    property Boards:               TArray<TMondayBoardInfo> read FBoards;
  published
    property ApiToken:   string  read FApiToken   write SetApiToken;
    property ApiVersion: string  read FApiVersion write FApiVersion;
    property Connected:  Boolean read FConnected  write SetConnected default False;
    property SchemaMaxAgeMinutes: Integer read FSchemaMaxAgeMinutes
                                          write FSchemaMaxAgeMinutes
                                          default 0;
  end;

implementation

{ TMondayConnection }

constructor TMondayConnection.Create(AOwner: TComponent);
begin
  inherited;
  Endpoint    := MONDAY_ENDPOINT;
  FApiVersion := MONDAY_API_VERSION;
end;

procedure TMondayConnection.SetApiToken(const AValue: string);
begin
  if FApiToken = AValue then Exit;
  if FConnected then
  begin
    FConnected := False;
    FBoards    := [];
  end;
  FApiToken := AValue;
  if AValue <> '' then
  begin
    Headers.Values['Authorization'] := AValue;
    Headers.Values['API-Version']   := FApiVersion;
  end
  else
    // Assigning '' to a TStrings value removes the entry; never keep sending the old token
    Headers.Values['Authorization'] := '';
end;

procedure TMondayConnection.SetConnected(AValue: Boolean);
const
  BOARD_QUERY = 'query{boards(limit:50){id name}}';
var
  LResponse: IGraphQLResponse;
  LBoards:   TJSONArray;
  LBoard:    TJSONValue;
  LObj:      TJSONObject;
  LInfo:     TMondayBoardInfo;
begin
  if FConnected = AValue then Exit;
  FBoards    := [];
  FConnected := False;
  if not AValue then Exit;
  if FApiToken = '' then Exit;
  LResponse := Execute(BOARD_QUERY);
  if LResponse.Data = nil then Exit;
  LBoards := LResponse.Data.GetValue<TJSONArray>('boards', nil);
  if LBoards = nil then Exit;
  for LBoard in LBoards do
  begin
    LObj       := LBoard as TJSONObject;
    LInfo.Id   := 0;
    LInfo.Name := '';
    TryStrToInt64(LObj.GetValue<string>('id', ''), LInfo.Id);
    LInfo.Name := LObj.GetValue<string>('name', '');
    FBoards    := FBoards + [LInfo];
  end;
  FConnected := True;
end;

function TMondayConnection.RetryDelayMs(AAttempt: Integer): Integer;
begin
  Result := 1000 * (1 shl (AAttempt - 1));  // 1s, 2s
end;

// A 429 is handled by the retry loop in Execute, whatever its body is (it may be HTML)
function TMondayConnection.ParseResponse(const ARaw: TGraphQLRawResponse): IGraphQLResponse;
var
  LRaw: TGraphQLRawResponse;
begin
  if ARaw.StatusCode <> 429 then
    Exit(inherited ParseResponse(ARaw));
  LRaw      := ARaw;
  LRaw.Body := '{}';
  Result    := ParseGraphQLResponse(LRaw);
end;

procedure TMondayConnection.UpdateComplexity(const AResponse: IGraphQLResponse);
var
  LComplexity: TJSONObject;
begin
  if AResponse.Data = nil then Exit;
  LComplexity := AResponse.Data.GetValue<TJSONObject>('complexity', nil);
  if LComplexity = nil then Exit;
  FComplexityBudgetUsed := LComplexity.GetValue<Integer>('after', 0);
end;

function TMondayConnection.Execute(const AQuery: string;
                                    AVariables: TJSONObject): IGraphQLResponse;
var
  LAttempt: Integer;
begin
  Headers.Values['API-Version'] := FApiVersion;
  for LAttempt := 1 to 3 do
  begin
    Result := inherited Execute(AQuery, AVariables);
    if Result.StatusCode <> 429 then
    begin
      UpdateComplexity(Result);
      Exit;
    end;
    if LAttempt < 3 then
      TThread.Sleep(RetryDelayMs(LAttempt));
  end;
  raise EMondayRateLimitError.Create('monday.com rate limit exceeded after 3 retries');
end;

end.
