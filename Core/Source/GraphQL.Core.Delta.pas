{*
 * GraphQL.Core.Delta
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * TGraphQLDelta — carries operation type and field changes from CachedUpdates to BuildMutation.
 *}

unit GraphQL.Core.Delta;

interface

{$SCOPEDENUMS ON}

uses
  System.Variants, System.JSON;

type
  TGraphQLOperation = (goInsert, goUpdate, goDelete);

  TGraphQLFieldChange = record
    FieldName: string;
    OldValue:  Variant;
    NewValue:  Variant;
  end;

  TGraphQLDelta = record
    Operation:    TGraphQLOperation;
    KeyFields:    TArray<TGraphQLFieldChange>;
    FieldChanges: TArray<TGraphQLFieldChange>;
  end;

  // One request ApplyUpdates sends for a changed row: the GraphQL text and, optionally, its
  // variables. ApplyUpdates frees Variables once the row has been handled.
  TGraphQLMutationRequest = record
    Query:     string;
    Variables: TJSONObject;
  end;

implementation

end.
