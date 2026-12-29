{*
 * GraphQL.Core.Introspection.Tests
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * DUnitX tests for TGraphQLIntrospection and TGraphQLQueryGenerator.
 *}

unit GraphQL.Core.Introspection.Tests;

interface

uses
  System.SysUtils, System.JSON,
  DUnitX.TestFramework,
  GraphQL.Core.Connection,
  GraphQL.Core.Introspection,
  GraphQL.Core.QueryGenerator,
  GraphQL.Core.SelectionTree,
  GraphQL.Core.Mocks;

type
  [TestFixture]
  TIntrospectionTests = class
  private
    FData:   TJSONObject;
    FSchema: TGraphQLIntrospection;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure LoadFromData_ParsesRootTypesAndTypes;
    [Test]
    procedure TypeRef_ListOfNonNull_DisplayAndFlags;
    [Test]
    procedure Argument_NonNullWithoutDefault_IsRequired;
    [Test]
    procedure TypeNames_ExcludeScalarsAndBuiltIns_Sorted;
    [Test]
    procedure EnumValues_AndInputFields_AreParsed;
    [Test]
    procedure RootFields_QueryAndMutation;
    [Test]
    procedure NoMutationType_RootFieldsAreEmpty;
    [Test]
    procedure Load_SendsIntrospectionQueryThroughTheConnection;
    [Test]
    procedure Load_ErrorsInResponse_Raises;
    [Test]
    procedure LoadFromData_WithoutSchema_RaisesAClearError;
  end;

  [TestFixture]
  TQueryGeneratorTests = class
  private
    FData:   TJSONObject;
    FSchema: TGraphQLIntrospection;
    FRoot:   TGraphQLSelectionNode;
    FResult: TGraphQLGeneratedQuery;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure NestedSelectionWithVariable_DeclaresItAndFindsTheRows;
    [Test]
    procedure CompositeWithoutChildren_GetsTheScalarFields;
    [Test]
    procedure AutoSelect_SkipsCompositesDeprecatedAndArgumentFields;
    [Test]
    procedure PagedList_SuggestsCursorAndTotalPaths;
    [Test]
    procedure LimitAndCursorVariables_AreNotInTheVariableSkeleton;
    [Test]
    procedure DeepestListOnTheFirstPath_IsTheRows;
    [Test]
    procedure Mutation_UsesTheMutationRootAndNoRows;
    [Test]
    procedure SameVariableTwice_IsDeclaredOnce;
    [Test]
    procedure UnknownField_Raises;
    [Test]
    procedure UnknownArgument_Raises;
    [Test]
    procedure MissingRequiredArgument_Raises;
    [Test]
    procedure ScalarWithSubFields_Raises;
    [Test]
    procedure CompositeWithoutChildren_AndNoAutoSelect_Raises;
    [Test]
    procedure Apply_FillsTheQueryComponent;
  end;

  [TestFixture]
  TSelectionTreeTests = class
  private
    FData:   TJSONObject;
    FSchema: TGraphQLIntrospection;
    FTree:   TGraphQLSelectionTree;
    function Root(const AName: string; AMutation: Boolean = False): TGraphQLTreeNode;
    function Kid(AParent: TGraphQLTreeNode; const AName: string): TGraphQLTreeNode;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Roots_AreQueryAndMutationWithTheirRootFields;
    [Test]
    procedure Expand_LoadsSubFieldsOnce;
    [Test]
    procedure Expand_ScalarAndKindNodes_AddNothing;
    [Test]
    procedure Caption_ShowsTickAndType;
    [Test]
    procedure Toggle_FillsRequiredArgumentsAsVariables_OnlyWhenEmpty;
    [Test]
    procedure Toggle_OffersIdsAndPagingVariables;
    [Test]
    procedure ArgumentsHint_MarksRequiredArguments;
    [Test]
    procedure BuildSelection_TickedDescendants_IncludeTheirAncestors;
    [Test]
    procedure BuildSelection_Mutation_ReportsTheKind;
    [Test]
    procedure BuildSelection_NothingTicked_ReturnsNil;
    [Test]
    procedure BuildSelection_FocusDecidesWhichTopLevelFieldWins;
    [Test]
    procedure BuildSelection_FeedsTheGenerator;
  end;

implementation

uses
  GraphQL.Core.Query,
  GraphQL.Core.Errors;

// ---- a small schema, built from helpers so the JSON stays readable --------------------------

function Named(const AKind, AName: string): string;
begin
  Result := '{"kind":"' + AKind + '","name":"' + AName + '","ofType":null}';
end;

function Wrap(const AKind, AInner: string): string;
begin
  Result := '{"kind":"' + AKind + '","name":null,"ofType":' + AInner + '}';
end;

function NonNull(const AInner: string): string;
begin
  Result := Wrap('NON_NULL', AInner);
end;

function ListOf(const AInner: string): string;
begin
  Result := Wrap('LIST', AInner);
end;

function Scalar(const AName: string): string;
begin
  Result := Named('SCALAR', AName);
end;

function Obj(const AName: string): string;
begin
  Result := Named('OBJECT', AName);
end;

function Arg(const AName, AType: string; const ADefault: string = 'null'): string;
begin
  Result := '{"name":"' + AName + '","description":null,"type":' + AType + ',"defaultValue":' + ADefault + '}';
end;

function Fld(const AName, AType: string; const AArgs: string = '[]'; ADeprecated: Boolean = False): string;
begin
  Result := '{"name":"' + AName + '","description":null,"args":' + AArgs + ',"type":' + AType +
    ',"isDeprecated":' + LowerCase(BoolToStr(ADeprecated, True)) + '}';
end;

function TypeDef(const AKind, AName, AFields: string; const AInputFields: string = 'null';
  const AEnumValues: string = 'null'): string;
begin
  Result := '{"kind":"' + AKind + '","name":"' + AName + '","description":null,"fields":' + AFields +
    ',"inputFields":' + AInputFields + ',"enumValues":' + AEnumValues + ',"possibleTypes":null}';
end;

function SchemaJson(AWithMutation: Boolean): string;
var
  LTypes:    string;
  LMutation: string;
begin
  LTypes :=
    TypeDef('OBJECT', 'Query', '[' +
      Fld('continent', Obj('Continent'), '[' + Arg('code', NonNull(Scalar('ID'))) + ']') + ',' +
      Fld('countries', NonNull(ListOf(NonNull(Obj('Country'))))) + ',' +
      Fld('posts', Obj('PostsPage'), '[' + Arg('limit', Scalar('Int')) + ',' + Arg('cursor', Scalar('String')) + ']') + ',' +
      Fld('boards', ListOf(Obj('Board')), '[' + Arg('ids', ListOf(NonNull(Scalar('ID')))) + ',' + Arg('limit', Scalar('Int')) + ']') +
    ']') + ',' +
    TypeDef('OBJECT', 'Continent', '[' +
      Fld('code', NonNull(Scalar('ID'))) + ',' + Fld('name', NonNull(Scalar('String'))) + ',' +
      Fld('countries', NonNull(ListOf(NonNull(Obj('Country'))))) + ']') + ',' +
    TypeDef('OBJECT', 'Country', '[' +
      Fld('code', NonNull(Scalar('ID'))) + ',' + Fld('name', NonNull(Scalar('String'))) + ',' +
      Fld('capital', Scalar('String')) + ',' +
      Fld('population', Scalar('Int'), '[]', True) + ',' +                      // deprecated
      Fld('area', Scalar('Float'), '[' + Arg('unit', NonNull(Scalar('String'))) + ']') + ',' +  // needs an argument
      Fld('kind', Named('ENUM', 'CountryKind')) + ',' +
      Fld('languages', NonNull(ListOf(NonNull(Obj('Language'))))) + ']') + ',' +
    TypeDef('OBJECT', 'Language', '[' + Fld('code', NonNull(Scalar('ID'))) + ',' + Fld('name', Scalar('String')) + ']') + ',' +
    TypeDef('OBJECT', 'PostsPage', '[' +
      Fld('data', ListOf(Obj('Post'))) + ',' + Fld('meta', Obj('PageMeta')) + ',' + Fld('cursor', Scalar('String')) + ']') + ',' +
    TypeDef('OBJECT', 'PageMeta', '[' + Fld('totalCount', Scalar('Int')) + ']') + ',' +
    TypeDef('OBJECT', 'Post', '[' + Fld('id', Scalar('ID')) + ',' + Fld('title', Scalar('String')) + ',' + Fld('body', Scalar('String')) + ']') + ',' +
    TypeDef('OBJECT', 'Board', '[' + Fld('id', Scalar('ID')) + ',' +
      Fld('items_page', Obj('ItemsPage'), '[' + Arg('limit', Scalar('Int')) + ',' + Arg('cursor', Scalar('String')) + ']') + ']') + ',' +
    TypeDef('OBJECT', 'ItemsPage', '[' + Fld('cursor', Scalar('String')) + ',' + Fld('items', ListOf(Obj('Item'))) + ']') + ',' +
    TypeDef('OBJECT', 'Item', '[' + Fld('id', Scalar('ID')) + ',' + Fld('name', Scalar('String')) + ']') + ',' +
    TypeDef('ENUM', 'CountryKind', 'null', 'null', '[{"name":"SOVEREIGN"},{"name":"TERRITORY"}]') + ',' +
    TypeDef('INPUT_OBJECT', 'CreatePostInput', 'null',
      '[' + Arg('title', Scalar('String')) + ',' + Arg('body', Scalar('String')) + ']') + ',' +
    TypeDef('SCALAR', 'ID', 'null') + ',' + TypeDef('SCALAR', 'String', 'null') + ',' +
    TypeDef('SCALAR', 'Int', 'null') + ',' + TypeDef('SCALAR', 'Float', 'null') + ',' +
    TypeDef('OBJECT', '__Schema', '[' + Fld('types', ListOf(Obj('__Type'))) + ']');
  if AWithMutation then
    LTypes := LTypes + ',' +
      TypeDef('OBJECT', 'Mutation', '[' +
        Fld('createPost', Obj('Post'), '[' + Arg('input', NonNull(Named('INPUT_OBJECT', 'CreatePostInput'))) + ']') + ']');

  if AWithMutation then LMutation := '{"name":"Mutation"}' else LMutation := 'null';
  Result := '{"__schema":{"queryType":{"name":"Query"},"mutationType":' + LMutation +
    ',"types":[' + LTypes + ']}}';
end;

{ TIntrospectionTests }

procedure TIntrospectionTests.Setup;
begin
  FData   := TJSONObject.ParseJSONValue(SchemaJson(True)) as TJSONObject;
  FSchema := TGraphQLIntrospection.Create;
  FSchema.LoadFromData(FData);
end;

procedure TIntrospectionTests.TearDown;
begin
  FSchema.Free;
  FData.Free;
end;

procedure TIntrospectionTests.LoadFromData_ParsesRootTypesAndTypes;
var
  LType: TGraphQLTypeInfo;
begin
  Assert.IsTrue(FSchema.Loaded);
  Assert.AreEqual('Query', FSchema.QueryTypeName);
  Assert.AreEqual('Mutation', FSchema.MutationTypeName);
  Assert.IsTrue(FSchema.FindType('Country', LType));
  Assert.AreEqual(Ord(tkObject), Ord(LType.Kind));
  Assert.AreEqual(7, Integer(Length(LType.Fields)));
  Assert.IsFalse(FSchema.FindType('NoSuchType', LType));
end;

procedure TIntrospectionTests.TypeRef_ListOfNonNull_DisplayAndFlags;
var
  LQuery:  TGraphQLTypeInfo;
  LField:  TGraphQLFieldInfo;
begin
  FSchema.FindType('Query', LQuery);
  Assert.IsTrue(LQuery.FindField('countries', LField));
  Assert.AreEqual('[Country!]!', LField.TypeRef.Display);
  Assert.AreEqual('Country', LField.TypeRef.Name);
  Assert.IsTrue(LField.TypeRef.IsList);
  Assert.IsTrue(LField.TypeRef.IsComposite);
  Assert.AreEqual(Ord(tkObject), Ord(LField.TypeRef.Kind));
  Assert.IsTrue(LQuery.FindField('continent', LField));
  Assert.IsFalse(LField.TypeRef.IsList);
end;

procedure TIntrospectionTests.Argument_NonNullWithoutDefault_IsRequired;
var
  LQuery: TGraphQLTypeInfo;
  LField: TGraphQLFieldInfo;
begin
  FSchema.FindType('Query', LQuery);
  LQuery.FindField('continent', LField);
  Assert.AreEqual(1, Integer(Length(LField.Args)));
  Assert.AreEqual('code', LField.Args[0].Name);
  Assert.AreEqual('ID!', LField.Args[0].TypeRef.Display);
  Assert.IsTrue(LField.Args[0].IsRequired);
  LQuery.FindField('posts', LField);
  Assert.IsFalse(LField.Args[0].IsRequired, 'an optional argument');
  LQuery.FindField('boards', LField);
  Assert.AreEqual('[ID!]', LField.Args[0].TypeRef.Display);
end;

procedure TIntrospectionTests.TypeNames_ExcludeScalarsAndBuiltIns_Sorted;
var
  LNames: TArray<string>;
  LName:  string;
begin
  LNames := FSchema.TypeNames;
  for LName in LNames do
  begin
    Assert.AreNotEqual('String', LName, 'scalars are left out');
    Assert.IsFalse(LName.StartsWith('__'), 'built-in types are left out');
  end;
  Assert.AreEqual('Board', LNames[0]);
  Assert.IsTrue(Length(LNames) > 5);
end;

procedure TIntrospectionTests.EnumValues_AndInputFields_AreParsed;
var
  LType: TGraphQLTypeInfo;
begin
  FSchema.FindType('CountryKind', LType);
  Assert.AreEqual(2, Integer(Length(LType.EnumValues)));
  Assert.AreEqual('SOVEREIGN', LType.EnumValues[0]);
  FSchema.FindType('CreatePostInput', LType);
  Assert.AreEqual(2, Integer(Length(LType.InputFields)));
  Assert.AreEqual('title', LType.InputFields[0].Name);
end;

procedure TIntrospectionTests.RootFields_QueryAndMutation;
begin
  Assert.AreEqual(4, Integer(Length(FSchema.RootFields(False))));
  Assert.AreEqual(1, Integer(Length(FSchema.RootFields(True))));
  Assert.AreEqual('createPost', FSchema.RootFields(True)[0].Name);
end;

procedure TIntrospectionTests.NoMutationType_RootFieldsAreEmpty;
var
  LData:   TJSONObject;
  LSchema: TGraphQLIntrospection;
begin
  LData := TJSONObject.ParseJSONValue(SchemaJson(False)) as TJSONObject;
  LSchema := TGraphQLIntrospection.Create;
  try
    LSchema.LoadFromData(LData);
    Assert.AreEqual('', LSchema.MutationTypeName);
    Assert.AreEqual(0, Integer(Length(LSchema.RootFields(True))));
  finally
    LSchema.Free;
    LData.Free;
  end;
end;

procedure TIntrospectionTests.Load_SendsIntrospectionQueryThroughTheConnection;
var
  LTransport: TMockTransport;
  LConn:      TGraphQLConnection;
  LSchema:    TGraphQLIntrospection;
begin
  LTransport := TMockTransport.Create('{"data":' + SchemaJson(True) + '}');
  LConn := TGraphQLConnection.Create(nil);
  LConn.Transport := LTransport;
  LConn.Endpoint  := 'https://api.test.com/graphql';
  LSchema := TGraphQLIntrospection.Create;
  try
    LSchema.Load(LConn);
    Assert.IsTrue(LTransport.LastRequest.Query.Contains('__schema'));
    Assert.IsTrue(LSchema.Loaded);
    Assert.AreEqual('Query', LSchema.QueryTypeName);
  finally
    LSchema.Free;
    LConn.Free;
  end;
end;

procedure TIntrospectionTests.Load_ErrorsInResponse_Raises;
var
  LTransport: TMockTransport;
  LConn:      TGraphQLConnection;
  LSchema:    TGraphQLIntrospection;
begin
  LTransport := TMockTransport.Create('{"errors":[{"message":"introspection is disabled"}],"data":null}');
  LConn := TGraphQLConnection.Create(nil);
  LConn.Transport := LTransport;
  LConn.Endpoint  := 'https://api.test.com/graphql';
  LSchema := TGraphQLIntrospection.Create;
  try
    Assert.WillRaise(procedure begin LSchema.Load(LConn); end, EGraphQLResponseError);
    Assert.IsFalse(LSchema.Loaded);
  finally
    LSchema.Free;
    LConn.Free;
  end;
end;

procedure TIntrospectionTests.LoadFromData_WithoutSchema_RaisesAClearError;
var
  LData:   TJSONObject;
  LSchema: TGraphQLIntrospection;
  LMessage: string;
begin
  LData := TJSONObject.ParseJSONValue('{"hello":"world"}') as TJSONObject;
  LSchema := TGraphQLIntrospection.Create;
  try
    LMessage := '';
    try
      LSchema.LoadFromData(LData);
    except
      on E: EGraphQLError do LMessage := E.Message;
    end;
    Assert.IsTrue(LMessage.Contains('introspection'), LMessage);
  finally
    LSchema.Free;
    LData.Free;
  end;
end;

{ TQueryGeneratorTests }

procedure TQueryGeneratorTests.Setup;
begin
  FData   := TJSONObject.ParseJSONValue(SchemaJson(True)) as TJSONObject;
  FSchema := TGraphQLIntrospection.Create;
  FSchema.LoadFromData(FData);
  FRoot := nil;
end;

procedure TQueryGeneratorTests.TearDown;
begin
  FRoot.Free;
  FSchema.Free;
  FData.Free;
end;

procedure TQueryGeneratorTests.NestedSelectionWithVariable_DeclaresItAndFindsTheRows;
begin
  FRoot := TGraphQLSelectionNode.Create('continent');
  FRoot.Args.Values['code'] := '$code';
  FRoot.AddChild('name');
  FRoot.AddChild('countries').AddChild('name');
  TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult);
  Assert.IsTrue(FResult.Text.StartsWith('query($code:ID!) {'), FResult.Text);
  Assert.IsTrue(FResult.Text.Contains('continent(code: $code) {'), FResult.Text);
  Assert.AreEqual('continent.countries', FResult.ItemsPath);
  Assert.AreEqual('{"code":null}', FResult.VariablesJson);
end;

procedure TQueryGeneratorTests.CompositeWithoutChildren_GetsTheScalarFields;
begin
  FRoot := TGraphQLSelectionNode.Create('countries');
  TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult);
  Assert.IsTrue(FResult.Text.Contains('code'), FResult.Text);
  Assert.IsTrue(FResult.Text.Contains('name'));
  Assert.IsTrue(FResult.Text.Contains('capital'));
  Assert.AreEqual('countries', FResult.ItemsPath, 'a root list is the rows itself, no [0]');
  Assert.AreEqual('', FResult.VariablesJson);
end;

procedure TQueryGeneratorTests.AutoSelect_SkipsCompositesDeprecatedAndArgumentFields;
begin
  FRoot := TGraphQLSelectionNode.Create('countries');
  TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult);
  Assert.IsFalse(FResult.Text.Contains('languages'), 'a composite is not a scalar');
  Assert.IsFalse(FResult.Text.Contains('population'), 'deprecated');
  Assert.IsFalse(FResult.Text.Contains('area'), 'needs a required argument');
  Assert.IsTrue(FResult.Text.Contains('kind'), 'an enum is selectable');
end;

procedure TQueryGeneratorTests.PagedList_SuggestsCursorAndTotalPaths;
begin
  FRoot := TGraphQLSelectionNode.Create('posts');
  FRoot.Args.Values['limit']  := '$limit';
  FRoot.Args.Values['cursor'] := '$cursor';
  FRoot.AddChild('data').AddChild('title');
  FRoot.AddChild('meta').AddChild('totalCount');
  FRoot.AddChild('cursor');
  TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult);
  Assert.AreEqual('posts.data', FResult.ItemsPath);
  Assert.AreEqual('posts.cursor', FResult.CursorPath);
  Assert.AreEqual('posts.meta.totalCount', FResult.TotalCountPath);
end;

procedure TQueryGeneratorTests.LimitAndCursorVariables_AreNotInTheVariableSkeleton;
begin
  FRoot := TGraphQLSelectionNode.Create('posts');
  FRoot.Args.Values['limit']  := '$limit';
  FRoot.Args.Values['cursor'] := '$cursor';
  FRoot.AddChild('data').AddChild('id');
  TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult);
  Assert.IsTrue(FResult.Text.StartsWith('query($limit:Int,$cursor:String) {'), FResult.Text);
  Assert.AreEqual('', FResult.VariablesJson, 'TGraphQLQuery fills limit and cursor itself');
end;

procedure TQueryGeneratorTests.DeepestListOnTheFirstPath_IsTheRows;
begin
  // boards is a list too, but the rows are the items inside it
  FRoot := TGraphQLSelectionNode.Create('boards');
  FRoot.Args.Values['ids'] := '$ids';
  with FRoot.AddChild('items_page') do
  begin
    Args.Values['limit']  := '$limit';
    Args.Values['cursor'] := '$cursor';
    AddChild('cursor');
    AddChild('items').AddChild('name');
  end;
  TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult);
  Assert.AreEqual('boards[0].items_page.items', FResult.ItemsPath);
  Assert.AreEqual('boards[0].items_page.cursor', FResult.CursorPath);
  Assert.IsTrue(FResult.Text.Contains('$ids:[ID!]'), FResult.Text);
end;

procedure TQueryGeneratorTests.Mutation_UsesTheMutationRootAndNoRows;
begin
  FRoot := TGraphQLSelectionNode.Create('createPost');
  FRoot.Args.Values['input'] := '$input';
  FRoot.AddChild('id');
  TGraphQLQueryGenerator.Generate(FSchema, rkMutation, FRoot, FResult);
  Assert.IsTrue(FResult.Text.StartsWith('mutation($input:CreatePostInput!) {'), FResult.Text);
  Assert.IsTrue(FResult.Text.Contains('createPost(input: $input)'));
  Assert.AreEqual('', FResult.ItemsPath);
  Assert.AreEqual('{"input":null}', FResult.VariablesJson);
end;

procedure TQueryGeneratorTests.SameVariableTwice_IsDeclaredOnce;
begin
  FRoot := TGraphQLSelectionNode.Create('boards');
  FRoot.Args.Values['ids'] := '$x';
  with FRoot.AddChild('items_page') do
  begin
    Args.Values['limit'] := '$x';   // a second use of the same name: the first type wins
    AddChild('items').AddChild('id');
  end;
  TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult);
  Assert.AreEqual(1, Integer(Length(FResult.Text.Split(['$x:']))) - 1, FResult.Text);
end;

procedure TQueryGeneratorTests.UnknownField_Raises;
begin
  FRoot := TGraphQLSelectionNode.Create('nope');
  Assert.WillRaise(procedure begin TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult); end,
    EGraphQLError);
end;

procedure TQueryGeneratorTests.UnknownArgument_Raises;
begin
  FRoot := TGraphQLSelectionNode.Create('countries');
  FRoot.Args.Values['nope'] := '1';
  Assert.WillRaise(procedure begin TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult); end,
    EGraphQLError);
end;

procedure TQueryGeneratorTests.MissingRequiredArgument_Raises;
var
  LMessage: string;
begin
  FRoot := TGraphQLSelectionNode.Create('continent');   // code: ID! is required
  FRoot.AddChild('name');
  LMessage := '';
  try
    TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult);
  except
    on E: EGraphQLError do LMessage := E.Message;
  end;
  Assert.IsTrue(LMessage.Contains('"code"'), LMessage);
end;

procedure TQueryGeneratorTests.ScalarWithSubFields_Raises;
begin
  FRoot := TGraphQLSelectionNode.Create('countries');
  FRoot.AddChild('name').AddChild('oops');
  Assert.WillRaise(procedure begin TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult); end,
    EGraphQLError);
end;

procedure TQueryGeneratorTests.CompositeWithoutChildren_AndNoAutoSelect_Raises;
begin
  FRoot := TGraphQLSelectionNode.Create('countries');
  Assert.WillRaise(
    procedure begin TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult, False); end,
    EGraphQLError);
end;

procedure TQueryGeneratorTests.Apply_FillsTheQueryComponent;
var
  LQuery: TGraphQLQuery;
begin
  FRoot := TGraphQLSelectionNode.Create('continent');
  FRoot.Args.Values['code'] := '$code';
  FRoot.AddChild('countries').AddChild('name');
  TGraphQLQueryGenerator.Generate(FSchema, rkQuery, FRoot, FResult);
  LQuery := TGraphQLQuery.Create(nil);
  try
    TGraphQLQueryGenerator.Apply(FResult, LQuery);
    Assert.IsTrue(LQuery.Query.Text.Contains('continent(code: $code)'));
    Assert.AreEqual('continent.countries', LQuery.ItemsPath);
    Assert.AreEqual('{"code":null}', Trim(LQuery.QueryVariables.Text));
  finally
    LQuery.Free;
  end;
end;

{ TSelectionTreeTests }

procedure TSelectionTreeTests.Setup;
begin
  FData   := TJSONObject.ParseJSONValue(SchemaJson(True)) as TJSONObject;
  FSchema := TGraphQLIntrospection.Create;
  FSchema.LoadFromData(FData);
  FTree := TGraphQLSelectionTree.Create(FSchema);
end;

procedure TSelectionTreeTests.TearDown;
begin
  FTree.Free;
  FSchema.Free;
  FData.Free;
end;

function TSelectionTreeTests.Kid(AParent: TGraphQLTreeNode; const AName: string): TGraphQLTreeNode;
var
  LNode: TGraphQLTreeNode;
begin
  FTree.Expand(AParent);
  for LNode in AParent.Children do
    if LNode.Field.Name = AName then Exit(LNode);
  Result := nil;
  Assert.Fail('no field ' + AName + ' under ' + AParent.Caption);
end;

function TSelectionTreeTests.Root(const AName: string; AMutation: Boolean): TGraphQLTreeNode;
var
  LNode: TGraphQLTreeNode;
begin
  for LNode in FTree.Roots[Ord(AMutation)].Children do
    if LNode.Field.Name = AName then Exit(LNode);
  Result := nil;
  Assert.Fail('no root field ' + AName);
end;

procedure TSelectionTreeTests.Roots_AreQueryAndMutationWithTheirRootFields;
begin
  Assert.AreEqual(2, Integer(FTree.Roots.Count));
  Assert.IsTrue(FTree.Roots[0].IsKind);
  Assert.AreEqual(Ord(rkQuery), Ord(FTree.Roots[0].Kind));
  Assert.AreEqual(4, Integer(FTree.Roots[0].Children.Count));
  Assert.AreEqual(Ord(rkMutation), Ord(FTree.Roots[1].Kind));
  Assert.AreEqual(1, Integer(FTree.Roots[1].Children.Count));
  Assert.AreEqual(Ord(rkMutation), Ord(FTree.Roots[1].Children[0].Kind), 'children inherit the kind');
end;

procedure TSelectionTreeTests.Expand_LoadsSubFieldsOnce;
var
  LAdded: TArray<TGraphQLTreeNode>;
  LNode:  TGraphQLTreeNode;
begin
  LNode  := Root('continent');
  Assert.IsTrue(LNode.IsComposite);
  Assert.AreEqual(0, Integer(LNode.Children.Count), 'nothing is loaded before it is expanded');
  LAdded := FTree.Expand(LNode);
  Assert.AreEqual(3, Integer(Length(LAdded)));
  Assert.AreEqual(3, Integer(LNode.Children.Count));
  Assert.IsTrue(LNode.Expanded);
  Assert.AreEqual(0, Integer(Length(FTree.Expand(LNode))), 'a second Expand adds nothing');
  Assert.AreEqual(3, Integer(LNode.Children.Count));
end;

procedure TSelectionTreeTests.Expand_ScalarAndKindNodes_AddNothing;
begin
  Assert.AreEqual(0, Integer(Length(FTree.Expand(Kid(Root('continent'), 'name')))));
  Assert.AreEqual(0, Integer(Length(FTree.Expand(FTree.Roots[0]))));
  Assert.AreEqual(0, Integer(Length(FTree.Expand(nil))));
  Assert.IsFalse(Kid(Root('continent'), 'name').IsComposite);
end;

procedure TSelectionTreeTests.Caption_ShowsTickAndType;
var
  LNode: TGraphQLTreeNode;
begin
  LNode := Root('countries');
  Assert.AreEqual('[ ] countries  : [Country!]!', LNode.Caption);
  LNode.Checked := True;
  Assert.AreEqual('[x] countries  : [Country!]!', LNode.Caption);
  Assert.AreEqual('Query  (Query)', FTree.Roots[0].Caption);
  Assert.AreEqual('Mutation  (Mutation)', FTree.Roots[1].Caption);
end;

procedure TSelectionTreeTests.Toggle_OffersIdsAndPagingVariables;
var
  LBoards, LPage: TGraphQLTreeNode;
begin
  LBoards := Root('boards');
  LBoards.Toggle;                                   // optional ids -> offered as a variable
  Assert.AreEqual('ids=$ids', Trim(LBoards.ArgText));   // boards(limit:) is a plain count: not offered
  LPage := Kid(LBoards, 'items_page');              // optional limit/cursor -> the paging pair
  LPage.Toggle;
  Assert.AreEqual('limit=$limit' + sLineBreak + 'cursor=$cursor', Trim(LPage.ArgText));
  Kid(LPage, 'cursor').Toggle;
  Kid(Kid(LPage, 'items'), 'id').Toggle;
end;

procedure TSelectionTreeTests.Toggle_FillsRequiredArgumentsAsVariables_OnlyWhenEmpty;
var
  LNode: TGraphQLTreeNode;
begin
  LNode := Root('continent');
  LNode.Toggle;
  Assert.IsTrue(LNode.Checked);
  Assert.AreEqual('code=$code', Trim(LNode.ArgText));
  LNode.ArgText := 'code="EU"';
  LNode.Toggle;                  // untick
  Assert.IsFalse(LNode.Checked);
  LNode.Toggle;                  // tick again: the user's text stays
  Assert.AreEqual('code="EU"', LNode.ArgText);
  Root('countries').Toggle;      // no required arguments: nothing is filled in
  Assert.AreEqual('', Root('countries').ArgText);
  FTree.Roots[0].Toggle;         // a kind node cannot be ticked
  Assert.IsFalse(FTree.Roots[0].Checked);
end;

procedure TSelectionTreeTests.ArgumentsHint_MarksRequiredArguments;
begin
  Assert.AreEqual('continent(code: ID! (required))', Root('continent').ArgumentsHint);
  Assert.AreEqual('countries has no arguments.', Root('countries').ArgumentsHint);
  Assert.AreEqual('posts(limit: Int, cursor: String)', Root('posts').ArgumentsHint);
end;

procedure TSelectionTreeTests.BuildSelection_TickedDescendants_IncludeTheirAncestors;
var
  LSel:  TGraphQLSelectionNode;
  LKind: TGraphQLRootKind;
  LCont: TGraphQLTreeNode;
begin
  LCont := Root('continent');
  LCont.ArgText := 'code=$code';
  Kid(Kid(LCont, 'countries'), 'capital').Toggle;     // only a grandchild is ticked
  LSel := FTree.BuildSelection(LCont, LKind);
  try
    Assert.IsNotNull(LSel);
    Assert.AreEqual('continent', LSel.FieldName);
    Assert.AreEqual('$code', LSel.Args.Values['code']);
    Assert.AreEqual(1, Integer(LSel.Children.Count), 'only the ticked branch');
    Assert.AreEqual('countries', LSel.Children[0].FieldName);
    Assert.AreEqual('capital', LSel.Children[0].Children[0].FieldName);
  finally
    LSel.Free;
  end;
end;

procedure TSelectionTreeTests.BuildSelection_Mutation_ReportsTheKind;
var
  LSel:  TGraphQLSelectionNode;
  LKind: TGraphQLRootKind;
  LPost: TGraphQLTreeNode;
begin
  LPost := Root('createPost', True);
  LPost.Toggle;                                    // fills input=$input
  Kid(LPost, 'id').Toggle;
  LSel := FTree.BuildSelection(LPost, LKind);
  try
    Assert.AreEqual(Ord(rkMutation), Ord(LKind));
    Assert.AreEqual('createPost', LSel.FieldName);
    Assert.AreEqual('$input', LSel.Args.Values['input']);
  finally
    LSel.Free;
  end;
end;

procedure TSelectionTreeTests.BuildSelection_NothingTicked_ReturnsNil;
var
  LKind: TGraphQLRootKind;
begin
  Assert.IsNull(FTree.BuildSelection(nil, LKind));
  Assert.IsNull(FTree.BuildSelection(Root('continent'), LKind));
end;

procedure TSelectionTreeTests.BuildSelection_FocusDecidesWhichTopLevelFieldWins;
var
  LSel:   TGraphQLSelectionNode;
  LKind:  TGraphQLRootKind;
  LCont, LPosts: TGraphQLTreeNode;
begin
  LCont := Root('continent');
  Kid(LCont, 'name').Toggle;
  LPosts := Root('posts');
  Kid(Kid(LPosts, 'data'), 'title').Toggle;

  LSel := FTree.BuildSelection(Kid(LPosts, 'data'), LKind);   // focus inside posts
  try
    Assert.AreEqual('posts', LSel.FieldName);
  finally
    LSel.Free;
  end;
  LSel := FTree.BuildSelection(Kid(LCont, 'code'), LKind);    // focus inside continent
  try
    Assert.AreEqual('continent', LSel.FieldName);
  finally
    LSel.Free;
  end;
  LSel := FTree.BuildSelection(Root('countries'), LKind);     // nothing ticked there: first ticked one
  try
    Assert.AreEqual('continent', LSel.FieldName);
  finally
    LSel.Free;
  end;
end;

procedure TSelectionTreeTests.BuildSelection_FeedsTheGenerator;
var
  LSel:  TGraphQLSelectionNode;
  LKind: TGraphQLRootKind;
  LGen:  TGraphQLGeneratedQuery;
  LCont: TGraphQLTreeNode;
begin
  LCont := Root('continent');
  Kid(LCont, 'name').Toggle;
  Kid(Kid(LCont, 'countries'), 'name').Toggle;
  LCont.Toggle;                                     // ticking the field itself fills code=$code
  LCont.Toggle;                                     // ... and unticking leaves the argument text
  LSel := FTree.BuildSelection(LCont, LKind);
  try
    TGraphQLQueryGenerator.Generate(FSchema, LKind, LSel, LGen);
    Assert.IsTrue(LGen.Text.StartsWith('query($code:ID!) {'), LGen.Text);
    Assert.AreEqual('continent.countries', LGen.ItemsPath);
  finally
    LSel.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TSelectionTreeTests);
  TDUnitX.RegisterTestFixture(TIntrospectionTests);
  TDUnitX.RegisterTestFixture(TQueryGeneratorTests);

end.
