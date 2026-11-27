{*
 * GraphQL.Core.Introspection
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * TGraphQLIntrospection - reads a GraphQL API's schema through the standard introspection
 * query and exposes it as plain records and classes: the types, their fields and arguments,
 * and the root query and mutation fields. No UI types, so it is testable with a mock
 * transport and usable from the IDE, a grid example or code alike. It is the data side of a
 * schema-aware query helper (see GraphQL.Core.QueryGenerator).
 *
 * Needs an API that allows introspection (most do; some production servers switch it off).
 *}

unit GraphQL.Core.Introspection;

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.Generics.Collections,
  GraphQL.Core.Connection;

type
  // The kind of a *named* type. Lists and non-null wrappers are described by TGraphQLTypeRef.
  TGraphQLTypeKind = (tkScalar, tkObject, tkInterface, tkUnion, tkEnum, tkInputObject);

  // A reference to a type as used by a field or argument, e.g. "[Country!]!".
  TGraphQLTypeRef = record
    Name:    string;            // the named type inside the wrappers, e.g. "Country"
    Kind:    TGraphQLTypeKind;  // the kind of that named type
    IsList:  Boolean;           // a list somewhere in the wrapping
    Display: string;            // the GraphQL spelling, e.g. "[Country!]!"
    // Object, interface or union: something you select sub-fields of
    function IsComposite: Boolean;
  end;

  TGraphQLInputValue = record
    Name:         string;
    Description:  string;
    TypeRef:      TGraphQLTypeRef;
    DefaultValue: string;       // GraphQL literal as sent by the server, '' when none
    // A non-null argument without a default has to be supplied
    function IsRequired: Boolean;
  end;

  TGraphQLFieldInfo = record
    Name:        string;
    Description: string;
    TypeRef:     TGraphQLTypeRef;
    Args:        TArray<TGraphQLInputValue>;
    IsDeprecated: Boolean;
  end;

  TGraphQLTypeInfo = class
  public
    Name:          string;
    Kind:          TGraphQLTypeKind;
    Description:   string;
    Fields:        TArray<TGraphQLFieldInfo>;   // object and interface types
    InputFields:   TArray<TGraphQLInputValue>;  // input object types
    EnumValues:    TArray<string>;
    PossibleTypes: TArray<string>;              // for interfaces and unions
    function FindField(const AName: string; out AField: TGraphQLFieldInfo): Boolean;
  end;

  TGraphQLIntrospection = class
  private
    FTypes:        TObjectDictionary<string, TGraphQLTypeInfo>;
    FQueryType:    string;
    FMutationType: string;
    class function  ParseKind(const AKind: string): TGraphQLTypeKind; static;
    class function  ParseTypeRef(AValue: TJSONValue): TGraphQLTypeRef; static;
    class function  RefDisplay(AValue: TJSONValue): string; static;
    class function  ParseInputValue(AObj: TJSONObject): TGraphQLInputValue; static;
    class function  ParseField(AObj: TJSONObject): TGraphQLFieldInfo; static;
    procedure ParseType(AObj: TJSONObject);
  public
    constructor Create;
    destructor  Destroy; override;
    // Sends the introspection query through AConnection and parses the answer. Raises
    // EGraphQLError when the request fails or the server has introspection disabled.
    procedure Load(AConnection: TGraphQLConnection);
    // Parses the "data" object of an introspection response (for tests or a cached copy)
    procedure LoadFromData(AData: TJSONObject);
    procedure Clear;
    function  Loaded: Boolean;
    function  FindType(const AName: string; out AType: TGraphQLTypeInfo): Boolean;
    // Object, interface, input and enum types the schema defines, without the built-in
    // "__" types and the scalars, sorted by name
    function  TypeNames: TArray<string>;
    // The fields of the Query (or Mutation) root type; empty when there are none
    function  RootFields(AMutation: Boolean): TArray<TGraphQLFieldInfo>;
    property  QueryTypeName:    string read FQueryType;
    property  MutationTypeName: string read FMutationType;   // '' when the API has no mutations
  end;

const
  // The standard introspection query. The type reference fragment is unrolled to the depth
  // GraphQL clients conventionally use (a list of non-null lists of ... needs at most 7).
  INTROSPECTION_QUERY =
    'query IntrospectionQuery{__schema{queryType{name}mutationType{name}' +
    'types{...FullType}}}' +
    'fragment FullType on __Type{kind name description ' +
    'fields(includeDeprecated:true){name description args{...InputValue} type{...TypeRef} ' +
    'isDeprecated} ' +
    'inputFields{...InputValue} enumValues(includeDeprecated:true){name} ' +
    'possibleTypes{name}}' +
    'fragment InputValue on __InputValue{name description type{...TypeRef} defaultValue}' +
    'fragment TypeRef on __Type{kind name ofType{kind name ofType{kind name ofType{kind name ' +
    'ofType{kind name ofType{kind name ofType{kind name ofType{kind name}}}}}}}}';

implementation

uses
  System.Generics.Defaults,
  GraphQL.Core.Errors,
  GraphQL.Core.Response;

// An absent or null JSON value (introspection sends null for e.g. the fields of a scalar)
// is neither an array nor an object, so a plain "as" cast would raise.
function JsonArray(AValue: TJSONValue): TJSONArray;
begin
  if AValue is TJSONArray then Result := TJSONArray(AValue) else Result := nil;
end;

function JsonObject(AValue: TJSONValue): TJSONObject;
begin
  if AValue is TJSONObject then Result := TJSONObject(AValue) else Result := nil;
end;

{ TGraphQLTypeRef }

function TGraphQLTypeRef.IsComposite: Boolean;
begin
  Result := Kind in [tkObject, tkInterface, tkUnion];
end;

{ TGraphQLInputValue }

function TGraphQLInputValue.IsRequired: Boolean;
begin
  Result := TypeRef.Display.EndsWith('!') and (DefaultValue = '');
end;

{ TGraphQLTypeInfo }

function TGraphQLTypeInfo.FindField(const AName: string; out AField: TGraphQLFieldInfo): Boolean;
var
  LField: TGraphQLFieldInfo;
begin
  for LField in Fields do
    if LField.Name = AName then
    begin
      AField := LField;
      Exit(True);
    end;
  Result := False;
end;

{ TGraphQLIntrospection }

constructor TGraphQLIntrospection.Create;
begin
  inherited;
  FTypes := TObjectDictionary<string, TGraphQLTypeInfo>.Create([doOwnsValues]);
end;

destructor TGraphQLIntrospection.Destroy;
begin
  FTypes.Free;
  inherited;
end;

procedure TGraphQLIntrospection.Clear;
begin
  FTypes.Clear;
  FQueryType    := '';
  FMutationType := '';
end;

function TGraphQLIntrospection.Loaded: Boolean;
begin
  Result := FTypes.Count > 0;
end;

class function TGraphQLIntrospection.ParseKind(const AKind: string): TGraphQLTypeKind;
begin
  if      AKind = 'OBJECT'       then Result := tkObject
  else if AKind = 'INTERFACE'    then Result := tkInterface
  else if AKind = 'UNION'        then Result := tkUnion
  else if AKind = 'ENUM'         then Result := tkEnum
  else if AKind = 'INPUT_OBJECT' then Result := tkInputObject
  else                                Result := tkScalar;
end;

// "[Country!]!" from the nested { kind, name, ofType } chain
class function TGraphQLIntrospection.RefDisplay(AValue: TJSONValue): string;
var
  LObj:  TJSONObject;
  LKind: string;
begin
  Result := '';
  if not (AValue is TJSONObject) then Exit;
  LObj  := TJSONObject(AValue);
  LKind := LObj.GetValue<string>('kind', '');
  if LKind = 'NON_NULL' then
    Result := RefDisplay(LObj.GetValue('ofType')) + '!'
  else if LKind = 'LIST' then
    Result := '[' + RefDisplay(LObj.GetValue('ofType')) + ']'
  else
    Result := LObj.GetValue<string>('name', '');
end;

class function TGraphQLIntrospection.ParseTypeRef(AValue: TJSONValue): TGraphQLTypeRef;
var
  LObj:  TJSONObject;
  LKind: string;
begin
  Result.Name    := '';
  Result.Kind    := tkScalar;
  Result.IsList  := False;
  Result.Display := RefDisplay(AValue);
  LObj := JsonObject(AValue);
  // Walk down to the named type, noting whether a list was passed on the way
  while LObj <> nil do
  begin
    LKind := LObj.GetValue<string>('kind', '');
    if LKind = 'LIST' then
      Result.IsList := True;
    if (LKind <> 'LIST') and (LKind <> 'NON_NULL') then
    begin
      Result.Name := LObj.GetValue<string>('name', '');
      Result.Kind := ParseKind(LKind);
      Break;
    end;
    LObj := JsonObject(LObj.GetValue('ofType'));
  end;
end;

class function TGraphQLIntrospection.ParseInputValue(AObj: TJSONObject): TGraphQLInputValue;
begin
  Result.Name         := AObj.GetValue<string>('name', '');
  Result.Description  := AObj.GetValue<string>('description', '');
  Result.TypeRef      := ParseTypeRef(AObj.GetValue('type'));
  Result.DefaultValue := AObj.GetValue<string>('defaultValue', '');
end;

class function TGraphQLIntrospection.ParseField(AObj: TJSONObject): TGraphQLFieldInfo;
var
  LArgs: TJSONArray;
  I:     Integer;
begin
  Result.Name         := AObj.GetValue<string>('name', '');
  Result.Description  := AObj.GetValue<string>('description', '');
  Result.TypeRef      := ParseTypeRef(AObj.GetValue('type'));
  Result.IsDeprecated := AObj.GetValue<Boolean>('isDeprecated', False);
  LArgs := JsonArray(AObj.GetValue('args'));
  if LArgs = nil then
    SetLength(Result.Args, 0)
  else
  begin
    SetLength(Result.Args, LArgs.Count);
    for I := 0 to LArgs.Count - 1 do
      Result.Args[I] := ParseInputValue(LArgs.Items[I] as TJSONObject);
  end;
end;

procedure TGraphQLIntrospection.ParseType(AObj: TJSONObject);
var
  LType:  TGraphQLTypeInfo;
  LItems: TJSONArray;
  I:      Integer;
begin
  LType := TGraphQLTypeInfo.Create;
  LType.Name        := AObj.GetValue<string>('name', '');
  LType.Kind        := ParseKind(AObj.GetValue<string>('kind', ''));
  LType.Description := AObj.GetValue<string>('description', '');

  LItems := JsonArray(AObj.GetValue('fields'));
  if LItems <> nil then
  begin
    SetLength(LType.Fields, LItems.Count);
    for I := 0 to LItems.Count - 1 do
      LType.Fields[I] := ParseField(LItems.Items[I] as TJSONObject);
  end;

  LItems := JsonArray(AObj.GetValue('inputFields'));
  if LItems <> nil then
  begin
    SetLength(LType.InputFields, LItems.Count);
    for I := 0 to LItems.Count - 1 do
      LType.InputFields[I] := ParseInputValue(LItems.Items[I] as TJSONObject);
  end;

  LItems := JsonArray(AObj.GetValue('enumValues'));
  if LItems <> nil then
  begin
    SetLength(LType.EnumValues, LItems.Count);
    for I := 0 to LItems.Count - 1 do
      LType.EnumValues[I] := (LItems.Items[I] as TJSONObject).GetValue<string>('name', '');
  end;

  LItems := JsonArray(AObj.GetValue('possibleTypes'));
  if LItems <> nil then
  begin
    SetLength(LType.PossibleTypes, LItems.Count);
    for I := 0 to LItems.Count - 1 do
      LType.PossibleTypes[I] := (LItems.Items[I] as TJSONObject).GetValue<string>('name', '');
  end;

  if LType.Name = '' then
    LType.Free
  else
    FTypes.AddOrSetValue(LType.Name, LType);
end;

procedure TGraphQLIntrospection.LoadFromData(AData: TJSONObject);
var
  LSchema: TJSONObject;
  LTypes:  TJSONArray;
  LRoot:   TJSONValue;
  I:       Integer;
begin
  Clear;
  if AData = nil then
    raise EGraphQLError.Create('Introspection: the response has no data');
  LSchema := JsonObject(AData.GetValue('__schema'));
  if LSchema = nil then
    raise EGraphQLError.Create('Introspection: the response has no __schema ' +
      '(the server may have introspection disabled)');

  LRoot := LSchema.GetValue('queryType');
  if LRoot is TJSONObject then
    FQueryType := TJSONObject(LRoot).GetValue<string>('name', '');
  LRoot := LSchema.GetValue('mutationType');
  if LRoot is TJSONObject then
    FMutationType := TJSONObject(LRoot).GetValue<string>('name', '');

  LTypes := JsonArray(LSchema.GetValue('types'));
  if LTypes <> nil then
    for I := 0 to LTypes.Count - 1 do
      ParseType(LTypes.Items[I] as TJSONObject);
end;

procedure TGraphQLIntrospection.Load(AConnection: TGraphQLConnection);
var
  LResponse: IGraphQLResponse;
begin
  if AConnection = nil then
    raise EGraphQLError.Create('TGraphQLIntrospection.Load: no connection');
  LResponse := AConnection.Execute(INTROSPECTION_QUERY);
  if LResponse.HasErrors then
    raise EGraphQLResponseError.Create('Introspection failed: ' + LResponse.ErrorMessage);
  LoadFromData(LResponse.Data);
end;

function TGraphQLIntrospection.FindType(const AName: string; out AType: TGraphQLTypeInfo): Boolean;
begin
  Result := FTypes.TryGetValue(AName, AType);
end;

function TGraphQLIntrospection.TypeNames: TArray<string>;
var
  LType: TGraphQLTypeInfo;
  LList: TList<string>;
begin
  LList := TList<string>.Create;
  try
    for LType in FTypes.Values do
      if (LType.Kind <> tkScalar) and not LType.Name.StartsWith('__') then
        LList.Add(LType.Name);
    LList.Sort;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function TGraphQLIntrospection.RootFields(AMutation: Boolean): TArray<TGraphQLFieldInfo>;
var
  LName: string;
  LType: TGraphQLTypeInfo;
begin
  SetLength(Result, 0);
  if AMutation then LName := FMutationType else LName := FQueryType;
  if (LName <> '') and FTypes.TryGetValue(LName, LType) then
    Result := LType.Fields;
end;

end.
