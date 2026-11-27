{*
 * GraphQL.Monday.Extractor
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * TMondayResponseExtractor — navigates items_page JSON to extract items, cursor, and total count.
 *}

unit GraphQL.Monday.Extractor;

interface

uses
  System.JSON, System.Generics.Collections,
  GraphQL.Core.Extractor;

type
  TMondayResponseExtractor = class(TInterfacedObject, IGraphQLResponseExtractor)
  public
    function ExtractItems(AData: TJSONObject): TJSONArray;
    function ExtractCursor(AData: TJSONObject): string;
    function ExtractTotalCount(AData: TJSONObject): Integer;
  end;

implementation

{ TMondayResponseExtractor }

function TMondayResponseExtractor.ExtractCursor(AData: TJSONObject): string;
var
  LBoards:    TJSONArray;
  LBoard:     TJSONObject;
  LItemsPage: TJSONObject;
begin
  Result := '';
  if AData = nil then Exit;
  LBoards := AData.GetValue<TJSONArray>('boards', nil);
  if (LBoards = nil) or (LBoards.Count = 0) then Exit;
  LBoard := LBoards.Items[0] as TJSONObject;
  LItemsPage := LBoard.GetValue<TJSONObject>('items_page', nil);
  if LItemsPage = nil then Exit;
  Result := LItemsPage.GetValue<string>('cursor', '');
end;

function TMondayResponseExtractor.ExtractTotalCount(AData: TJSONObject): Integer;
var
  LBoards: TJSONArray;
  LBoard:  TJSONObject;
begin
  Result := -1;
  if AData = nil then Exit;
  LBoards := AData.GetValue<TJSONArray>('boards', nil);
  if (LBoards = nil) or (LBoards.Count = 0) then Exit;
  LBoard := LBoards.Items[0] as TJSONObject;
  Result := LBoard.GetValue<Integer>('items_count', -1);
end;

function TMondayResponseExtractor.ExtractItems(AData: TJSONObject): TJSONArray;
var
  LBoards:    TJSONArray;
  LBoard:     TJSONObject;
  LItemsPage: TJSONObject;
  LRawItems:  TJSONArray;
  LItem:      TJSONValue;
  LItemObj:   TJSONObject;
  LFlatItem:  TJSONObject;
  LColVals:   TJSONArray;
  LColVal:    TJSONValue;
  LColValObj: TJSONObject;
  LColId:     string;
begin
  Result := nil;
  if AData = nil then Exit;

  LBoards := AData.GetValue<TJSONArray>('boards', nil);
  if (LBoards = nil) or (LBoards.Count = 0) then Exit;

  LBoard := LBoards.Items[0] as TJSONObject;
  LItemsPage := LBoard.GetValue<TJSONObject>('items_page', nil);
  if LItemsPage = nil then Exit;

  LRawItems := LItemsPage.GetValue<TJSONArray>('items', nil);
  if LRawItems = nil then Exit;

  // Build a new caller-owned array with flat {field_id: text} objects.
  // The caller (TGraphQLDataSet.Open/FetchNextPage) frees this array.
  Result := TJSONArray.Create;
  for LItem in LRawItems do
  begin
    LItemObj  := LItem as TJSONObject;
    LFlatItem := TJSONObject.Create;

    // id and name are item-level fields
    LFlatItem.AddPair('id',   LItemObj.GetValue<string>('id',   ''));
    LFlatItem.AddPair('name', LItemObj.GetValue<string>('name', ''));

    // Flatten column_values by column id → text
    LColVals := LItemObj.GetValue<TJSONArray>('column_values', nil);
    if LColVals <> nil then
      for LColVal in LColVals do
      begin
        LColValObj := LColVal as TJSONObject;
        LColId     := LColValObj.GetValue<string>('id', '');
        if (LColId = '') or (LColId = 'name') then Continue;
        LFlatItem.AddPair(LColId, LColValObj.GetValue<string>('text', ''));
      end;

    Result.AddElement(LFlatItem);
  end;
end;

end.
