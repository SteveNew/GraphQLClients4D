{*
 * GraphQL.Core.QueryGenerator
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * Turns a field selection into GraphQL text, checked against an introspected schema
 * (GraphQL.Core.Introspection), and works out what TGraphQLQuery needs to run it: the path to
 * the rows, a paging cursor and a total count when the selection has them, and a skeleton for
 * the variables. No UI types: a tree view, a wizard or code can build the selection.
 *
 *   Root := TGraphQLSelectionNode.Create('continent');
 *   Root.Args.Values['code'] := '$code';            // $name = a GraphQL variable
 *   Root.AddChild('name');
 *   Root.AddChild('countries').AddChild('name');
 *   TGraphQLQueryGenerator.Generate(Schema, rkQuery, Root, Result);
 *   TGraphQLQueryGenerator.Apply(Result, GraphQLQuery1);
 *}

unit GraphQL.Core.QueryGenerator;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  GraphQL.Core.Introspection,
  GraphQL.Core.Query;

type
  TGraphQLRootKind = (rkQuery, rkMutation);

  // One field in the selection, with its arguments and sub-fields
  TGraphQLSelectionNode = class
  private
    FFieldName: string;
    FArgs:      TStringList;
    FChildren:  TObjectList<TGraphQLSelectionNode>;
  public
    constructor Create(const AFieldName: string);
    destructor  Destroy; override;
    // Adds (and owns) a sub-field and returns it
    function  AddChild(const AFieldName: string): TGraphQLSelectionNode;
    function  FindChild(const AFieldName: string): TGraphQLSelectionNode;
    property  FieldName: string read FFieldName;
    // Name=Value lines. Value is a GraphQL literal (a quoted string, a number, an enum value,
    // an object like {a:1}) or $name for a variable; it is inserted as written, not escaped.
    property  Args: TStringList read FArgs;
    property  Children: TObjectList<TGraphQLSelectionNode> read FChildren;
  end;

  TGraphQLGeneratedQuery = record
    Text:           string;   // the complete document, e.g. query($code:ID!){ continent(...){...} }
    ItemsPath:      string;   // path to the rows for TGraphQLQuery; '' if there is no list of objects
    CursorPath:     string;   // suggested paging cursor path, '' when the selection has none
    TotalCountPath: string;   // suggested total-count path, '' when none
    VariablesJson:  string;   // {"name":null,...} for the declared variables, '' when there are none
  end;

  TGraphQLQueryGenerator = class
  public
    // Builds the document for ARoot, a field of the schema's Query (or Mutation) root type.
    // A composite field without sub-fields gets the scalar fields of its type (when
    // AAutoSelect is True), so a one-node selection is enough to get a runnable query.
    // Raises EGraphQLError for unknown fields or arguments and for required arguments that
    // are missing.
    class procedure Generate(ASchema: TGraphQLIntrospection; AKind: TGraphQLRootKind;
      ARoot: TGraphQLSelectionNode; out AResult: TGraphQLGeneratedQuery;
      AAutoSelect: Boolean = True); static;
    // Writes Query, ItemsPath, CursorPath, TotalCountPath and (when there are variables
    // other than the automatic $limit / $cursor) QueryVariables into the component
    class procedure Apply(const AResult: TGraphQLGeneratedQuery; AQuery: TGraphQLQuery); static;
  end;

implementation

uses
  System.JSON, System.StrUtils,
  GraphQL.Core.Errors;

{ TGraphQLSelectionNode }

constructor TGraphQLSelectionNode.Create(const AFieldName: string);
begin
  inherited Create;
  FFieldName := AFieldName;
  FArgs      := TStringList.Create;
  FChildren  := TObjectList<TGraphQLSelectionNode>.Create(True);
end;

destructor TGraphQLSelectionNode.Destroy;
begin
  FChildren.Free;
  FArgs.Free;
  inherited;
end;

function TGraphQLSelectionNode.AddChild(const AFieldName: string): TGraphQLSelectionNode;
begin
  Result := TGraphQLSelectionNode.Create(AFieldName);
  FChildren.Add(Result);
end;

function TGraphQLSelectionNode.FindChild(const AFieldName: string): TGraphQLSelectionNode;
var
  LChild: TGraphQLSelectionNode;
begin
  for LChild in FChildren do
    if LChild.FieldName = AFieldName then
      Exit(LChild);
  Result := nil;
end;

{ TGraphQLQueryGenerator }

type
  TVariableDecls = TList<TPair<string, string>>;   // variable name -> type, in order of first use

procedure DeclareVariable(ADecls: TVariableDecls; const AName, AType: string);
var
  LPair: TPair<string, string>;
begin
  for LPair in ADecls do
    if LPair.Key = AName then Exit;   // the first use decides the type
  ADecls.Add(TPair<string, string>.Create(AName, AType));
end;

// Fields that can be selected without arguments: scalars and enums, not deprecated
procedure SelectableScalars(ASchema: TGraphQLIntrospection; AType: TGraphQLTypeInfo;
  AList: TList<string>);
var
  LField:  TGraphQLFieldInfo;
  LArg:    TGraphQLInputValue;
  LNeeds:  Boolean;
  LTarget: TGraphQLTypeInfo;
begin
  for LField in AType.Fields do
  begin
    if LField.IsDeprecated or LField.TypeRef.IsComposite then Continue;
    if LField.TypeRef.Kind = tkInputObject then Continue;
    LNeeds := False;
    for LArg in LField.Args do
      if LArg.IsRequired then LNeeds := True;
    if LNeeds then Continue;
    // a scalar or an enum (enums are named types of kind tkEnum)
    if (LField.TypeRef.Kind = tkScalar) or
       (ASchema.FindType(LField.TypeRef.Name, LTarget) and (LTarget.Kind = tkEnum)) then
      AList.Add(LField.Name);
  end;
end;

// Writes the field and, recursively, its selection. AFieldType is the type the field is
// selected on (its parent).
function EmitField(ASchema: TGraphQLIntrospection; AParentType: TGraphQLTypeInfo;
  ANode: TGraphQLSelectionNode; ADecls: TVariableDecls; AAutoSelect: Boolean;
  const AIndent: string): string;
var
  LField:    TGraphQLFieldInfo;
  LArg:      TGraphQLInputValue;
  LArgText:  TStringList;
  LI:        Integer;
  LName:     string;
  LValue:    string;
  LFound:    Boolean;
  LType:     TGraphQLTypeInfo;
  LChild:    TGraphQLSelectionNode;
  LBody:     string;
  LAuto:     TList<string>;
  LAutoName: string;
begin
  if not AParentType.FindField(ANode.FieldName, LField) then
    raise EGraphQLError.CreateFmt('The type %s has no field "%s"', [AParentType.Name, ANode.FieldName]);

  // Arguments: each must exist; required ones must be there
  LArgText := TStringList.Create;
  try
    for LI := 0 to ANode.Args.Count - 1 do
    begin
      LName  := ANode.Args.Names[LI];
      LValue := ANode.Args.ValueFromIndex[LI];
      LFound := False;
      for LArg in LField.Args do
        if LArg.Name = LName then
        begin
          LFound := True;
          if LValue.StartsWith('$') then
            DeclareVariable(ADecls, LValue.Substring(1), LArg.TypeRef.Display);
          Break;
        end;
      if not LFound then
        raise EGraphQLError.CreateFmt('The field %s.%s has no argument "%s"',
          [AParentType.Name, LField.Name, LName]);
      LArgText.Add(LName + ': ' + LValue);
    end;
    for LArg in LField.Args do
      if LArg.IsRequired and (ANode.Args.IndexOfName(LArg.Name) < 0) then
        raise EGraphQLError.CreateFmt('The field %s.%s requires the argument "%s" (%s)',
          [AParentType.Name, LField.Name, LArg.Name, LArg.TypeRef.Display]);

    Result := AIndent + LField.Name;
    if LArgText.Count > 0 then
      Result := Result + '(' + string.Join(', ', LArgText.ToStringArray) + ')';
  finally
    LArgText.Free;
  end;

  if not LField.TypeRef.IsComposite then
  begin
    if ANode.Children.Count > 0 then
      raise EGraphQLError.CreateFmt('%s.%s is a scalar and cannot have sub-fields',
        [AParentType.Name, LField.Name]);
    Exit;
  end;

  if not ASchema.FindType(LField.TypeRef.Name, LType) then
    raise EGraphQLError.CreateFmt('The schema has no type "%s"', [LField.TypeRef.Name]);

  LBody := '';
  if ANode.Children.Count > 0 then
  begin
    for LChild in ANode.Children do
      LBody := LBody + EmitField(ASchema, LType, LChild, ADecls, AAutoSelect, AIndent + '  ') + sLineBreak;
  end
  else if AAutoSelect then
  begin
    LAuto := TList<string>.Create;
    try
      SelectableScalars(ASchema, LType, LAuto);
      for LAutoName in LAuto do
        LBody := LBody + AIndent + '  ' + LAutoName + sLineBreak;
    finally
      LAuto.Free;
    end;
  end;
  if LBody = '' then
    raise EGraphQLError.CreateFmt('Select at least one field of %s (%s.%s)',
      [LType.Name, AParentType.Name, LField.Name]);

  Result := Result + ' {' + sLineBreak + LBody + AIndent + '}';
end;

// Looks for the rows: the deepest list of objects on the first composite path. APath is the
// path to ANode's parent; AParentNode is the node that holds the rows (nil for a root list).
function FindRows(ASchema: TGraphQLIntrospection; AParentType: TGraphQLTypeInfo;
  ANode: TGraphQLSelectionNode; out ARowsPath, AHolderPath: string;
  out AHolder: TGraphQLSelectionNode): Boolean;
var
  LField:  TGraphQLFieldInfo;
  LType:   TGraphQLTypeInfo;
  LChild:  TGraphQLSelectionNode;
  LSeg:    string;
  LRows, LHolderPath: string;
  LHolder: TGraphQLSelectionNode;
begin
  Result := False;
  ARowsPath := ''; AHolderPath := ''; AHolder := nil;
  if not AParentType.FindField(ANode.FieldName, LField) then Exit;
  if not LField.TypeRef.IsComposite then Exit;
  if not ASchema.FindType(LField.TypeRef.Name, LType) then Exit;

  // a list in the middle of the path is addressed by its first element
  LSeg := ANode.FieldName;
  if LField.TypeRef.IsList then LSeg := LSeg + '[0]';

  for LChild in ANode.Children do
    if FindRows(ASchema, LType, LChild, LRows, LHolderPath, LHolder) then
    begin
      ARowsPath := LSeg + '.' + LRows;
      if LHolder <> nil then
      begin
        AHolder     := LHolder;
        AHolderPath := LSeg + '.' + LHolderPath;
      end
      else
      begin
        AHolder     := ANode;     // the rows are a direct child of this node
        AHolderPath := LSeg;
      end;
      Exit(True);
    end;

  if LField.TypeRef.IsList then
  begin
    ARowsPath   := ANode.FieldName;   // the rows themselves: no [0]
    AHolder     := nil;
    AHolderPath := '';
    Exit(True);
  end;
end;

class procedure TGraphQLQueryGenerator.Generate(ASchema: TGraphQLIntrospection;
  AKind: TGraphQLRootKind; ARoot: TGraphQLSelectionNode; out AResult: TGraphQLGeneratedQuery;
  AAutoSelect: Boolean);
var
  LRootName:  string;
  LRootType:  TGraphQLTypeInfo;
  LDecls:     TVariableDecls;
  LBody:      string;
  LHeader:    string;
  LParts:     TStringList;
  LPair:      TPair<string, string>;
  LVars:      TJSONObject;
  LHolder:    TGraphQLSelectionNode;
  LHolderPath, LRowsPath: string;
  LField:     TGraphQLFieldInfo;
  LChild, LSub: TGraphQLSelectionNode;
  LName:      string;
begin
  AResult.Text := ''; AResult.ItemsPath := ''; AResult.CursorPath := '';
  AResult.TotalCountPath := ''; AResult.VariablesJson := '';

  if (ASchema = nil) or not ASchema.Loaded then
    raise EGraphQLError.Create('The schema has not been loaded');
  if ARoot = nil then
    raise EGraphQLError.Create('No field is selected');
  if AKind = rkMutation then LRootName := ASchema.MutationTypeName else LRootName := ASchema.QueryTypeName;
  if (LRootName = '') or not ASchema.FindType(LRootName, LRootType) then
    raise EGraphQLError.Create('The API has no ' + IfThen(AKind = rkMutation, 'mutation', 'query') + ' type');

  LDecls := TVariableDecls.Create;
  try
    LBody := EmitField(ASchema, LRootType, ARoot, LDecls, AAutoSelect, '  ');

    LHeader := IfThen(AKind = rkMutation, 'mutation', 'query');
    if LDecls.Count > 0 then
    begin
      LParts := TStringList.Create;
      try
        for LPair in LDecls do
          LParts.Add('$' + LPair.Key + ':' + LPair.Value);
        LHeader := LHeader + '(' + string.Join(',', LParts.ToStringArray) + ')';
      finally
        LParts.Free;
      end;
    end;
    AResult.Text := LHeader + ' {' + sLineBreak + LBody + sLineBreak + '}';

    // Rows, paging and total hints for TGraphQLQuery
    if (AKind = rkQuery) and LRootType.FindField(ARoot.FieldName, LField) then
      if FindRows(ASchema, LRootType, ARoot, LRowsPath, LHolderPath, LHolder) then
      begin
        AResult.ItemsPath := LRowsPath;
        if LHolder <> nil then
        begin
          // scalars next to the rows, or inside a sibling object (e.g. meta { totalCount })
          for LChild in LHolder.Children do
          begin
            LName := LChild.FieldName;
            if (LChild.Children.Count = 0) then
            begin
              if (AResult.CursorPath = '') and
                 ((LName = 'cursor') or (LName = 'nextCursor') or (LName = 'endCursor')) then
                AResult.CursorPath := LHolderPath + '.' + LName;
              if (AResult.TotalCountPath = '') and
                 ((LName = 'totalCount') or (LName = 'total') or (LName = 'items_count')) then
                AResult.TotalCountPath := LHolderPath + '.' + LName;
            end
            else
              for LSub in LChild.Children do
              begin
                if (AResult.CursorPath = '') and
                   ((LSub.FieldName = 'cursor') or (LSub.FieldName = 'nextCursor') or
                    (LSub.FieldName = 'endCursor')) then
                  AResult.CursorPath := LHolderPath + '.' + LName + '.' + LSub.FieldName;
                if (AResult.TotalCountPath = '') and
                   ((LSub.FieldName = 'totalCount') or (LSub.FieldName = 'total')) then
                  AResult.TotalCountPath := LHolderPath + '.' + LName + '.' + LSub.FieldName;
              end;
          end;
        end;
      end;

    // {"name":null,...} for the declared variables the user still has to fill in
    LVars := TJSONObject.Create;
    try
      for LPair in LDecls do
        if (LPair.Key <> 'limit') and (LPair.Key <> 'cursor') then
          LVars.AddPair(LPair.Key, TJSONNull.Create);
      if LVars.Count > 0 then
        AResult.VariablesJson := LVars.ToJSON;
    finally
      LVars.Free;
    end;
  finally
    LDecls.Free;
  end;
end;

class procedure TGraphQLQueryGenerator.Apply(const AResult: TGraphQLGeneratedQuery;
  AQuery: TGraphQLQuery);
begin
  AQuery.Query.Text     := AResult.Text;
  AQuery.ItemsPath      := AResult.ItemsPath;
  AQuery.CursorPath     := AResult.CursorPath;
  AQuery.TotalCountPath := AResult.TotalCountPath;
  if AResult.VariablesJson <> '' then
    AQuery.QueryVariables.Text := AResult.VariablesJson
  else
    AQuery.QueryVariables.Clear;
end;

end.
