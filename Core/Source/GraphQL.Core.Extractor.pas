{*
 * GraphQL.Core.Extractor
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * IGraphQLResponseExtractor — contract for vendor JSON navigation (items, cursor, total count).
 *}

unit GraphQL.Core.Extractor;

interface

uses
  System.JSON;

type
  IGraphQLResponseExtractor = interface
    ['{F8B6A5D4-7EC3-4A2B-9D1E-6B5A9F7EC304}']
    function ExtractItems(AData: TJSONObject): TJSONArray;
    function ExtractCursor(AData: TJSONObject): string;
    function ExtractTotalCount(AData: TJSONObject): Integer;
  end;

implementation

end.
