{*
 * GraphQL.Monday.DataSet
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * TMondayDataSet — TGraphQLDataSet for monday.com boards with dynamic fields and FilterRules.
 *}

unit GraphQL.Monday.DataSet;

{$SCOPEDENUMS ON}

interface

uses
  System.Classes, System.SysUtils, System.JSON, System.Variants,
  Data.DB,
  GraphQL.Core.Connection,
  GraphQL.Core.DataSet,
  GraphQL.Core.Delta,
  GraphQL.Core.Response,
  GraphQL.Monday.Connection,
  GraphQL.Monday.Schema,
  GraphQL.Monday.Extractor;

type
  TMondayFilterOperator = (
    foAnyOf, foNotAnyOf,
    foIsEmpty, foIsNotEmpty,
    foGreaterThan, foLowerThan,
    foContainsText, foNotContainsText
  );

  TMondayFilterRule = class(TCollectionItem)
  private
    FColumnId:     string;
    FCompareValue: string;
    FOperator:     TMondayFilterOperator;
  public
    function GetDisplayName: string; override;
  published
    property ColumnId:     string                read FColumnId     write FColumnId;
    property CompareValue: string                read FCompareValue write FCompareValue;
    property Operator:     TMondayFilterOperator read FOperator     write FOperator;
  end;

  TMondayFilterRules = class(TOwnedCollection)
  private
    function GetItem(Index: Integer): TMondayFilterRule;
  public
    constructor Create(AOwner: TPersistent);
    function Add: TMondayFilterRule;
    function ToGraphQL(ASchema: TMondayBoardSchema; ABoardId: Int64): string;
    property Items[Index: Integer]: TMondayFilterRule read GetItem; default;
  end;

  TMondayDataSet = class(TGraphQLDataSet)
  private
    FBoardId:     Int64;
    FAutoFetchAll: Boolean;
    FSchema:      TMondayBoardSchema;
    FFilterRules: TMondayFilterRules;
    FColumns: TStringList;
    FResolvedColumns: TStringList;   // ids behind Columns (titles resolved); set by DefineFields
    FUseColumnTitles: Boolean;
    FSchemaMaxAgeMinutes: Integer;
    function  ColumnsFilterActive: Boolean;
    procedure ResolveColumns(const ACols: TArray<TMondayColumnDef>; ASchemaKnown: Boolean);
    function  EffectiveSchemaMaxAge: Integer;
    function  GetMondayConnection: TMondayConnection;
    procedure SetMondayConnection(AValue: TMondayConnection);
    function  BuildQueryParams: string;
    function  GetColumns: TStrings;
    procedure SetColumns(AValue: TStrings);
    function  BuildItemFields: string;
    // Builds the JSON value monday.com expects for one column of the given type
    // (plain string for text/numbers, objects for status/date/checkbox/...).
    function  BuildColumnValue(const AColumnId: string; const AValue: Variant): TJSONValue;
  protected
    procedure SetConnection(AValue: TGraphQLConnection); override;
    procedure DefineFields; override;
    procedure PrepareOpen; override;
    procedure LoadInitialData; override;
    procedure DoAfterOpen; override;
    function  BuildQuery(const ACursor: string): string; override;
    function  BuildMutation(const ADelta: TGraphQLDelta): TArray<string>; override;
    procedure DoMutationApplied(const ADelta: TGraphQLDelta;
                                AMutationIndex: Integer;
                                const AResponse: IGraphQLResponse); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor  Destroy; override;
    property Schema: TMondayBoardSchema read FSchema;
    // The monday.com colour of a status label in the status column behind AFieldName (the field
    // name is the column id), e.g. for painting grid cells. The overload without a label uses
    // the field's value in the current record - which is the cell being painted when it is called
    // from a grid's OnDrawColumnCell. False for fields that are not status columns, labels the
    // schema does not know, or before the schema has been fetched. Never makes a request.
    function  TryGetStatusColor(const AFieldName, ALabel: string;
                                out AColor: TMondayLabelColor): Boolean; overload;
    function  TryGetStatusColor(const AFieldName: string;
                                out AColor: TMondayLabelColor): Boolean; overload;
  published
    property Connection:   TMondayConnection  read GetMondayConnection write SetMondayConnection;
    property BoardId:      Int64              read FBoardId      write FBoardId      default 0;
    property FilterRules:  TMondayFilterRules read FFilterRules;
    property AutoFetchAll: Boolean            read FAutoFetchAll write FAutoFetchAll default False;
    // Column ids or titles to include (empty = all). Titles are matched case-insensitively
    // after ids; an unknown or ambiguous name raises EGraphQLError when the dataset opens.
    property Columns: TStrings read GetColumns write SetColumns;
    // When True (default) the grid header (TField.DisplayLabel) is the monday.com column
    // title; FieldName always stays the column id.
    property UseColumnTitles: Boolean read FUseColumnTitles write FUseColumnTitles default True;
    property SchemaMaxAgeMinutes: Integer read FSchemaMaxAgeMinutes
                                           write FSchemaMaxAgeMinutes
                                           default -1;
  end;

implementation

uses
  GraphQL.Core.Errors,
  GraphQL.Monday.TypeMapper;

{ TMondayFilterRule }

function TMondayFilterRule.GetDisplayName: string;
begin
  if FColumnId <> '' then
    Result := FColumnId
  else
    Result := inherited GetDisplayName;
end;

{ TMondayFilterRules }

constructor TMondayFilterRules.Create(AOwner: TPersistent);
begin
  inherited Create(AOwner, TMondayFilterRule);
end;

function TMondayFilterRules.Add: TMondayFilterRule;
begin
  Result := TMondayFilterRule(inherited Add);
end;

function TMondayFilterRules.GetItem(Index: Integer): TMondayFilterRule;
begin
  Result := TMondayFilterRule(inherited GetItem(Index));
end;

function TMondayFilterRules.ToGraphQL(ASchema: TMondayBoardSchema; ABoardId: Int64): string;
const
  OPERATOR_NAMES: array[TMondayFilterOperator] of string = (
    'any_of', 'not_any_of', 'is_empty', 'is_not_empty',
    'greater_than', 'lower_than', 'contains_text', 'not_contains_text'
  );
var
  LRules:   TArray<string>;
  I:        Integer;
  LRule:    TMondayFilterRule;
  LColType: string;
  LParts:   TArray<string>;
  LPart:    string;
  LTrimmed: string;
  LVals:    string;
  LNum:     Int64;
  LIdx:     string;
begin
  if Count = 0 then
    Exit('[]');
  SetLength(LRules, Count);
  for I := 0 to Count - 1 do
  begin
    LRule := Items[I];
    if LRule.Operator in [TMondayFilterOperator.foIsEmpty,
                           TMondayFilterOperator.foIsNotEmpty] then
      // compare_value is non-null in monday's schema, so these two send an empty list
      LRules[I] := Format('{column_id:%s,compare_value:[],operator:%s}',
                          [GraphQLStringLiteral(LRule.ColumnId), OPERATOR_NAMES[LRule.Operator]])
    else
    begin
      if ASchema <> nil then
        LColType := ASchema.GetColumnType(ABoardId, LRule.ColumnId)
      else
        LColType := '';

      LParts := LRule.CompareValue.Split([',']);
      LVals  := '';
      for LPart in LParts do
      begin
        if LVals <> '' then LVals := LVals + ',';
        LTrimmed := LPart.Trim;
        if LColType = 'status' then
        begin
          // Status columns: resolve label text to integer index.
          // If already numeric (user called FindStatusIndex explicitly), pass through.
          if TryStrToInt64(LTrimmed, LNum) then
            LVals := LVals + LTrimmed
          else
          begin
            LIdx := ASchema.FindStatusIndex(ABoardId, LRule.ColumnId, LTrimmed);
            if LIdx <> '' then
              LVals := LVals + LIdx
            else
              LVals := LVals + GraphQLStringLiteral(LTrimmed);  // unknown label, best effort
          end;
        end
        else
        begin
          // Other columns: integers unquoted (numbers columns), strings quoted.
          if TryStrToInt64(LTrimmed, LNum) then
            LVals := LVals + LTrimmed
          else
            LVals := LVals + GraphQLStringLiteral(LTrimmed);
        end;
      end;
      LRules[I] := Format('{column_id:%s,compare_value:[%s],operator:%s}',
                          [GraphQLStringLiteral(LRule.ColumnId), LVals, OPERATOR_NAMES[LRule.Operator]]);
    end;
  end;
  Result := '[' + String.Join(',', LRules) + ']';
end;

{ TMondayDataSet }

constructor TMondayDataSet.Create(AOwner: TComponent);
begin
  inherited;
  FAutoFetchAll        := False;
  FFilterRules         := TMondayFilterRules.Create(Self);
  FColumns                := TStringList.Create;
  FColumns.CaseSensitive  := False;
  FResolvedColumns        := TStringList.Create;
  FResolvedColumns.CaseSensitive := False;
  FUseColumnTitles        := True;
  FSchemaMaxAgeMinutes    := -1;
end;

destructor TMondayDataSet.Destroy;
begin
  FSchema.Free;
  FResolvedColumns.Free;
  FColumns.Free;
  FFilterRules.Free;
  inherited;
end;

function TMondayDataSet.GetMondayConnection: TMondayConnection;
begin
  Result := FConnection as TMondayConnection;
end;

procedure TMondayDataSet.SetMondayConnection(AValue: TMondayConnection);
begin
  SetConnection(AValue);
end;

// Also runs when the connection is freed, so the schema cache never outlives it
procedure TMondayDataSet.SetConnection(AValue: TGraphQLConnection);
begin
  if AValue = FConnection then
    Exit;
  inherited;
  FreeAndNil(FSchema);
  if AValue <> nil then
    FSchema := TMondayBoardSchema.Create(AValue as TMondayConnection);
end;

function TMondayDataSet.EffectiveSchemaMaxAge: Integer;
begin
  if FSchemaMaxAgeMinutes >= 0 then
    Result := FSchemaMaxAgeMinutes
  else if FConnection <> nil then
    Result := (FConnection as TMondayConnection).SchemaMaxAgeMinutes
  else
    Result := 0;
end;

procedure TMondayDataSet.PrepareOpen;
begin
  if ResponseExtractor = nil then
    ResponseExtractor := TMondayResponseExtractor.Create;
  inherited;
end;

procedure TMondayDataSet.LoadInitialData;
begin
  inherited;
  if FAutoFetchAll then
  begin
    while CurrentCursor <> '' do
      FetchNextPage;
    First;
  end;
end;

function TMondayDataSet.ColumnsFilterActive: Boolean;
var
  I: Integer;
begin
  for I := 0 to FColumns.Count - 1 do
    if FColumns[I].Trim <> '' then
      Exit(True);
  Result := False;
end;

procedure TMondayDataSet.ResolveColumns(const ACols: TArray<TMondayColumnDef>;
  ASchemaKnown: Boolean);
var
  I:         Integer;
  LName:     string;
  LId:       string;
  LAmbiguous: Boolean;
begin
  FResolvedColumns.Clear;
  for I := 0 to FColumns.Count - 1 do
  begin
    LName := FColumns[I].Trim;
    if (LName = '') or SameText(LName, 'id') or SameText(LName, 'name') then
      Continue;   // id and name are always present

    if ASchemaKnown then
    begin
      LId := TMondayBoardSchema.ResolveColumnId(ACols, LName, LAmbiguous);
      if LAmbiguous then
        raise EGraphQLError.CreateFmt(
          'Columns: "%s" matches more than one column title on board %d; use the column id instead',
          [LName, FBoardId]);
      if LId = '' then
        raise EGraphQLError.CreateFmt(
          'Columns: no column with id or title "%s" on board %d', [LName, FBoardId]);
      if SameText(LId, 'name') then
        Continue;
    end
    else
      LId := LName;

    if FResolvedColumns.IndexOf(LId) < 0 then
      FResolvedColumns.Add(LId);
  end;
end;

procedure TMondayDataSet.DefineFields;
var
  LCols:      TArray<TMondayColumnDef>;
  LCol:       TMondayColumnDef;
  LSize:      Integer;
  LIdLabel:   string;
  LNameLabel: string;
  LLabel:     string;
begin
  LCols := [];
  if FSchema <> nil then
    LCols := FSchema.GetColumns(FBoardId, EffectiveSchemaMaxAge);
  ResolveColumns(LCols, FSchema <> nil);

  LIdLabel   := '';
  LNameLabel := '';
  if FUseColumnTitles then
  begin
    LIdLabel   := 'ID';
    LNameLabel := 'Name';
    for LCol in LCols do
      if (LCol.Id = 'name') and (LCol.Title <> '') then
        LNameLabel := LCol.Title;   // the board may have renamed its name column
  end;

  AddGraphQLField('id',   'ID',     ftWideString, 20,  True,  LIdLabel);
  AddGraphQLField('name', 'String', ftWideString, 255, False, LNameLabel);
  for LCol in LCols do
  begin
    if LCol.Id = 'name' then Continue;
    if ColumnsFilterActive and (FResolvedColumns.IndexOf(LCol.Id) < 0) then Continue;
    // Status labels are short; text, long text, dropdown, people and the rest are not
    if LCol.FieldType <> ftWideString then LSize := 0
    else if LCol.ColumnType = 'status' then LSize := 255
    else LSize := 4000;
    if FUseColumnTitles then LLabel := LCol.Title else LLabel := '';
    AddGraphQLField(LCol.Id, LCol.ColumnType, LCol.FieldType, LSize, False, LLabel);
  end;
end;
function TMondayDataSet.BuildQueryParams: string;
var
  LParts: TArray<string>;
begin
  LParts := [];
  if FFilterRules.Count > 0 then
    LParts := LParts + ['rules:' + FFilterRules.ToGraphQL(FSchema, FBoardId)];
  if Length(LParts) = 0 then
    Result := ''
  else
    Result := 'query_params:{' + String.Join(',', LParts) + '}';
end;

function TMondayDataSet.GetColumns: TStrings;
begin
  Result := FColumns;
end;

procedure TMondayDataSet.SetColumns(AValue: TStrings);
begin
  FColumns.Assign(AValue);
end;

function TMondayDataSet.BuildItemFields: string;
var
  LIds: TArray<string>;
  I:    Integer;
begin
  // FResolvedColumns holds ids only (titles already resolved by DefineFields)
  if FResolvedColumns.Count = 0 then
    Exit('id name column_values{id text value}');

  SetLength(LIds, FResolvedColumns.Count);
  for I := 0 to FResolvedColumns.Count - 1 do
    LIds[I] := GraphQLStringLiteral(FResolvedColumns[I]);
  Result := Format('id name column_values(ids:[%s]){id text value}',
                   [String.Join(',', LIds)]);
end;
function TMondayDataSet.BuildQuery(const ACursor: string): string;
var
  LArgs:    string;
  LQParams: string;
begin
  LQParams := BuildQueryParams;
  LArgs    := Format('limit:%d', [FPageSize]);
  if ACursor <> '' then
    LArgs := LArgs + Format(',cursor:%s', [GraphQLStringLiteral(ACursor)]);
  if LQParams <> '' then
  begin
    LArgs  := LArgs + ',' + LQParams;
    // Omit items_count: board total is misleading when any filter is active
    Result := Format('query{boards(ids:[%d]){items_page(%s){cursor items{%s}}}}',
                     [FBoardId, LArgs, BuildItemFields]);
  end
  else
    Result := Format('query{boards(ids:[%d]){items_page(%s){cursor items{%s}}items_count}}',
                     [FBoardId, LArgs, BuildItemFields]);
end;

procedure TMondayDataSet.DoMutationApplied(const ADelta: TGraphQLDelta;
  AMutationIndex: Integer; const AResponse: IGraphQLResponse);
var
  LCreated: TJSONObject;
  LNewId:   string;
  LIdField: TField;
begin
  // After create_item the server-assigned id must be written back, otherwise the
  // new row has no id and any later edit or delete would target item_id:"".
  if ADelta.Operation <> TGraphQLOperation.goInsert then Exit;
  if AResponse.Data = nil then Exit;
  LCreated := AResponse.Data.GetValue<TJSONObject>('create_item', nil);
  if LCreated = nil then Exit;
  LNewId   := LCreated.GetValue<string>('id', '');
  LIdField := FindField('id');
  if (LNewId = '') or (LIdField = nil) then Exit;
  Edit;
  LIdField.AsString := LNewId;
  Post;
end;

procedure TMondayDataSet.DoAfterOpen;
var
  LField: TField;
begin
  // Columns whose type cannot be written from a text field are read-only, so the grid
  // refuses the edit up front instead of failing later in ApplyUpdates.
  if not (csDesigning in ComponentState) then
    for LField in Fields do
      if not TMondayBoardSchema.IsWritableColumnType(
               FSchema.GetColumnType(FBoardId, LField.FieldName)) then
        LField.ReadOnly := True;
  inherited;
end;

function TMondayDataSet.TryGetStatusColor(const AFieldName, ALabel: string;
  out AColor: TMondayLabelColor): Boolean;
begin
  Result := (FSchema <> nil) and (ALabel <> '') and
            FSchema.TryGetLabelColor(FBoardId, AFieldName, ALabel, AColor);
end;

function TMondayDataSet.TryGetStatusColor(const AFieldName: string;
  out AColor: TMondayLabelColor): Boolean;
var
  LField: TField;
begin
  LField := FindField(AFieldName);
  Result := (LField <> nil) and TryGetStatusColor(AFieldName, LField.AsString, AColor);
end;

function TMondayDataSet.BuildColumnValue(const AColumnId: string;
  const AValue: Variant): TJSONValue;
var
  LType:    string;
  LText:    string;
  LIsEmpty: Boolean;
  LObj:     TJSONObject;
  LArr:     TJSONArray;
  LPart:    string;
  LBool:    Boolean;
  LFmt:     TFormatSettings;
begin
  LFmt     := TFormatSettings.Invariant;
  LIsEmpty := VarIsNull(AValue) or VarIsEmpty(AValue);
  if LIsEmpty then
    LText := ''
  else if VarIsType(AValue, varDate) then
    LText := FormatDateTime('yyyy-mm-dd', VarToDateTime(AValue), LFmt)
  else if VarIsType(AValue, [varSingle, varDouble, varCurrency]) then
    LText := FloatToStr(Double(AValue), LFmt)
  else
    LText := VarToStr(AValue);
  LText := LText.Trim;

  LType := FSchema.GetColumnType(FBoardId, AColumnId);

  // name / text / long text and unknown columns: plain string (empty clears).
  if (LType = '') or (LType = 'name') or (LType = 'text') or (LType = 'numbers') then
    Exit(TJSONString.Create(LText));

  // Everything below clears with JSON null when the field is empty.
  if LText = '' then
    Exit(TJSONNull.Create);

  if LType = 'long_text' then
  begin
    LObj := TJSONObject.Create;
    LObj.AddPair('text', LText);
    Exit(LObj);
  end;

  if LType = 'status' then
  begin
    LObj := TJSONObject.Create;
    LObj.AddPair('label', LText);
    Exit(LObj);
  end;

  if LType = 'date' then
  begin
    LObj := TJSONObject.Create;
    LObj.AddPair('date', LText);
    Exit(LObj);
  end;

  if LType = 'checkbox' then
  begin
    if VarIsType(AValue, varBoolean) then
      LBool := AValue
    else
      LBool := SameText(LText, 'true') or (LText = '1') or SameText(LText, 'yes');
    LObj := TJSONObject.Create;
    if LBool then
      LObj.AddPair('checked', 'true')
    else
      LObj.AddPair('checked', 'false');
    Exit(LObj);
  end;

  if LType = 'dropdown' then
  begin
    LArr := TJSONArray.Create;
    for LPart in LText.Split([',']) do
      if LPart.Trim <> '' then
        LArr.Add(LPart.Trim);
    LObj := TJSONObject.Create;
    LObj.AddPair('labels', LArr);
    Exit(LObj);
  end;

  if LType = 'rating' then
  begin
    LObj := TJSONObject.Create;
    LObj.AddPair('rating', TJSONNumber.Create(StrToIntDef(LText, 0)));
    Exit(LObj);
  end;

  if LType = 'email' then
  begin
    LObj := TJSONObject.Create;
    LObj.AddPair('email', LText);
    LObj.AddPair('text', LText);
    Exit(LObj);
  end;

  raise EGraphQLError.CreateFmt(
    'Column "%s" has type "%s", which cannot be written from a text field yet.',
    [AColumnId, LType]);
end;

function TMondayDataSet.BuildMutation(const ADelta: TGraphQLDelta): TArray<string>;
var
  LItemId:    string;
  LItemName:  string;
  LColValues: TJSONObject;
  LChange:    TGraphQLFieldChange;
begin
  SetLength(Result, 0);
  LItemId   := '';
  LItemName := '';

  for LChange in ADelta.KeyFields do
    if SameText(LChange.FieldName, 'id') then
      LItemId := VarToStr(LChange.NewValue);

  case ADelta.Operation of
    TGraphQLOperation.goDelete:
    begin
      SetLength(Result, 1);
      Result[0] := Format('mutation{delete_item(item_id:%s){id}}', [GraphQLIdLiteral(LItemId)]);
    end;

    TGraphQLOperation.goInsert:
    begin
      LColValues := TJSONObject.Create;
      try
        for LChange in ADelta.FieldChanges do
          if SameText(LChange.FieldName, 'name') then
            LItemName := VarToStr(LChange.NewValue)
          else
            LColValues.AddPair(LChange.FieldName,
              BuildColumnValue(LChange.FieldName, LChange.NewValue));
        SetLength(Result, 1);
        Result[0] := Format(
          'mutation{create_item(board_id:%d,item_name:%s,column_values:%s){id}}',
          [FBoardId, GraphQLStringLiteral(LItemName),
           GraphQLStringLiteral(LColValues.ToJSON)]);
      finally
        LColValues.Free;
      end;
    end;

    TGraphQLOperation.goUpdate:
    begin
      LColValues := TJSONObject.Create;
      try
        for LChange in ADelta.FieldChanges do
          LColValues.AddPair(LChange.FieldName,
            BuildColumnValue(LChange.FieldName, LChange.NewValue));
        SetLength(Result, 1);
        Result[0] := Format(
          'mutation{change_multiple_column_values(item_id:%s,board_id:%d,column_values:%s){id}}',
          [GraphQLIdLiteral(LItemId), FBoardId,
           GraphQLStringLiteral(LColValues.ToJSON)]);
      finally
        LColValues.Free;
      end;
    end;
  end;
end;

end.
