{*
 * GraphQL.Core.Response
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * IGraphQLResponse — ref-counted parsed GraphQL response; handles HTTP-200-but-errors[] case.
 *}

unit GraphQL.Core.Response;

interface

uses
  System.SysUtils, System.Classes, System.JSON,
  System.Generics.Collections,
  GraphQL.Core.Transport,
  GraphQL.Core.Errors;

type
  TGraphQLError = record
    Message: string;
    Path:    string; // raw path array serialised as JSON string
  end;

  IGraphQLResponse = interface
    ['{428355F7-1B72-4F8E-B327-D4834578FCC5}']
    function GetData: TJSONObject;
    function GetErrors: TArray<TGraphQLError>;
    function HasErrors: Boolean;
    function ErrorMessage: string;
    function GetStatusCode: Integer;
    function RawHeader(const AName: string): string;
    property Data:       TJSONObject          read GetData;
    property Errors:     TArray<TGraphQLError> read GetErrors;
    property StatusCode: Integer              read GetStatusCode;
  end;

function ParseGraphQLResponse(const ARaw: TGraphQLRawResponse): IGraphQLResponse;

implementation

type
  TGraphQLResponseImpl = class(TInterfacedObject, IGraphQLResponse)
  private
    FRoot:       TJSONObject;
    FData:       TJSONObject; // reference into FRoot — freed with FRoot
    FErrors:     TArray<TGraphQLError>;
    FStatusCode: Integer;
    FHeaders:    TArray<TPair<string, string>>;
  public
    constructor Create(const ARaw: TGraphQLRawResponse);
    destructor  Destroy; override;
    function GetData: TJSONObject;
    function GetErrors: TArray<TGraphQLError>;
    function HasErrors: Boolean;
    function ErrorMessage: string;
    function GetStatusCode: Integer;
    function RawHeader(const AName: string): string;
  end;

{ TGraphQLResponseImpl }

constructor TGraphQLResponseImpl.Create(const ARaw: TGraphQLRawResponse);
var
  LErrors: TJSONArray;
  LObj:    TJSONObject;
  LPath:   TJSONArray;
  I:       Integer;
begin
  inherited Create;
  FStatusCode := ARaw.StatusCode;
  FHeaders    := ARaw.Headers;

  FRoot := TJSONObject.ParseJSONValue(ARaw.Body) as TJSONObject;
  if FRoot = nil then
    raise EGraphQLResponseError.CreateFmt(
      'Invalid JSON response body: %s', [ARaw.Body]);

  FData := FRoot.GetValue<TJSONObject>('data', nil);

  LErrors := FRoot.GetValue<TJSONArray>('errors', nil);
  if LErrors <> nil then
  begin
    SetLength(FErrors, LErrors.Count);
    for I := 0 to LErrors.Count - 1 do
    begin
      LObj              := LErrors.Items[I] as TJSONObject;
      FErrors[I].Message:= LObj.GetValue<string>('message', '');
      LPath             := LObj.GetValue<TJSONArray>('path', nil);
      if LPath <> nil then
        FErrors[I].Path := LPath.ToJSON;
    end;
  end;
end;

destructor TGraphQLResponseImpl.Destroy;
begin
  FRoot.Free;
  inherited;
end;

function TGraphQLResponseImpl.GetData: TJSONObject;
begin
  Result := FData;
end;

function TGraphQLResponseImpl.GetErrors: TArray<TGraphQLError>;
begin
  Result := FErrors;
end;

function TGraphQLResponseImpl.HasErrors: Boolean;
begin
  Result := Length(FErrors) > 0;
end;

function TGraphQLResponseImpl.ErrorMessage: string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(FErrors) do
  begin
    if I > 0 then Result := Result + '; ';
    Result := Result + FErrors[I].Message;
  end;
end;

function TGraphQLResponseImpl.GetStatusCode: Integer;
begin
  Result := FStatusCode;
end;

function TGraphQLResponseImpl.RawHeader(const AName: string): string;
var
  LPair: TPair<string, string>;
begin
  Result := '';
  for LPair in FHeaders do
    if SameText(LPair.Key, AName) then
      Exit(LPair.Value);
end;

{ factory }

function ParseGraphQLResponse(const ARaw: TGraphQLRawResponse): IGraphQLResponse;
begin
  Result := TGraphQLResponseImpl.Create(ARaw);
end;

end.
