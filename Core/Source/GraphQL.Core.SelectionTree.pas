{*
 * GraphQL.Core.SelectionTree
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License - see LICENSE in the repository root.
 *
 * TGraphQLSelectionTree - the model behind a "tick the fields you want" tree view of a GraphQL
 * schema. It holds what a UI needs and nothing visual: the nodes (Query and Mutation, their
 * fields, the fields of those fields...), which are ticked, the argument text typed for each
 * field, and the step from a ticked tree to a TGraphQLSelectionNode for the query generator.
 * A VCL tree, an FMX tree or a console can all sit on top of it; the schema explorer example
 * and the design-time query editor do.
 *
 * Sub-fields are loaded the first time a node is expanded, so recursive schemas
 * (Continent -> Country -> Continent ...) never have to be built up front.
 *}

unit GraphQL.Core.SelectionTree;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  GraphQL.Core.Introspection,
  GraphQL.Core.QueryGenerator;

type
  TGraphQLTreeNode = class
  private
    FParent:    TGraphQLTreeNode;
    FChildren:  TObjectList<TGraphQLTreeNode>;
    FField:     TGraphQLFieldInfo;
    FOwnerType: string;
    FKind:      TGraphQLRootKind;
    FIsKind:    Boolean;
    FChecked:   Boolean;
    FArgText:   string;
    FExpanded:  Boolean;
    FTitle:     string;
  public
    constructor Create(AParent: TGraphQLTreeNode);
    destructor  Destroy; override;
    // The "Query" / "Mutation" top-level nodes: they can be expanded but not ticked
    property IsKind:    Boolean            read FIsKind;
    property Kind:      TGraphQLRootKind   read FKind;
    property Field:     TGraphQLFieldInfo  read FField;
    property OwnerType: string             read FOwnerType;   // the type the field belongs to
    property Parent:    TGraphQLTreeNode   read FParent;
    property Children:  TObjectList<TGraphQLTreeNode> read FChildren;
    property Checked:   Boolean            read FChecked write FChecked;
    // Name=Value lines for the field's arguments; Value is a literal or $variable
    property ArgText:   string             read FArgText write FArgText;
    property Expanded:  Boolean            read FExpanded;
    // Object, interface or union fields have sub-fields
    function  IsComposite: Boolean;
    // "[x] name  : [Country!]!" - or "Query  (Query)" for the kind nodes
    function  Caption: string;
    // "continent(code: ID! (required))" and so on, for a hint above the arguments box
    function  ArgumentsHint: string;
    // Flips Checked. Ticking a field whose required arguments are not filled in yet offers
    // each as a variable of the same name (code=$code).
    procedure Toggle;
    // The top-level field (a child of Query/Mutation) this node is, or is under; nil for a kind node
    function  FieldRoot: TGraphQLTreeNode;
  end;

  TGraphQLSelectionTree = class
  private
    FSchema: TGraphQLIntrospection;
    FRoots:  TObjectList<TGraphQLTreeNode>;
    function  AddField(AParent: TGraphQLTreeNode; const AField: TGraphQLFieldInfo;
      const AOwnerType: string): TGraphQLTreeNode;
    function  IncludeNode(ANode: TGraphQLTreeNode; AParentSel: TGraphQLSelectionNode): Boolean;
  public
    // Builds the Query node (and the Mutation node when the API has mutations) with their
    // root fields. ASchema must stay alive as long as the tree.
    constructor Create(ASchema: TGraphQLIntrospection);
    destructor  Destroy; override;
    property  Roots: TObjectList<TGraphQLTreeNode> read FRoots;
    // Loads ANode's sub-fields the first time; returns the nodes that were just added
    // (empty when it was loaded before or has none)
    function  Expand(ANode: TGraphQLTreeNode): TArray<TGraphQLTreeNode>;
    // The selection for the query or mutation ticked under AFocus's top-level field - or, when
    // nothing is ticked there, the first ticked top-level field of the same kind. Ancestors of
    // ticked fields are included. Caller frees the result; nil when nothing is ticked.
    // AFocus may be nil (the Query side is used).
    function  BuildSelection(AFocus: TGraphQLTreeNode; out AKind: TGraphQLRootKind): TGraphQLSelectionNode;
  end;

implementation

{ TGraphQLTreeNode }

constructor TGraphQLTreeNode.Create(AParent: TGraphQLTreeNode);
begin
  inherited Create;
  FParent   := AParent;
  FChildren := TObjectList<TGraphQLTreeNode>.Create(True);
  if AParent <> nil then
    FKind := AParent.Kind;
end;

destructor TGraphQLTreeNode.Destroy;
begin
  FChildren.Free;
  inherited;
end;

function TGraphQLTreeNode.IsComposite: Boolean;
begin
  Result := FIsKind or FField.TypeRef.IsComposite;
end;

function TGraphQLTreeNode.Caption: string;
begin
  if FIsKind then
    Exit(FTitle);
  if FChecked then
    Result := '[x] '
  else
    Result := '[ ] ';
  Result := Result + FField.Name + '  : ' + FField.TypeRef.Display;
end;

function TGraphQLTreeNode.ArgumentsHint: string;
var
  LArg: TGraphQLInputValue;
begin
  if FIsKind then
    Exit('Select a field to see its arguments.');
  Result := '';
  for LArg in FField.Args do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + LArg.Name + ': ' + LArg.TypeRef.Display;
    if LArg.IsRequired then Result := Result + ' (required)';
  end;
  if Result = '' then
    Result := FField.Name + ' has no arguments.'
  else
    Result := FField.Name + '(' + Result + ')';
end;

procedure TGraphQLTreeNode.Toggle;
var
  LArg: TGraphQLInputValue;
  LPaged: Boolean;
begin
  if FIsKind then Exit;
  FChecked := not FChecked;
  // Required arguments become variables. So do the ones every list/paging field wants even though
  // they are optional: ids, and limit/cursor (TGraphQLQuery fills $limit/$cursor from PageSize and
  // the cursor path, so one ticked field pages without any hand-written text).
  if FChecked and (Trim(FArgText) = '') then
  begin
    // limit only means "page size" next to a cursor (boards(limit:) is a plain count)
    LPaged := False;
    for LArg in FField.Args do
      if SameText(LArg.Name, 'cursor') then LPaged := True;
    for LArg in FField.Args do
      if LArg.IsRequired or SameText(LArg.Name, 'ids') or
         (LPaged and (SameText(LArg.Name, 'limit') or SameText(LArg.Name, 'cursor'))) then
        FArgText := FArgText + LArg.Name + '=$' + LArg.Name + sLineBreak;
  end;
end;

function TGraphQLTreeNode.FieldRoot: TGraphQLTreeNode;
begin
  Result := Self;
  while (Result <> nil) and (Result.Parent <> nil) and (Result.Parent.Parent <> nil) do
    Result := Result.Parent;
  if (Result <> nil) and Result.IsKind then
    Result := nil;
end;

{ TGraphQLSelectionTree }

constructor TGraphQLSelectionTree.Create(ASchema: TGraphQLIntrospection);
var
  LKind:  TGraphQLTreeNode;
  LField: TGraphQLFieldInfo;
begin
  inherited Create;
  FSchema := ASchema;
  FRoots  := TObjectList<TGraphQLTreeNode>.Create(True);

  LKind := TGraphQLTreeNode.Create(nil);
  LKind.FIsKind   := True;
  LKind.FKind     := rkQuery;
  LKind.FTitle    := 'Query  (' + ASchema.QueryTypeName + ')';
  LKind.FExpanded := True;
  FRoots.Add(LKind);
  for LField in ASchema.RootFields(False) do
    AddField(LKind, LField, ASchema.QueryTypeName);

  if ASchema.MutationTypeName <> '' then
  begin
    LKind := TGraphQLTreeNode.Create(nil);
    LKind.FIsKind   := True;
    LKind.FKind     := rkMutation;
    LKind.FTitle    := 'Mutation  (' + ASchema.MutationTypeName + ')';
    LKind.FExpanded := True;
    FRoots.Add(LKind);
    for LField in ASchema.RootFields(True) do
      AddField(LKind, LField, ASchema.MutationTypeName);
  end;
end;

destructor TGraphQLSelectionTree.Destroy;
begin
  FRoots.Free;
  inherited;
end;

function TGraphQLSelectionTree.AddField(AParent: TGraphQLTreeNode; const AField: TGraphQLFieldInfo;
  const AOwnerType: string): TGraphQLTreeNode;
begin
  Result := TGraphQLTreeNode.Create(AParent);
  Result.FField     := AField;
  Result.FOwnerType := AOwnerType;
  AParent.Children.Add(Result);
end;

function TGraphQLSelectionTree.Expand(ANode: TGraphQLTreeNode): TArray<TGraphQLTreeNode>;
var
  LType:  TGraphQLTypeInfo;
  LField: TGraphQLFieldInfo;
  LList:  TList<TGraphQLTreeNode>;
begin
  SetLength(Result, 0);
  if (ANode = nil) or ANode.FExpanded or ANode.FIsKind then Exit;
  ANode.FExpanded := True;
  if not FSchema.FindType(ANode.Field.TypeRef.Name, LType) then Exit;
  LList := TList<TGraphQLTreeNode>.Create;
  try
    for LField in LType.Fields do
      LList.Add(AddField(ANode, LField, LType.Name));
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

// Adds ANode's selection under AParentSel; False (and nothing added) when neither the node
// nor any of its descendants is ticked
function TGraphQLSelectionTree.IncludeNode(ANode: TGraphQLTreeNode;
  AParentSel: TGraphQLSelectionNode): Boolean;
var
  LSel:   TGraphQLSelectionNode;
  LChild: TGraphQLTreeNode;
  LAny:   Boolean;
  LLines: TStringList;
  I:      Integer;
begin
  LSel := AParentSel.AddChild(ANode.Field.Name);
  LLines := TStringList.Create;
  try
    LLines.Text := ANode.ArgText;
    for I := 0 to LLines.Count - 1 do
      if Pos('=', LLines[I]) > 1 then
        LSel.Args.Values[Trim(LLines.Names[I])] := Trim(LLines.ValueFromIndex[I]);
  finally
    LLines.Free;
  end;
  LAny := False;
  for LChild in ANode.Children do
    if IncludeNode(LChild, LSel) then
      LAny := True;
  Result := ANode.Checked or LAny;
  if not Result then
    AParentSel.Children.Remove(LSel);
end;

function TGraphQLSelectionTree.BuildSelection(AFocus: TGraphQLTreeNode;
  out AKind: TGraphQLRootKind): TGraphQLSelectionNode;
var
  LHolder:   TGraphQLSelectionNode;
  LKindNode: TGraphQLTreeNode;
  LFocusRoot, LNode: TGraphQLTreeNode;
begin
  Result := nil;
  AKind  := rkQuery;
  if FRoots.Count = 0 then Exit;

  // The Query/Mutation node the focus is under
  LKindNode := AFocus;
  while (LKindNode <> nil) and (LKindNode.Parent <> nil) do
    LKindNode := LKindNode.Parent;
  if LKindNode = nil then
    LKindNode := FRoots[0];
  AKind := LKindNode.Kind;

  LHolder := TGraphQLSelectionNode.Create('');
  try
    LFocusRoot := nil;
    if AFocus <> nil then
      LFocusRoot := AFocus.FieldRoot;
    if (LFocusRoot <> nil) and IncludeNode(LFocusRoot, LHolder) then
      Result := LHolder.Children.Extract(LHolder.Children[LHolder.Children.Count - 1])
    else
    begin
      LHolder.Children.Clear;
      for LNode in LKindNode.Children do
        if IncludeNode(LNode, LHolder) then
        begin
          Result := LHolder.Children.Extract(LHolder.Children[LHolder.Children.Count - 1]);
          Break;
        end;
    end;
  finally
    LHolder.Free;
  end;
end;

end.
