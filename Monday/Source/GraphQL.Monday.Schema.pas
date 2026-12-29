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
    Border: Cardinal;   // its border colour, a darker shade of Fill
  end;

  TMondayBoardSchema = class
  private
    FConnection: TMondayConnection;
    FCache:      TDictionary<Int64, TArray<TMondayColumnDef>>;
    // Key: "BoardId:ColumnId" → label text → index string (e.g. "Done" → "1")
    FLabelCache: TObjectDictionary<string, TDictionary<string, string>>;
    // Same key; label text -> colour, for the labels that have one
    FColorCache: TObjectDictionary<string, TDictionary<string, TMondayLabelColor>>;
    FFetchTimes: TDictionary<Int64, TDateTime>;
    function  FetchFromAPI(ABoardId: Int64): TArray<TMondayColumnDef>;
    class function MapColumnType(const AType: string): TFieldType; static;
    class procedure ParseStatusSettings(ASettings: TJSONValue;
      ALabels: TDictionary<string, string>;
      AColors: TDictionary<string, TMondayLabelColor>); static;
    class function TryGetFillColor(ALabel: TJSONObject; out ARGB: Cardinal): Boolean; static;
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
    'query($ids:[ID!]!){boards(ids:$ids){columns{id title type settings}items_count}}';

  // monday.com's StatusColumnColors names. The live API sends a number in "color" instead, next to
  // the real colour in "hex"; those numbers do not follow the documented palette and are not used.
  STATUS_COLORS: array[0..39] of record
    Name: string;
    RGB:  Cardinal;
  end = (
    (Name: 'working_orange';  RGB: $FDAB3D),
    (Name: 'done_green';      RGB: $00C875),
    (Name: 'stuck_red';       RGB: $E2445C),
    (Name: 'dark_blue';       RGB: $0086C0),
    (Name: 'purple';          RGB: $9D50DD),
    (Name: 'explosive';       RGB: $FF642E),
    (Name: 'grass_green';     RGB: $037F4C),
    (Name: 'bright_blue';     RGB: $579BFC),
    (Name: 'saladish';        RGB: $CAB641),
    (Name: 'egg_yolk';        RGB: $FFCB00),
    (Name: 'blackish';        RGB: $333333),
    (Name: 'dark_red';        RGB: $BB3354),
    (Name: 'sofia_pink';      RGB: $FF158A),
    (Name: 'lipstick';        RGB: $FF5AC4),
    (Name: 'dark_purple';     RGB: $784BD1),
    (Name: 'bright_green';    RGB: $9CD326),
    (Name: 'chili_blue';      RGB: $66CCFF),
    (Name: 'american_gray';   RGB: $808080),
    (Name: 'brown';           RGB: $7F5347),
    (Name: 'dark_orange';     RGB: $D974B0),
    (Name: 'sunset';          RGB: $FF7575),
    (Name: 'bubble';          RGB: $FAA1F1),
    (Name: 'peach';           RGB: $FFADAD),
    (Name: 'berry';           RGB: $E8697D),
    (Name: 'winter';          RGB: $9AADBD),
    (Name: 'river';           RGB: $68A1BD),
    (Name: 'navy';            RGB: $225091),
    (Name: 'aquamarine';      RGB: $4ECCC6),
    (Name: 'indigo';          RGB: $5559DF),
    (Name: 'dark_indigo';     RGB: $401694),
    (Name: 'pecan';           RGB: $563E3E),
    (Name: 'lavender';        RGB: $A25DDC),
    (Name: 'royal';           RGB: $2B76E5),
    (Name: 'steel';           RGB: $A9BEE8),
    (Name: 'orchid';          RGB: $DCE3EA),
    (Name: 'lilac';           RGB: $BDA8F0),
    (Name: 'tan';             RGB: $A0A0A0),
    (Name: 'sky';             RGB: $A1E3F6),
    (Name: 'coffee';          RGB: $BD816E),
    (Name: 'teal';            RGB: $2DA283));

  // monday.com's borders are the fill with each channel this much darker
  BORDER_STEP = $14;

function BorderOf(AFill: Cardinal): Cardinal;

  function Darker(AShift: Integer): Cardinal;
  var
    LChannel: Integer;
  begin
    LChannel := Integer((AFill shr AShift) and $FF) - BORDER_STEP;
    if LChannel < 0 then
      LChannel := 0;
    Result := Cardinal(LChannel) shl AShift;
  end;

begin
  Result := Darker(16) or Darker(8) or Darker(0);
end;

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

// The colour of one label: its "hex" override when there is one, else "color"
class function TMondayBoardSchema.TryGetFillColor(ALabel: TJSONObject; out ARGB: Cardinal): Boolean;
var
  LColor: TJSONValue;
  I:      Integer;
begin
  if TryParseHexColor(ALabel.GetValue<string>('hex', ''), ARGB) then
    Exit(True);

  LColor := ALabel.GetValue('color');
  if LColor = nil then
    Exit(False);
  for I := Low(STATUS_COLORS) to High(STATUS_COLORS) do
    if SameText(LColor.Value, STATUS_COLORS[I].Name) then
    begin
      ARGB := STATUS_COLORS[I].RGB;
      Exit(True);
    end;
  Result := False;
end;

// settings: {"labels":[{"id":1,"label":"Done","color":"done_green","is_deactivated":false},...]}
// A label's id is the "index" that writes and filters use.
class procedure TMondayBoardSchema.ParseStatusSettings(ASettings: TJSONValue;
  ALabels: TDictionary<string, string>; AColors: TDictionary<string, TMondayLabelColor>);
var
  LLabels:      TJSONArray;
  LItem:        TJSONValue;
  LLabel:       TJSONObject;
  LName:        string;
  LId:          string;
  LDeactivated: Boolean;
  LColor:       TMondayLabelColor;
begin
  if not (ASettings is TJSONObject) then Exit;
  LLabels := TJSONObject(ASettings).GetValue<TJSONArray>('labels', nil);
  if LLabels = nil then Exit;

  // Active labels first: a deactivated one (which items may still carry) never takes over a name
  for LDeactivated in [False, True] do
    for LItem in LLabels do
    begin
      if not (LItem is TJSONObject) then Continue;
      LLabel := TJSONObject(LItem);
      if LLabel.GetValue<Boolean>('is_deactivated', False) <> LDeactivated then Continue;
      LName := LLabel.GetValue<string>('label', '');
      LId   := LLabel.GetValue<string>('id', '');
      if (LName = '') or (LId = '') or ALabels.ContainsKey(LName) then Continue;
      ALabels.Add(LName, LId);
      if TryGetFillColor(LLabel, LColor.Fill) then
      begin
        LColor.Border := BorderOf(LColor.Fill);
        AColors.Add(LName, LColor);
      end;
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
  LLabels:      TDictionary<string, string>;
  LColors:      TDictionary<string, TMondayLabelColor>;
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
      LLabels := TDictionary<string, string>.Create;
      FLabelCache.AddOrSetValue(LabelKey(ABoardId, Result[I].Id), LLabels);   // the cache owns both
      LColors := TDictionary<string, TMondayLabelColor>.Create;
      FColorCache.AddOrSetValue(LabelKey(ABoardId, Result[I].Id), LColors);
      ParseStatusSettings(LColObj.GetValue('settings'), LLabels, LColors);
    end;
  end;
end;

end.
