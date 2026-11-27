{*
 * GraphQL.Monday.Errors
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * monday.com error hierarchy: EMondayAPIError, EMondayRateLimitError.
 *}

unit GraphQL.Monday.Errors;

interface

uses
  GraphQL.Core.Errors;

type
  EMondayAPIError       = class(EGraphQLResponseError);
  EMondayRateLimitError = class(EMondayAPIError);

implementation

end.
