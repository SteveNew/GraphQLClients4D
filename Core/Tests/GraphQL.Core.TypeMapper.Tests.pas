{*
 * GraphQL.Core.TypeMapper.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * DUnitX tests for the IGraphQLTypeMapper registry and scalar mappings.
 *}

unit GraphQL.Core.TypeMapper.Tests;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTypeMapperRegistryTests = class
  public
    [Test]
    procedure FindMapper_BuiltInString_ReturnsFtString;
    [Test]
    procedure FindMapper_BuiltInID_ReturnsFtString;
    [Test]
    procedure FindMapper_BuiltInInt_ReturnsFtInteger;
    [Test]
    procedure FindMapper_BuiltInFloat_ReturnsFtFloat;
    [Test]
    procedure FindMapper_BuiltInBoolean_ReturnsFtBoolean;
    [Test]
    procedure FindMapper_BuiltInDateTime_ReturnsFtDateTime;
    [Test]
    procedure FindMapper_UnknownType_ReturnsNil;
    [Test]
    procedure Register_CustomType_CanBeFound;
    [Test]
    procedure JSONToVariant_StringValue_ReturnsString;
    [Test]
    procedure JSONToVariant_IntValue_ReturnsInteger;
    [Test]
    procedure JSONToVariant_BoolTrue_ReturnsTrue;
    [Test]
    procedure JSONToVariant_NullValue_ReturnsNull;
    [Test]
    procedure VariantToJSON_StringValue_ReturnsJSONString;
    [Test]
    procedure VariantToJSON_NullVariant_ReturnsJSONNull;
  end;

implementation

uses
  System.JSON, System.Variants, Data.DB,
  GraphQL.Core.TypeMapper;

type
  TTestCustomMapper = class(TInterfacedObject, IGraphQLTypeMapper)
  public
    function FieldType: TFieldType;
    function JSONToVariant(const AValue: TJSONValue): Variant;
    function VariantToJSON(const AValue: Variant): TJSONValue;
  end;

function TTestCustomMapper.FieldType: TFieldType; begin Result := ftString; end;
function TTestCustomMapper.JSONToVariant(const AValue: TJSONValue): Variant; begin Result := AValue.Value; end;
function TTestCustomMapper.VariantToJSON(const AValue: Variant): TJSONValue; begin Result := TJSONString.Create(VarToStr(AValue)); end;

{ TTypeMapperRegistryTests }

procedure TTypeMapperRegistryTests.FindMapper_BuiltInString_ReturnsFtString;
begin
  Assert.AreEqual(Ord(ftWideString), Ord(FindTypeMapper('String').FieldType));
end;

procedure TTypeMapperRegistryTests.FindMapper_BuiltInID_ReturnsFtString;
begin
  Assert.AreEqual(Ord(ftWideString), Ord(FindTypeMapper('ID').FieldType));
end;

procedure TTypeMapperRegistryTests.FindMapper_BuiltInInt_ReturnsFtInteger;
begin
  Assert.AreEqual(Ord(ftInteger), Ord(FindTypeMapper('Int').FieldType));
end;

procedure TTypeMapperRegistryTests.FindMapper_BuiltInFloat_ReturnsFtFloat;
begin
  Assert.AreEqual(Ord(ftFloat), Ord(FindTypeMapper('Float').FieldType));
end;

procedure TTypeMapperRegistryTests.FindMapper_BuiltInBoolean_ReturnsFtBoolean;
begin
  Assert.AreEqual(Ord(ftBoolean), Ord(FindTypeMapper('Boolean').FieldType));
end;

procedure TTypeMapperRegistryTests.FindMapper_BuiltInDateTime_ReturnsFtDateTime;
begin
  Assert.AreEqual(Ord(ftDateTime), Ord(FindTypeMapper('DateTime').FieldType));
end;

procedure TTypeMapperRegistryTests.FindMapper_UnknownType_ReturnsNil;
begin
  Assert.IsNull(FindTypeMapper('NonExistentType'));
end;

procedure TTypeMapperRegistryTests.Register_CustomType_CanBeFound;
begin
  Assert.IsNotNull(FindTypeMapper('TestCustomType'));
end;

procedure TTypeMapperRegistryTests.JSONToVariant_StringValue_ReturnsString;
var
  LJSON: TJSONString;
begin
  LJSON := TJSONString.Create('hello');
  try
    Assert.AreEqual('hello', string(FindTypeMapper('String').JSONToVariant(LJSON)));
  finally
    LJSON.Free;
  end;
end;

procedure TTypeMapperRegistryTests.JSONToVariant_IntValue_ReturnsInteger;
var
  LJSON: TJSONNumber;
begin
  LJSON := TJSONNumber.Create(42);
  try
    Assert.AreEqual(42, Integer(FindTypeMapper('Int').JSONToVariant(LJSON)));
  finally
    LJSON.Free;
  end;
end;

procedure TTypeMapperRegistryTests.JSONToVariant_BoolTrue_ReturnsTrue;
var
  LJSON: TJSONBool;
begin
  LJSON := TJSONBool.Create(True);
  try
    Assert.IsTrue(Boolean(FindTypeMapper('Boolean').JSONToVariant(LJSON)));
  finally
    LJSON.Free;
  end;
end;

procedure TTypeMapperRegistryTests.JSONToVariant_NullValue_ReturnsNull;
var
  LJSON: TJSONNull;
begin
  LJSON := TJSONNull.Create;
  try
    Assert.IsTrue(VarIsNull(FindTypeMapper('String').JSONToVariant(LJSON)));
  finally
    LJSON.Free;
  end;
end;

procedure TTypeMapperRegistryTests.VariantToJSON_StringValue_ReturnsJSONString;
var
  LResult: TJSONValue;
begin
  LResult := FindTypeMapper('String').VariantToJSON('world');
  try
    Assert.IsTrue(LResult is TJSONString);
    Assert.AreEqual('world', LResult.Value);
  finally
    LResult.Free;
  end;
end;

procedure TTypeMapperRegistryTests.VariantToJSON_NullVariant_ReturnsJSONNull;
var
  LResult: TJSONValue;
begin
  LResult := FindTypeMapper('String').VariantToJSON(Null);
  try
    Assert.IsTrue(LResult is TJSONNull);
  finally
    LResult.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTypeMapperRegistryTests);
  RegisterTypeMapper('TestCustomType', TTestCustomMapper.Create);

end.
