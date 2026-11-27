{*
 * GraphQL.Core.TypeMapper
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * IGraphQLTypeMapper global registry mapping GraphQL scalar names to TFieldType values.
 *}

unit GraphQL.Core.TypeMapper;

interface

uses
  System.JSON, System.SysUtils, System.Variants,
  System.Generics.Collections, System.SyncObjs,
  System.DateUtils,
  Data.DB;

type
  IGraphQLTypeMapper = interface
    ['{720E5C72-7DDE-4923-BF0C-C542C0ABFFAA}']
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

procedure RegisterTypeMapper(const AGraphQLType: string;
                              AMapper: IGraphQLTypeMapper);
function FindTypeMapper(const AGraphQLType: string): IGraphQLTypeMapper;

implementation

var
  GRegistry: TDictionary<string, IGraphQLTypeMapper>;
  GLock:     TCriticalSection;

procedure RegisterTypeMapper(const AGraphQLType: string;
                              AMapper: IGraphQLTypeMapper);
begin
  GLock.Enter;
  try
    GRegistry.AddOrSetValue(AGraphQLType, AMapper);
  finally
    GLock.Leave;
  end;
end;

function FindTypeMapper(const AGraphQLType: string): IGraphQLTypeMapper;
begin
  GLock.Enter;
  try
    if not GRegistry.TryGetValue(AGraphQLType, Result) then
      Result := nil;
  finally
    GLock.Leave;
  end;
end;

{ Built-in scalar mappers }

type
  TStringMapper = class(TInterfacedObject, IGraphQLTypeMapper)
  public
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

  TIntMapper = class(TInterfacedObject, IGraphQLTypeMapper)
  public
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

  TFloatMapper = class(TInterfacedObject, IGraphQLTypeMapper)
  public
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

  TBoolMapper = class(TInterfacedObject, IGraphQLTypeMapper)
  public
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

  TDateTimeMapper = class(TInterfacedObject, IGraphQLTypeMapper)
  public
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

{ TStringMapper }

function TStringMapper.FieldType: TFieldType;
begin
  Result := ftWideString;
end;

function TStringMapper.JSONToVariant(const AValue: TJSONValue): Variant;
begin
  if (AValue = nil) or (AValue is TJSONNull) then Result := Null
  else Result := AValue.Value;
end;

function TStringMapper.VariantToJSON(const AValue: Variant): TJSONValue;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then Result := TJSONNull.Create
  else Result := TJSONString.Create(VarToStr(AValue));
end;

{ TIntMapper }

function TIntMapper.FieldType: TFieldType;
begin
  Result := ftInteger;
end;

function TIntMapper.JSONToVariant(const AValue: TJSONValue): Variant;
begin
  if (AValue = nil) or (AValue is TJSONNull) then Result := Null
  else Result := (AValue as TJSONNumber).AsInt;
end;

function TIntMapper.VariantToJSON(const AValue: Variant): TJSONValue;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then Result := TJSONNull.Create
  else Result := TJSONNumber.Create(Integer(AValue));
end;

{ TFloatMapper }

function TFloatMapper.FieldType: TFieldType;
begin
  Result := ftFloat;
end;

function TFloatMapper.JSONToVariant(const AValue: TJSONValue): Variant;
begin
  if (AValue = nil) or (AValue is TJSONNull) then Result := Null
  else Result := (AValue as TJSONNumber).AsDouble;
end;

function TFloatMapper.VariantToJSON(const AValue: Variant): TJSONValue;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then Result := TJSONNull.Create
  else Result := TJSONNumber.Create(Double(AValue));
end;

{ TBoolMapper }

function TBoolMapper.FieldType: TFieldType;
begin
  Result := ftBoolean;
end;

function TBoolMapper.JSONToVariant(const AValue: TJSONValue): Variant;
begin
  if (AValue = nil) or (AValue is TJSONNull) then Result := Null
  else Result := (AValue as TJSONBool).AsBoolean;
end;

function TBoolMapper.VariantToJSON(const AValue: Variant): TJSONValue;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then Result := TJSONNull.Create
  else Result := TJSONBool.Create(Boolean(AValue));
end;

{ TDateTimeMapper — ISO-8601 string <-> TDateTime }

function TDateTimeMapper.FieldType: TFieldType;
begin
  Result := ftDateTime;
end;

function TDateTimeMapper.JSONToVariant(const AValue: TJSONValue): Variant;
begin
  if (AValue = nil) or (AValue is TJSONNull) then Result := Null
  else Result := ISO8601ToDate(AValue.Value, True);
end;

function TDateTimeMapper.VariantToJSON(const AValue: Variant): TJSONValue;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then Result := TJSONNull.Create
  else Result := TJSONString.Create(DateToISO8601(TDateTime(AValue), True));
end;

initialization
  GRegistry := TDictionary<string, IGraphQLTypeMapper>.Create;
  GLock      := TCriticalSection.Create;
  RegisterTypeMapper('String',   TStringMapper.Create);
  RegisterTypeMapper('ID',       TStringMapper.Create);
  RegisterTypeMapper('Int',      TIntMapper.Create);
  RegisterTypeMapper('Float',    TFloatMapper.Create);
  RegisterTypeMapper('Boolean',  TBoolMapper.Create);
  RegisterTypeMapper('DateTime', TDateTimeMapper.Create);

finalization
  FreeAndNil(GRegistry);
  FreeAndNil(GLock);

end.
