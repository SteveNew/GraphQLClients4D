{*
 * GraphQL.Core.Query
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * TGraphQLQuery - a dataset that runs GraphQL text you write, the counterpart of FireDAC's
 * TFDQuery (SQL text) next to TFDTable (generated SQL). It works with any
 * TGraphQLConnection, including TMondayConnection. The fields are inferred from the rows of the
 * first page. Read-only unless mutation templates are set (InsertMutation, UpdateMutation,
 * DeleteMutation - the counterpart of TFDUpdateSQL), which write grid edits back through
 * ApplyUpdates.
 *}

unit GraphQL.Core.Query;

interface

uses
  System.Classes, System.SysUtils, System.JSON,
  Data.DB,
  GraphQL.Core.Delta,
  GraphQL.Core.Response,
  GraphQL.Core.DataSet;

type
  TGraphQLQuery = class(TGraphQLDataSet)
  private
    FQuery:          TStrings;
    FQueryVariables: TStrings;
    FItemsPath:      string;
    FCursorPath:     string;
    FTotalCountPath: string;
    FRawExtractor:   IInterface;           // the path extractor this component created
    FFirstPage:      IGraphQLResponse;     // fetched by DefineFields, reused by LoadInitialData
    FCallVariables:  TJSONObject;          // variables of the running Execute call (not owned)
    FInsertMutation: TStrings;
    FUpdateMutation: TStrings;
    FDeleteMutation: TStrings;
    FMutationResults: TStrings;            // 'Field=path' lines applied after a successful write
    procedure SetQuery(AValue: TStrings);
    procedure SetQueryVariables(AValue: TStrings);
    procedure SetInsertMutation(AValue: TStrings);
    procedure SetUpdateMutation(AValue: TStrings);
    procedure SetDeleteMutation(AValue: TStrings);
    procedure SetMutationResults(AValue: TStrings);
    function  ParseQueryVariables: TJSONObject;
    function  FieldValueToJSON(AField: TField; const AValue: Variant): TJSONValue;
    function  BindTemplateVariables(const ATemplate, ATemplateName: string;
                                    AOperation: TGraphQLOperation): TJSONObject;
    procedure ApplyWritePermissions;
    procedure EnsureExtractor;
    procedure InferFieldDefs(AItems: TJSONArray; AHasMorePages: Boolean);
    procedure FieldDefsFromPersistentFields;
  protected
    procedure PrepareOpen; override;
    procedure DefineFields; override;
    procedure LoadInitialData; override;
    function  BuildQuery(const ACursor: string): string; override;
    function  BuildVariables(const ACursor: string): TJSONObject; override;
    function  ExecutePage(const ACursor: string): IGraphQLResponse; override;
    function  BuildMutation(const ADelta: TGraphQLDelta): TArray<string>; override;
    function  BuildMutationRequests(const ADelta: TGraphQLDelta): TArray<TGraphQLMutationRequest>; override;
    procedure DoMutationApplied(const ADelta: TGraphQLDelta; AMutationIndex: Integer;
                                const AResponse: IGraphQLResponse); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor  Destroy; override;
    // Sends Query once and returns the response - the TFDQuery.ExecSQL counterpart, meant
    // for mutations (or any query whose rows you do not want in the dataset). It does not
    // open or touch the dataset, so it also works on a closed or open one. Variables come
    // from QueryVariables ($limit / $cursor are filled as for Open); entries of AVariables
    // are added on top and win. The caller keeps ownership of AVariables. Raises
    // EGraphQLResponseError when the response carries errors[]. Read results from
    // Response.Data, e.g. TGraphQLPathExtractor.ResolvePath(Response.Data, 'create_item.id').
    function  Execute: IGraphQLResponse; reintroduce; overload;
    function  Execute(AVariables: TJSONObject): IGraphQLResponse; reintroduce; overload;
  published
    // The GraphQL text. If it uses $limit and/or $cursor, those variables are filled from
    // PageSize and the paging cursor, so FetchNextPage and AutoFetch-style loops work.
    property Query:          TStrings read FQuery          write SetQuery;
    // Optional JSON object with more variables; its entries win over limit / cursor.
    property QueryVariables: TStrings read FQueryVariables write SetQueryVariables;
    // Where the rows are inside the response's data object, e.g. 'boards[0].items_page.items'.
    // Required unless a ResponseExtractor is assigned.
    property ItemsPath:      string   read FItemsPath      write FItemsPath;
    // Optional: path to the next-page cursor (empty or null = last page).
    property CursorPath:     string   read FCursorPath     write FCursorPath;
    // Optional: path to the total item count.
    property TotalCountPath: string   read FTotalCountPath write FTotalCountPath;
    // Write-back templates, used by ApplyUpdates (set CachedUpdates := True). Each is a GraphQL
    // mutation whose variables are bound by name from the changed row: $name is the field's
    // current value, $old_name its original value (null for an inserted row); for a deleted
    // row every variable is the original value. A variable that is not a field can come from
    // QueryVariables (e.g. a board id); any other name raises EGraphQLError. Values are sent
    // as typed JSON (numbers, booleans, null, ISO dates), never pasted into the text.
    // A dataset with no template stays read-only; with only some, only those changes are
    // allowed (UpdateOptions.EnableInsert / EnableUpdate / EnableDelete).
    property InsertMutation: TStrings read FInsertMutation write SetInsertMutation;
    property UpdateMutation: TStrings read FUpdateMutation write SetUpdateMutation;
    property DeleteMutation: TStrings read FDeleteMutation write SetDeleteMutation;
    // Server-generated values to copy back into the row after an insert or update, one
    // 'Field=path' per line, the path read from the mutation's response data, e.g.
    // 'id=create_item.id'.
    property MutationResults: TStrings read FMutationResults write SetMutationResults;
  end;

implementation

uses
  System.Math, System.RegularExpressions, System.Generics.Collections,
  System.Variants, System.DateUtils,
  GraphQL.Core.Errors,
  GraphQL.Core.Extractor,
  GraphQL.Core.PathExtractor;

{ TGraphQLQuery }

constructor TGraphQLQuery.Create(AOwner: TComponent);
begin
  inherited;
  FQuery          := TStringList.Create;
  FQueryVariables := TStringList.Create;
  FInsertMutation := TStringList.Create;
  FUpdateMutation := TStringList.Create;
  FDeleteMutation := TStringList.Create;
  FMutationResults := TStringList.Create;
end;

destructor TGraphQLQuery.Destroy;
begin
  FMutationResults.Free;
  FDeleteMutation.Free;
  FUpdateMutation.Free;
  FInsertMutation.Free;
  FQueryVariables.Free;
  FQuery.Free;
  inherited;
end;

procedure TGraphQLQuery.SetQuery(AValue: TStrings);
begin
  FQuery.Assign(AValue);
end;

procedure TGraphQLQuery.SetQueryVariables(AValue: TStrings);
begin
  FQueryVariables.Assign(AValue);
end;

procedure TGraphQLQuery.SetInsertMutation(AValue: TStrings);
begin
  FInsertMutation.Assign(AValue);
end;

procedure TGraphQLQuery.SetUpdateMutation(AValue: TStrings);
begin
  FUpdateMutation.Assign(AValue);
end;

procedure TGraphQLQuery.SetDeleteMutation(AValue: TStrings);
begin
  FDeleteMutation.Assign(AValue);
end;

procedure TGraphQLQuery.SetMutationResults(AValue: TStrings);
begin
  FMutationResults.Assign(AValue);
end;

function TGraphQLQuery.BuildQuery(const ACursor: string): string;
begin
  Result := FQuery.Text;
end;

// ApplyUpdates goes through BuildMutationRequests, which carries the variables.
function TGraphQLQuery.BuildMutation(const ADelta: TGraphQLDelta): TArray<string>;
begin
  raise EGraphQLError.Create('TGraphQLQuery writes changes through its mutation templates');
end;

// QueryVariables as a JSON object (caller frees); nil when it is empty.
function TGraphQLQuery.ParseQueryVariables: TJSONObject;
var
  LParsed: TJSONValue;
begin
  Result := nil;
  if Trim(FQueryVariables.Text) = '' then Exit;
  LParsed := TJSONObject.ParseJSONValue(FQueryVariables.Text);
  if not (LParsed is TJSONObject) then
  begin
    LParsed.Free;
    raise EGraphQLError.Create('TGraphQLQuery: QueryVariables must be a JSON object');
  end;
  Result := TJSONObject(LParsed);
end;

// The user's QueryVariables plus $limit and $cursor when the text declares them.
function TGraphQLQuery.BuildVariables(const ACursor: string): TJSONObject;
var
  LPair: TJSONPair;
  LText: string;
begin
  LText  := FQuery.Text;
  Result := ParseQueryVariables;
  if Result = nil then
    Result := TJSONObject.Create;

  try
    if TRegEx.IsMatch(LText, '\$limit\b') and (Result.GetValue('limit') = nil) then
      Result.AddPair('limit', TJSONNumber.Create(FPageSize));
    if TRegEx.IsMatch(LText, '\$cursor\b') and (Result.GetValue('cursor') = nil) then
    begin
      if ACursor = '' then
        Result.AddPair('cursor', TJSONNull.Create)
      else
        Result.AddPair('cursor', ACursor);
    end;
  except
    Result.Free;
    raise;
  end;
  // Variables given to Execute(AVariables) win over everything else.
  if (FCallVariables <> nil) and (FCallVariables.Count > 0) then
  begin
    if Result = nil then
      Result := TJSONObject.Create;
    for LPair in FCallVariables do
    begin
      Result.RemovePair(LPair.JsonString.Value).Free;
      Result.AddPair(LPair.JsonString.Value, LPair.JsonValue.Clone as TJSONValue);
    end;
  end;
  if (Result <> nil) and (Result.Count = 0) then
    FreeAndNil(Result);
end;

function TGraphQLQuery.Execute: IGraphQLResponse;
begin
  Result := Execute(nil);
end;

function TGraphQLQuery.Execute(AVariables: TJSONObject): IGraphQLResponse;
begin
  if Trim(FQuery.Text) = '' then
    raise EGraphQLError.Create('TGraphQLQuery.Execute: Query is empty');
  if FConnection = nil then
    raise EGraphQLError.Create('TGraphQLQuery.Execute: Connection is not assigned');
  FCallVariables := AVariables;
  try
    Result := inherited ExecutePage('');   // sends Query + variables, raises on errors[]
  finally
    FCallVariables := nil;
  end;
end;

// Typed JSON for a row value: numbers and booleans stay numbers and booleans, dates become
// ISO strings, null stays null, a memo holding a JSON object/array becomes that JSON.
function TGraphQLQuery.FieldValueToJSON(AField: TField; const AValue: Variant): TJSONValue;
var
  LText:   string;
  LParsed: TJSONValue;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then
    Exit(TJSONNull.Create);

  case AField.DataType of
    ftSmallint, ftInteger, ftWord, ftShortint, ftByte, ftLargeint, ftAutoInc, ftLongWord:
      Result := TJSONNumber.Create(Int64(AValue));
    ftFloat, ftSingle, ftExtended, ftCurrency, ftBCD, ftFMTBcd:
      // Whole numbers go out as 7, not 7.0: an Int variable refuses a fraction part
      if (Frac(Double(AValue)) = 0) and (Abs(Double(AValue)) < 9007199254740992.0) then
        Result := TJSONNumber.Create(Int64(Trunc(Double(AValue))))
      else
        Result := TJSONNumber.Create(Double(AValue));
    ftBoolean:
      Result := TJSONBool.Create(Boolean(AValue));
    ftDate:
      Result := TJSONString.Create(
        FormatDateTime('yyyy-mm-dd', VarToDateTime(AValue), TFormatSettings.Invariant));
    ftTime, ftDateTime, ftTimeStamp:
      Result := TJSONString.Create(DateToISO8601(VarToDateTime(AValue), True));
    ftMemo, ftWideMemo:
    begin
      LText := Trim(VarToStr(AValue));
      LParsed := nil;
      if (LText.StartsWith('{') or LText.StartsWith('[')) then
        LParsed := TJSONObject.ParseJSONValue(LText);
      if LParsed <> nil then
        Result := LParsed
      else
        Result := TJSONString.Create(VarToStr(AValue));
    end;
  else
    Result := TJSONString.Create(VarToStr(AValue));
  end;
end;

// Builds the variables object for one write-back request. Every $name in the template is
// bound: to the row (see the property comment), else to a QueryVariables entry, else an error.
function TGraphQLQuery.BindTemplateVariables(const ATemplate, ATemplateName: string;
  AOperation: TGraphQLOperation): TJSONObject;
var
  LMatch:  TMatch;
  LName:   string;
  LField:  TField;
  LOld:    Boolean;
  LValue:  Variant;
  LStatic: TJSONObject;
  LFound:  TJSONValue;
begin
  Result  := TJSONObject.Create;
  LStatic := nil;
  try
    LStatic := ParseQueryVariables;
    for LMatch in TRegEx.Matches(ATemplate, '\$([A-Za-z_][A-Za-z0-9_]*)') do
    begin
      LName := LMatch.Groups[1].Value;
      if Result.GetValue(LName) <> nil then
        Continue;

      LOld   := False;
      LField := nil;
      if LName.StartsWith('old_', True) then
      begin
        LField := FindField(LName.Substring(4));
        LOld   := LField <> nil;
      end;
      if LField = nil then
        LField := FindField(LName);

      if LField <> nil then
      begin
        if LOld or (AOperation = TGraphQLOperation.goDelete) then
        begin
          if AOperation = TGraphQLOperation.goInsert then
            LValue := Null            // a new row has no original value
          else
            LValue := LField.OldValue;
        end
        else
          LValue := LField.Value;
        Result.AddPair(LName, FieldValueToJSON(LField, LValue));
        Continue;
      end;

      LFound := nil;
      if LStatic <> nil then
        LFound := LStatic.GetValue(LName);
      if LFound = nil then
        raise EGraphQLError.CreateFmt(
          '%s uses $%s, which is neither a field of the dataset nor an entry of QueryVariables',
          [ATemplateName, LName]);
      Result.AddPair(LName, LFound.Clone as TJSONValue);
    end;
  except
    Result.Free;
    LStatic.Free;
    raise;
  end;
  LStatic.Free;
end;

function TGraphQLQuery.BuildMutationRequests(const ADelta: TGraphQLDelta): TArray<TGraphQLMutationRequest>;
var
  LTemplate: string;
  LName:     string;
begin
  case ADelta.Operation of
    TGraphQLOperation.goInsert:
    begin
      LTemplate := FInsertMutation.Text;
      LName     := 'InsertMutation';
    end;
    TGraphQLOperation.goUpdate:
    begin
      LTemplate := FUpdateMutation.Text;
      LName     := 'UpdateMutation';
    end;
  else
    LTemplate := FDeleteMutation.Text;
    LName     := 'DeleteMutation';
  end;
  if Trim(LTemplate) = '' then
    raise EGraphQLError.CreateFmt('TGraphQLQuery: %s is empty, so this change cannot be written back',
      [LName]);

  SetLength(Result, 1);
  Result[0].Query     := LTemplate;
  Result[0].Variables := BindTemplateVariables(LTemplate, LName, ADelta.Operation);
end;

// Copies server-generated values (MutationResults) from the response into the row.
procedure TGraphQLQuery.DoMutationApplied(const ADelta: TGraphQLDelta;
  AMutationIndex: Integer; const AResponse: IGraphQLResponse);
var
  I:        Integer;
  LField:   TField;
  LValue:   TJSONValue;
  LEditing: Boolean;
  LWasIns:  Boolean;
  LWasUpd:  Boolean;
  LWasDel:  Boolean;
  LFieldRO: Boolean;
begin
  inherited;
  if (ADelta.Operation = TGraphQLOperation.goDelete) or (FMutationResults.Count = 0) or
     (AResponse.Data = nil) then
    Exit;

  LEditing := False;
  LWasIns  := UpdateOptions.EnableInsert;   // ReadOnly is just all three Enable* flags off,
  LWasUpd  := UpdateOptions.EnableUpdate;   // so they are saved and restored one by one
  LWasDel  := UpdateOptions.EnableDelete;
  UpdateOptions.EnableUpdate := True;       // a dataset that only allows inserts must still take the id
  try
    try
      for I := 0 to FMutationResults.Count - 1 do
      begin
        LField := FindField(Trim(FMutationResults.Names[I]));   // "id = a.b" is as good as "id=a.b"
        if LField = nil then Continue;
        LValue := TGraphQLPathExtractor.ResolvePath(AResponse.Data, Trim(FMutationResults.ValueFromIndex[I]));
        if (LValue = nil) or (LValue is TJSONNull) then Continue;
        if not LEditing then
        begin
          Edit;
          LEditing := True;
        end;
        LFieldRO := LField.ReadOnly;   // e.g. an id field kept read-only for the user
        LField.ReadOnly := False;
        try
          if (LValue is TJSONObject) or (LValue is TJSONArray) then
            LField.AsString := LValue.ToJSON([TJSONAncestor.TJSONOutputOption.EncodeBelow32])
          else
            LField.AsString := LValue.Value;
        finally
          LField.ReadOnly := LFieldRO;
        end;
      end;
      if LEditing then
        Post;
    except
      if LEditing and (State in dsEditModes) then
        Cancel;   // do not leave the row half-edited
      raise;
    end;
  finally
    UpdateOptions.EnableInsert := LWasIns;
    UpdateOptions.EnableUpdate := LWasUpd;
    UpdateOptions.EnableDelete := LWasDel;
  end;
end;

// With no template the dataset is read-only; otherwise only the templated changes are allowed.
procedure TGraphQLQuery.ApplyWritePermissions;
var
  LInsert, LUpdate, LDelete: Boolean;
begin
  LInsert := Trim(FInsertMutation.Text) <> '';
  LUpdate := Trim(FUpdateMutation.Text) <> '';
  LDelete := Trim(FDeleteMutation.Text) <> '';
  UpdateOptions.EnableInsert := LInsert;
  UpdateOptions.EnableUpdate := LUpdate;
  UpdateOptions.EnableDelete := LDelete;   // all three off is what FireDAC calls ReadOnly
end;
// LoadInitialData asks for page one again; hand it the page DefineFields already fetched.
function TGraphQLQuery.ExecutePage(const ACursor: string): IGraphQLResponse;
begin
  if (ACursor = '') and (FFirstPage <> nil) then
  begin
    Result     := FFirstPage;
    FFirstPage := nil;
    Exit;
  end;
  Result := inherited ExecutePage(ACursor);
end;

// Use the caller's extractor if there is one; otherwise one built from the paths.
procedure TGraphQLQuery.EnsureExtractor;
begin
  // Compare as IInterface: the same object can appear at different addresses per interface type.
  if (ResponseExtractor <> nil) and ((ResponseExtractor as IInterface) <> FRawExtractor) then
    Exit;
  if Trim(FItemsPath) = '' then
    raise EGraphQLError.Create('TGraphQLQuery: ItemsPath is required (or assign a ResponseExtractor)');
  FRawExtractor     := TGraphQLPathExtractor.Create(FItemsPath, FCursorPath, FTotalCountPath);
  ResponseExtractor := FRawExtractor as IGraphQLResponseExtractor;
end;

procedure TGraphQLQuery.PrepareOpen;
begin
  FFirstPage := nil;
  // Everything is allowed while the rows load; ApplyWritePermissions narrows it afterwards.
  UpdateOptions.ReadOnly := False;   // sets EnableInsert, EnableUpdate and EnableDelete
  EnsureExtractor;
  inherited;
end;

procedure TGraphQLQuery.LoadInitialData;
begin
  inherited;
  ApplyWritePermissions;
end;

// The first page is fetched here because the fields can only be inferred from real rows.
procedure TGraphQLQuery.DefineFields;
var
  LItems: TJSONArray;
begin
  if Trim(FQuery.Text) = '' then
    raise EGraphQLError.Create('TGraphQLQuery.Open: Query is empty');
  EnsureExtractor;

  FFirstPage := inherited ExecutePage('');
  LItems := ResponseExtractor.ExtractItems(FFirstPage.Data);
  try
    if (LItems <> nil) and (LItems.Count > 0) then
      InferFieldDefs(LItems, ResponseExtractor.ExtractCursor(FFirstPage.Data) <> '');
  finally
    LItems.Free;
  end;
  if FieldDefs.Count = 0 then
    FieldDefsFromPersistentFields;
  if FieldDefs.Count = 0 then
    raise EGraphQLError.Create('TGraphQLQuery.Open: the query returned no rows, so no ' +
      'fields could be inferred (check ItemsPath, or define persistent fields)');
end;

type
  TInferStat = record
    HasString, HasInt, HasFloat, HasBool, HasNested: Boolean;
    Fits32: Boolean;
    MaxLen: Integer;
  end;

// Derives FieldDefs from the keys of the rows on the first page: whole numbers become
// integer fields, other numbers float, booleans boolean, objects/arrays JSON text, and
// everything else (and mixed columns) Unicode text. Keys that only appear on later pages
// are not picked up. Because later values are unknown, text fields get the largest string
// size, and when there are more pages whole numbers (except "id") become float fields, so
// that a fraction further down still loads.
procedure TGraphQLQuery.InferFieldDefs(AItems: TJSONArray; AHasMorePages: Boolean);
const
  MAX_STRING_FIELD = 4000;
var
  LOrder: TList<string>;
  LStats: TDictionary<string, TInferStat>;
  LItem:  TJSONValue;
  LPair:  TJSONPair;
  LStat:  TInferStat;
  LName:  string;
  LValue: TJSONValue;
  LInt:   Int64;
begin
  LOrder := TList<string>.Create;
  LStats := TDictionary<string, TInferStat>.Create;
  try
    for LItem in AItems do
      for LPair in TJSONObject(LItem) do
      begin
        LName := LPair.JsonString.Value;
        if not LStats.TryGetValue(LName, LStat) then
        begin
          LStat := Default(TInferStat);
          LStat.Fits32 := True;
          LOrder.Add(LName);
        end;
        LValue := LPair.JsonValue;
        if LValue is TJSONNull then
          // no information
        else if LValue is TJSONBool then
          LStat.HasBool := True
        else if LValue is TJSONNumber then
        begin
          if TryStrToInt64(LValue.Value, LInt) then
          begin
            LStat.HasInt := True;
            if (LInt < Low(Integer)) or (LInt > High(Integer)) then
              LStat.Fits32 := False;
          end
          else
            LStat.HasFloat := True;
          LStat.MaxLen := Max(LStat.MaxLen, Length(LValue.Value));
        end
        else if (LValue is TJSONObject) or (LValue is TJSONArray) then
          LStat.HasNested := True
        else
        begin
          LStat.HasString := True;
          LStat.MaxLen := Max(LStat.MaxLen, Length(LValue.Value));
        end;
        LStats.AddOrSetValue(LName, LStat);
      end;

    for LName in LOrder do
    begin
      LStat := LStats[LName];
      if LStat.HasNested then
        AddGraphQLField(LName, 'JSON', ftWideMemo)
      else if LStat.HasString or (LStat.HasBool and (LStat.HasInt or LStat.HasFloat)) then
      begin
        if LStat.MaxLen * 2 > MAX_STRING_FIELD then
          AddGraphQLField(LName, 'String', ftWideMemo)
        else
          AddGraphQLField(LName, 'String', ftWideString, MAX_STRING_FIELD);
      end
      else if LStat.HasBool then
        AddGraphQLField(LName, 'Boolean', ftBoolean)
      else if LStat.HasFloat then
        AddGraphQLField(LName, 'Float', ftFloat)
      else if LStat.HasInt then
      begin
        if not LStat.Fits32 then
          AddGraphQLField(LName, 'BigInt', ftLargeint)
        // (a persistent integer field keeps its type: FireDAC refuses to open with another)
        else if AHasMorePages and not SameText(LName, 'id') and not
                ((FindField(LName) <> nil) and (FindField(LName).DataType in
                  [ftSmallint, ftInteger, ftWord, ftShortint, ftByte, ftLargeint])) then
          AddGraphQLField(LName, 'Float', ftFloat)
        else
          AddGraphQLField(LName, 'Int', ftInteger);
      end
      else
        AddGraphQLField(LName, 'String', ftWideString, MAX_STRING_FIELD);   // only nulls seen
    end;
  finally
    LStats.Free;
    LOrder.Free;
  end;
end;

// Fallback when the first page has no rows: build the definitions from persistent fields.
procedure TGraphQLQuery.FieldDefsFromPersistentFields;
var
  LField: TField;
  LType:  string;
begin
  for LField in Fields do
  begin
    if LField.FieldKind <> fkData then Continue;
    case LField.DataType of
      ftSmallint, ftInteger, ftWord, ftShortint, ftByte: LType := 'Int';
      ftLargeint:                                        LType := 'BigInt';
      ftFloat, ftCurrency, ftSingle, ftExtended, ftBCD, ftFMTBcd: LType := 'Float';
      ftBoolean:                                         LType := 'Boolean';
      ftDate, ftTime, ftDateTime, ftTimeStamp:           LType := 'DateTime';
    else
      LType := 'String';
    end;
    AddGraphQLField(LField.FieldName, LType, LField.DataType, LField.Size);
  end;
end;

end.
