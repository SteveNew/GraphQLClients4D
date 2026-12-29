{*
 * GraphQL.Monday.TypeMapper
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * Monday column type mappers: registers date, numbers, checkbox, and status with the Core registry.
 *}

unit GraphQL.Monday.TypeMapper;

interface

implementation

uses
  System.SysUtils, System.JSON, System.Variants,
  System.DateUtils,
  Data.DB,
  GraphQL.Core.TypeMapper;

type
  TMondayDateMapper = class(TInterfacedObject, IGraphQLTypeMapper)
  public
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

  TMondayNumbersMapper = class(TInterfacedObject, IGraphQLTypeMapper)
  public
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

  TMondayCheckboxMapper = class(TInterfacedObject, IGraphQLTypeMapper)
  public
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

{ TMondayDateMapper — monday 'date' column: ISO date 'YYYY-MM-DD' <-> TDate }

function TMondayDateMapper.FieldType: TFieldType;
begin
  Result := ftDate;
end;

function TMondayDateMapper.JSONToVariant(const AValue: TJSONValue): Variant;
var
  LParts:        TArray<string>;
  LYear, LMonth, LDay: Integer;
begin
  if (AValue = nil) or (AValue is TJSONNull) or (AValue.Value = '') then
  begin
    Result := Null;
    Exit;
  end;
  // A date column with a time reads "2026-12-29 14:00"; the field holds the date
  LParts := AValue.Value.Split([' '])[0].Split(['-']);
  if (Length(LParts) = 3)
    and TryStrToInt(LParts[0], LYear)
    and TryStrToInt(LParts[1], LMonth)
    and TryStrToInt(LParts[2], LDay) then
    Result := EncodeDate(LYear, LMonth, LDay)
  else
    Result := Null;
end;

function TMondayDateMapper.VariantToJSON(const AValue: Variant): TJSONValue;
var
  LYear, LMonth, LDay: Word;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then
    Result := TJSONNull.Create
  else
  begin
    DecodeDate(TDateTime(AValue), LYear, LMonth, LDay);
    Result := TJSONString.Create(Format('%.4d-%.2d-%.2d', [LYear, LMonth, LDay]));
  end;
end;

{ TMondayNumbersMapper — monday 'numbers' column: invariant float string <-> Double }

function TMondayNumbersMapper.FieldType: TFieldType;
begin
  Result := ftFloat;
end;

function TMondayNumbersMapper.JSONToVariant(const AValue: TJSONValue): Variant;
begin
  if (AValue = nil) or (AValue is TJSONNull) or (AValue.Value = '') then
    Result := Null
  else
    Result := StrToFloatDef(AValue.Value, 0, TFormatSettings.Invariant);
end;

function TMondayNumbersMapper.VariantToJSON(const AValue: Variant): TJSONValue;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then
    Result := TJSONNull.Create
  else
    Result := TJSONNumber.Create(Double(AValue));
end;

{ TMondayCheckboxMapper — monday 'checkbox' column: 'v' = true, '' = false }

function TMondayCheckboxMapper.FieldType: TFieldType;
begin
  Result := ftBoolean;
end;

function TMondayCheckboxMapper.JSONToVariant(const AValue: TJSONValue): Variant;
begin
  if (AValue = nil) or (AValue is TJSONNull) then
    Result := False
  else
    Result := (AValue.Value = 'v') or SameText(AValue.Value, 'true');
end;

function TMondayCheckboxMapper.VariantToJSON(const AValue: Variant): TJSONValue;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then
    Result := TJSONString.Create('')
  else if Boolean(AValue) then
    Result := TJSONString.Create('v')
  else
    Result := TJSONString.Create('');
end;

initialization
  RegisterTypeMapper('date',     TMondayDateMapper.Create);
  RegisterTypeMapper('numbers',  TMondayNumbersMapper.Create);
  RegisterTypeMapper('checkbox', TMondayCheckboxMapper.Create);

end.
