{*
 * GraphQL.Monday.Schema
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * TMondayBoardSchema — fetches and caches board column definitions and status label maps per board.
 *}

unit GraphQL.Monday.Schema;

{$SCOPEDENUMS ON}

interface

uses
  System.SysUtils, System.JSON, System.Generics.Collections,
  Data.DB,
  GraphQL.Core.TypeMapper,
  GraphQL.Monday.Connection;

type
  TMondayColumnDef = record
    Id:         string;
    Title:      string;
    ColumnType: string;
    FieldType:  TFieldType;
  end;

  // The colour monday.com gives a status label. Plain RGB values as $00RRGGBB (the order of a web colour), so the library
  // stays free of VCL/FMX types; a grid helper converts them to its own colour type.
  TMondayLabelColor = record
    Fill:   Cardinal;   // the label's background, $00RRGGBB
    Border: Cardinal;   // its border colour (equal to Fill when monday.com gives none)
  end;

  TMondayBoardSchema = class
  private
    FConnection: TMondayConnection;
    FCache:      TDictionary<Int64, TArray<TMondayColumnDef>>;
    // Key: "BoardId:ColumnId" → label text → index string (e.g. "Done" → "1")
    FLabelCache: TObjectDictionary<string, TDictionary<string, string>>;
    // Same key; label text -> colour from settings_str's labels_colors
    FColorCache: TObjectDictionary<string, TDictionary<string, TMondayLabelColor>>;
    FFetchTimes: TDictionary<Int64, TDateTime>;
    function  FetchFromAPI(ABoardId: Int64): TArray<TMondayColumnDef>;
    class function MapColumnType(const AType: string): TFieldType; static;
    class function ParseStatusLabels(const ASettingsStr: string): TDictionary<string, string>; static;
    class function ParseLabelColors(const ASettingsStr: string;
      ALabels: TDictionary<string, string>): TDictionary<string, TMondayLabelColor>; static;
    class function TryParseHexColor(const AText: string; out ARGB: Cardinal): Boolean; static;
    function  LabelKey(ABoardId: Int64; const AColumnId: string): string; inline;
    procedure EvictLabelCacheForBoard(ABoardId: Int64);
  public
    constructor Create(AConnection: TMondayConnection);
    destructor  Destroy; override;
    // Resolves a user-supplied column reference to a column id. The id is tried first
    // (case-insensitive), then the title (case-insensitive). Returns '' when nothing
    // matches. When a title matches several columns (monday.com allows duplicate
    // titles) AAmbiguous is True and '' is returned — the caller must ask for the id.
    class function ResolveColumnId(const AColumns: TArray<TMondayColumnDef>;
                                   const AName: string;
                                   out AAmbiguous: Boolean): string; static;
    // True when a value of this monday.com column type can be written back from a text
    // field (see TMondayDataSet.BuildColumnValue). '' (unknown/synthetic columns) counts
    // as writable; read-only types such as people, link, formula or mirror do not.
    class function IsWritableColumnType(const AColumnType: string): Boolean; static;
    function  GetColumns(ABoardId: Int64; AMaxAgeMinutes: Integer = 0): TArray<TMondayColumnDef>;
    procedure SetLastFetchTime(ABoardId: Int64; ATime: TDateTime);
    procedure Invalidate(ABoardId: Int64);
    // Returns the monday.com column type string (e.g. 'status', 'text') or '' if not found.
    function  GetColumnType(ABoardId: Int64; const AColumnId: string): string;
    // Returns a non-owning reference to the cached label map (text → index).
    // Returns nil when the column is not a status type or board not yet fetched.
    // Call GetColumns first, or call FindStatusIndex which does so automatically.
    function  GetStatusLabels(ABoardId: Int64; const AColumnId: string): TDictionary<string, string>;
    // Returns the monday.com label index string for ALabelName, or '' if not found.
    function  FindStatusIndex(ABoardId: Int64; const AColumnId, ALabelName: string): string;
    // The colour monday.com shows for a status label, e.g. for painting grid cells. Looks only
    // at what the schema has already fetched (it never triggers a request, so it is safe to
    // call while painting); False for non-status columns, unknown labels or an unfetched board.
    function  TryGetLabelColor(ABoardId: Int64; const AColumnId, ALabel: string;
                               out AColor: TMondayLabelColor): Boolean;
  end;

implementation

uses
  GraphQL.Core.Response,
  GraphQL.Core.Errors;

const
  SCHEMA_QUERY =
    'query($ids:[ID!]!){boards(ids:$ids){columns{id title type settings_str}items_count}}';

{ TMondayBoardSchema }

class function TMondayBoardSchema.MapColumnType(const AType: string): TFieldType;
begin
  if      AType = 'text'     then Result := ftWideString
  else if AType = 'name'     then Result := ftWideString
  else if AType = 'numbers'  then Result := ftFloat
  else if AType = 'date'     then Result := ftDate
  else if AType = 'status'   then Result := ftWideString
  else if AType = 'people'   then Result := ftWideString
  else if AType = 'checkbox' then Result := ftBoolean
  else                            Result := ftWideString;
end;

class function TMondayBoardSchema.ParseStatusLabels(const ASettingsStr: string): TDictionary<string, string>;
var
  LRoot:   TJSONValue;
  LObj:    TJSONObject;
  LLabels: TJSONObject;
  LPair:   TJSONPair;
begin
  Result := TDictionary<string, string>.Create;
  if ASettingsStr = '' then Exit;
  LRoot := TJSONObject.ParseJSONValue(ASettingsStr);
  if LRoot = nil then Exit;
  try
    if not (LRoot is TJSONObject) then Exit;
    LObj    := TJSONObject(LRoot);
    LLabels := LObj.GetValue<TJSONObject>('labels', nil);
    if LLabels = nil then Exit;
    // labels JSON: {"0":"Working on it","1":"Done",...}  key=index, value=label text
    for LPair in LLabels do
      Result.AddOrSetValue(LPair.JsonValue.Value, LPair.JsonString.Value);
  finally
    LRoot.Free;
  end;
end;

class function TMondayBoardSchema.ResolveColumnId(
  const AColumns: TArray<TMondayColumnDef>; const AName: string;
  out AAmbiguous: Boolean): string;
var
  LCol:   TMondayColumnDef;
  LName:  string;
  LCount: Integer;
begin
  Result     := '';
  AAmbiguous := False;
  LName      := AName.Trim;
  if LName = '' then Exit;

  for LCol in AColumns do
    if SameText(LCol.Id, LName) then
      Exit(LCol.Id);

  LCount := 0;
  for LCol in AColumns do
    if SameText(LCol.Title, LName) then
    begin
      Inc(LCount);
      Result := LCol.Id;
    end;
  if LCount > 1 then
  begin
    Result     := '';
    AAmbiguous := True;
  end;
end;

class function TMondayBoardSchema.IsWritableColumnType(const AColumnType: string): Boolean;
begin
  Result := (AColumnType = '') or (AColumnType = 'name') or (AColumnType = 'text') or
            (AColumnType = 'numbers') or (AColumnType = 'long_text') or
            (AColumnType = 'status') or (AColumnType = 'date') or
            (AColumnType = 'checkbox') or (AColumnType = 'dropdown') or
            (AColumnType = 'rating') or (AColumnType = 'email');
end;

function TMondayBoardSchema.LabelKey(ABoardId: Int64; const AColumnId: string): string;
begin
  Result := IntToStr(ABoardId) + ':' + AColumnId;
end;

procedure TMondayBoardSchema.EvictLabelCacheForBoard(ABoardId: Int64);
var
  LPrefix: string;
  LKeys:   TArray<string>;
  LKey:    string;
begin
  LPrefix := IntToStr(ABoardId) + ':';
  LKeys   := FLabelCache.Keys.ToArray;
  for LKey in LKeys do
    if LKey.StartsWith(LPrefix) then
      FLabelCache.Remove(LKey);
  LKeys := FColorCache.Keys.ToArray;
  for LKey in LKeys do
    if LKey.StartsWith(LPrefix) then
      FColorCache.Remove(LKey);
end;

constructor TMondayBoardSchema.Create(AConnection: TMondayConnection);
begin
  inherited Create;
  FConnection := AConnection;
  FCache      := TDictionary<Int64, TArray<TMondayColumnDef>>.Create;
  FLabelCache := TObjectDictionary<string, TDictionary<string, string>>.Create([doOwnsValues]);
  FColorCache := TObjectDictionary<string, TDictionary<string, TMondayLabelColor>>.Create([doOwnsValues]);
  FFetchTimes := TDictionary<Int64, TDateTime>.Create;
end;

destructor TMondayBoardSchema.Destroy;
begin
  FFetchTimes.Free;
  FColorCache.Free;
  FLabelCache.Free;
  FCache.Free;
  inherited;
end;

function TMondayBoardSchema.GetColumns(ABoardId: Int64; AMaxAgeMinutes: Integer = 0): TArray<TMondayColumnDef>;
var
  LFetchTime: TDateTime;
begin
  // TTL check: if cache exists and age limit is set, invalidate when expired
  if (AMaxAgeMinutes > 0) and FCache.ContainsKey(ABoardId) then
  begin
    if FFetchTimes.TryGetValue(ABoardId, LFetchTime) then
    begin
      if (Now - LFetchTime) * 24 * 60 >= AMaxAgeMinutes then
        Invalidate(ABoardId);
    end;
  end;

  if not FCache.TryGetValue(ABoardId, Result) then
  begin
    Result := FetchFromAPI(ABoardId);
    FCache.AddOrSetValue(ABoardId, Result);
    FFetchTimes.AddOrSetValue(ABoardId, Now);
  end;
end;

procedure TMondayBoardSchema.SetLastFetchTime(ABoardId: Int64; ATime: TDateTime);
begin
  FFetchTimes.AddOrSetValue(ABoardId, ATime);
end;

procedure TMondayBoardSchema.Invalidate(ABoardId: Int64);
begin
  FCache.Remove(ABoardId);
  FFetchTimes.Remove(ABoardId);
  EvictLabelCacheForBoard(ABoardId);
end;

function TMondayBoardSchema.GetColumnType(ABoardId: Int64; const AColumnId: string): string;
var
  LCols: TArray<TMondayColumnDef>;
  LCol:  TMondayColumnDef;
begin
  Result := '';
  LCols  := GetColumns(ABoardId);
  for LCol in LCols do
    if SameText(LCol.Id, AColumnId) then
      Exit(LCol.ColumnType);
end;

function TMondayBoardSchema.GetStatusLabels(ABoardId: Int64; const AColumnId: string): TDictionary<string, string>;
begin
  GetColumns(ABoardId);  // ensures FLabelCache is populated for this board
  if not FLabelCache.TryGetValue(LabelKey(ABoardId, AColumnId), Result) then
    Result := nil;
end;

function TMondayBoardSchema.FindStatusIndex(ABoardId: Int64; const AColumnId, ALabelName: string): string;
var
  LLabels: TDictionary<string, string>;
begin
  Result  := '';
  LLabels := GetStatusLabels(ABoardId, AColumnId);
  if LLabels <> nil then
    LLabels.TryGetValue(ALabelName, Result);
end;

class function TMondayBoardSchema.TryParseHexColor(const AText: string; out ARGB: Cardinal): Boolean;
var
  LValue: Integer;
  LHex:   string;
begin
  Result := False;
  ARGB   := 0;
  if (Length(AText) < 1) or (AText[1] <> '#') then Exit;
  LHex := Copy(AText, 2, MaxInt);
  // monday.com also sends the short form ("#000"): #rgb means #rrggbb
  if Length(LHex) = 3 then
    LHex := LHex[1] + LHex[1] + LHex[2] + LHex[2] + LHex[3] + LHex[3];
  if Length(LHex) <> 6 then Exit;
  Result := TryStrToInt('$' + LHex, LValue);
  if Result then
    ARGB := Cardinal(LValue);
end;

// settings_str: "labels_colors":{"<index>":{"color":"#fdab3d","border":"#E99729",...},...};
// the labels dictionary (text -> index) turns the index-keyed colours into label-keyed ones.
class function TMondayBoardSchema.ParseLabelColors(const ASettingsStr: string;
  ALabels: TDictionary<string, string>): TDictionary<string, TMondayLabelColor>;
var
  LRoot:    TJSONValue;
  LColors:  TJSONObject;
  LEntry:   TJSONValue;
  LLabel:   TPair<string, string>;
  LColor:   TMondayLabelColor;
  LFill:    Cardinal;
  LBorder:  Cardinal;
begin
  Result := TDictionary<string, TMondayLabelColor>.Create;
  if ASettingsStr = '' then Exit;
  LRoot := TJSONObject.ParseJSONValue(ASettingsStr);
  if LRoot = nil then Exit;
  try
    if not (LRoot is TJSONObject) then Exit;
    LColors := TJSONObject(LRoot).GetValue<TJSONObject>('labels_colors', nil);
    if LColors = nil then Exit;
    for LLabel in ALabels do
    begin
      LEntry := LColors.GetValue(LLabel.Value);   // key = the label's index
      if not (LEntry is TJSONObject) then Continue;
      if not TryParseHexColor(TJSONObject(LEntry).GetValue<string>('color', ''), LFill) then
        Continue;
      if not TryParseHexColor(TJSONObject(LEntry).GetValue<string>('border', ''), LBorder) then
        LBorder := LFill;
      LColor.Fill   := LFill;
      LColor.Border := LBorder;
      Result.AddOrSetValue(LLabel.Key, LColor);
    end;
  finally
    LRoot.Free;
  end;
end;

function TMondayBoardSchema.TryGetLabelColor(ABoardId: Int64; const AColumnId, ALabel: string;
  out AColor: TMondayLabelColor): Boolean;
var
  LColors: TDictionary<string, TMondayLabelColor>;
begin
  Result := FColorCache.TryGetValue(LabelKey(ABoardId, AColumnId), LColors) and
            LColors.TryGetValue(ALabel, AColor);
end;

function TMondayBoardSchema.FetchFromAPI(ABoardId: Int64): TArray<TMondayColumnDef>;
var
  LVars:        TJSONObject;
  LIds:         TJSONArray;
  LResp:        IGraphQLResponse;
  LBoards:      TJSONArray;
  LBoard:       TJSONObject;
  LColumns:     TJSONArray;
  LColObj:      TJSONObject;
  LSettingsStr: string;
  LLabels:      TDictionary<string, string>;
  I:            Integer;
begin
  LVars := TJSONObject.Create;
  LIds  := TJSONArray.Create;
  try
    LIds.Add(ABoardId);
    LVars.AddPair('ids', LIds);
    LResp := FConnection.Execute(SCHEMA_QUERY, LVars);
  finally
    LVars.Free;
  end;

  if LResp.HasErrors then
    raise EGraphQLError.CreateFmt('Monday schema fetch failed: %s', [LResp.ErrorMessage]);

  LBoards := LResp.Data.GetValue<TJSONArray>('boards', nil);
  if (LBoards = nil) or (LBoards.Count = 0) then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  LBoard   := LBoards.Items[0] as TJSONObject;
  LColumns := LBoard.GetValue<TJSONArray>('columns', nil);
  if LColumns = nil then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  SetLength(Result, LColumns.Count);
  for I := 0 to LColumns.Count - 1 do
  begin
    LColObj              := LColumns.Items[I] as TJSONObject;
    Result[I].Id         := LColObj.GetValue<string>('id');
    Result[I].Title      := LColObj.GetValue<string>('title');
    Result[I].ColumnType := LColObj.GetValue<string>('type');
    Result[I].FieldType  := MapColumnType(Result[I].ColumnType);
    if Result[I].ColumnType = 'status' then
    begin
      LSettingsStr := LColObj.GetValue<string>('settings_str', '');
      LLabels      := ParseStatusLabels(LSettingsStr);
      FLabelCache.AddOrSetValue(LabelKey(ABoardId, Result[I].Id), LLabels);
      FColorCache.AddOrSetValue(LabelKey(ABoardId, Result[I].Id),
        ParseLabelColors(LSettingsStr, LLabels));
    end;
  end;
end;

end.
