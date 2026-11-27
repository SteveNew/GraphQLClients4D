{*
 * GraphQL.Core.Errors
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * Error hierarchy: EGraphQLError, EGraphQLNetworkError, EGraphQLResponseError.
 *}

unit GraphQL.Core.Errors;

interface

uses
  Data.DB;

type
  EGraphQLError         = class(EDatabaseError);
  EGraphQLNetworkError  = class(EGraphQLError);
  EGraphQLResponseError = class(EGraphQLError);

implementation

end.
