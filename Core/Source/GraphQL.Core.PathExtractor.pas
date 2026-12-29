{*
 * GraphQL.Core.PathExtractor
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * TGraphQLPathExtractor - IGraphQLResponseExtractor driven by simple paths, so a raw
 * GraphQL query can say where its rows, cursor and total count are in the response.
 *
 * Path syntax (relative to the response's "data" object): names separated by dots, each
 * optionally followed by array indexes - "boards[0].items_page.items", "me", "a.b[2][0]".
 *}

unit GraphQL.Core.PathExtractor;

interface

uses
  System.SysUtils, System.JSON, System.Generics.Collections,
  GraphQL.Core.Extractor;

type
  TGraphQLPathExtractor = class(TInterfacedObject, IGraphQLResponseExtractor)
  private
    FItemsPath:      string;
    FCursorPath:     string;
    FTotalCountPath: string;
  public
    constructor Create(const AItemsPath: string; const ACursorPath: string = '';
                       const ATotalCountPath: string = '');
    // Returns the value at APath (not owned by the caller) or nil when any step is missing.
    class function ResolvePath(AData: TJSONObject; const APath: string): TJSONValue; static;
    // Caller-owned array of the row objects. An object at the path becomes a one-row array;
    // array elements that are not objects are dropped. nil when nothing is there.
    function ExtractItems(AData: TJSONObject): TJSONArray;
    function ExtractCursor(AData: TJSONObject): string;
    function ExtractTotalCount(AData: TJSONObject): Integer;
  end;

implementation

{ TGraphQLPathExtractor }

constructor TGraphQLPathExtractor.Create(const AItemsPath, ACursorPath,
  ATotalCountPath: string);
begin
  inherited Create;
  FItemsPath      := AItemsPath;
  FCursorPath     := ACursorPath;
  FTotalCountPath := ATotalCountPath;
end;

class function TGraphQLPathExtractor.ResolvePath(AData: TJSONObject;
  const APath: string): TJSONValue;
var
  LSegment: string;
  LName:    string;
  LBracket: Integer;
  LRest:    string;
  LClose:   Integer;
  LIndex:   Integer;
begin
  Result := nil;
  if (AData = nil) or (APath.Trim = '') then Exit;

  Result := AData;
  for LSegment in APath.Trim.Split(['.']) do
  begin
    if Result = nil then Exit;
    LName    := LSegment.Trim;
    LBracket := LName.IndexOf('[');
    if LBracket >= 0 then
    begin
      LRest := LName.Substring(LBracket);
      LName := LName.Substring(0, LBracket).Trim;
    end
    else
      LRest := '';

    if LName <> '' then
    begin
      if Result is TJSONObject then
        Result := TJSONObject(Result).GetValue(LName)
      else
        Exit(nil);
    end;

    // zero or more [n] index steps
    while (Result <> nil) and (LRest <> '') do
    begin
      if (LRest[1] <> '[') then Exit(nil);
      LClose := LRest.IndexOf(']');
      if LClose < 0 then Exit(nil);
      if not TryStrToInt(LRest.Substring(1, LClose - 1).Trim, LIndex) then Exit(nil);
      LRest := LRest.Substring(LClose + 1).Trim;
      if (Result is TJSONArray) and (LIndex >= 0) and (LIndex < TJSONArray(Result).Count) then
        Result := TJSONArray(Result).Items[LIndex]
      else
        Exit(nil);
    end;
  end;
end;

function TGraphQLPathExtractor.ExtractItems(AData: TJSONObject): TJSONArray;
var
  LValue: TJSONValue;
  LItem:  TJSONValue;
begin
  Result := nil;
  LValue := ResolvePath(AData, FItemsPath);
  if LValue = nil then Exit;

  Result := TJSONArray.Create;
  if LValue is TJSONArray then
  begin
    for LItem in TJSONArray(LValue) do
      if LItem is TJSONObject then
        Result.AddElement(LItem.Clone as TJSONValue);
  end
  else if LValue is TJSONObject then
    Result.AddElement(LValue.Clone as TJSONValue)
  else
    FreeAndNil(Result);
end;

function TGraphQLPathExtractor.ExtractCursor(AData: TJSONObject): string;
var
  LValue: TJSONValue;
begin
  Result := '';
  LValue := ResolvePath(AData, FCursorPath);
  if (LValue = nil) or (LValue is TJSONNull) then Exit;
  if (LValue is TJSONString) or (LValue is TJSONNumber) then
    Result := LValue.Value;
end;

function TGraphQLPathExtractor.ExtractTotalCount(AData: TJSONObject): Integer;
var
  LValue: TJSONValue;
begin
  Result := -1;
  LValue := ResolvePath(AData, FTotalCountPath);
  if LValue is TJSONNumber then
    Result := TJSONNumber(LValue).AsInt;
end;

end.
