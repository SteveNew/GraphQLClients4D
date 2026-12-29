# GraphQL Clients for Delphi

[![Delphi Supported Versions](https://img.shields.io/badge/Delphi-11%20|%2012%20|%2013-blue?logo=delphi)](https://www.embarcadero.com/products/delphi)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
![Tests](docs/badges/tests-passed.svg)

A Delphi 11+ component library that wraps GraphQL APIs as `TDataSet`-family objects. Drop a `TMondayConnection` and `TMondayDataSet` on a form, set an API token and board ID, call `Open`, and bind the result to a `TDBGrid` or LiveBindings — no HTTP plumbing required.

## Overview

| Layer | Namespace | Purpose |
|---|---|---|
| Core | `GraphQL.Core.*` | API-agnostic GraphQL client, `TGraphQLDataSet` base class and `TGraphQLQuery` (run your own GraphQL) |
| Monday | `GraphQL.Monday.*` | monday.com vendor implementation |
| Design | `GraphQL.Design.*` | Design-time palette registration and property editors (`BoardId`, `Columns`, `FilterRules`, the `TGraphQLQuery.Query` builder) |

`TGraphQLDataSet` descends from `TFDMemTable`. Published properties that do not apply to GraphQL use (`FileName`, `LocalSQL`, `StorageName`, etc.) are hidden; all other FireDAC features — `CachedUpdates`, field filters, `TDataSource`, master-detail linking — work normally.

## Installation

**Prerequisites:** RAD Studio 11 Alexandria or later, FireDAC (included with RAD Studio).

1. Build the runtime package:
   `msbuild "packages\RAD Studio 13.0\GraphQLClients4D.dproj" /t:Build /p:Config=Debug;Platform=Win32`

2. Build the design package:
   `msbuild "packages\RAD Studio 13.0\GraphQLClients4D_D.dproj" /t:Build /p:Config=Debug;Platform=Win32`

3. In the IDE: **Component › Install Packages › Add** — select `GraphQLClients4D_D.bpl`.

4. Add `Core\Source` and `Monday\Source` to your project's library search path.

## Quick Start

### Drop-and-bind (VCL)

1. Drop a `TMondayConnection` on a form or data module. Set `ApiToken`, then set `Connected := True` — the IDE fetches your board list immediately.
2. Drop a `TMondayDataSet`. Set `Connection`, then click the `BoardId` field in the Object Inspector — a dropdown lists every accessible board by name. Select one.
3. Drop a `TDataSource` → `DataSet := MondayDataSet1`.
4. Drop a `TDBGrid` → `DataSource := DataSource1`.
5. Call `MondayDataSet1.Open` from `FormCreate`.

### Code-only setup

```pascal
uses
  GraphQL.Monday.Connection, GraphQL.Monday.DataSet;

procedure TForm1.FormCreate(Sender: TObject);
begin
  FConn := TMondayConnection.Create(Self);
  FConn.ApiToken := GetEnvironmentVariable('MONDAY_API_TOKEN');

  FDS := TMondayDataSet.Create(Self);
  FDS.Connection := FConn;
  FDS.BoardId    := 1234567890;
  FDS.Open;                    // fetches first page (up to 100 items)

  DataSource1.DataSet := FDS;
end;
```

### Filter by column rules

```pascal
FDS.BoardId := 1234567890;

// Status column — use the label text; the index is resolved automatically
with FDS.FilterRules.Add do
begin
  ColumnId     := 'project_status';
  CompareValue := 'Done,Stuck';   // resolved to [1,2] using the board's column schema
  Operator     := TMondayFilterOperator.foAnyOf;
end;

// Text/name column — compare_value is the literal string
with FDS.FilterRules.Add do
begin
  ColumnId     := 'name';
  CompareValue := 'My Task';
  Operator     := TMondayFilterOperator.foContainsText;
end;

// No-value operator
with FDS.FilterRules.Add do
begin
  ColumnId := 'assignee';
  Operator := TMondayFilterOperator.foIsEmpty;
end;

FDS.Open;
```

`FilterRules` maps to monday.com's `query_params.rules` argument. When a filter is active, `items_count` is omitted and `TotalItemCount` returns `-1`.

`FilterRules` is a `TOwnedCollection` and is editable in the Object Inspector at design time.

**Status column serialisation:** monday.com requires status `compare_value` as integer indices (`[1,2]`), not quoted strings. `FilterRules` resolves label text to indices automatically using the board's cached column schema — no manual lookup needed. For each comma-delimited value in `CompareValue`, if the column type is `status` the label text is looked up in the schema and emitted as an unquoted integer; text and name columns always use quoted strings.

### Filter by group

monday.com organises items into groups (board sections). `group` is a pseudo-column you can filter on using `FilterRules` — no extra property needed:

```pascal
with FDS.FilterRules.Add do
begin
  ColumnId     := 'group';
  CompareValue := 'new_group12345';  // the group's id from monday.com
  Operator     := TMondayFilterOperator.foAnyOf;
end;
FDS.Open;
```

Combine with other rules using the same `FilterRules` collection. Group IDs are visible in the monday.com board URL and via the Groups API. `TotalItemCount` returns `-1` when any filter rule is active.

### Fetch all pages

```pascal
FDS.AutoFetchAll := True;
FDS.Open;   // blocks until all pages are downloaded
```

### Manual pagination

```pascal
FDS.Open;
while FDS.CurrentCursor <> '' do
  FDS.FetchNextPage;
```

Rows fetched from the server are never treated as pending changes, so `FetchNextPage` is safe to use together with `CachedUpdates` — your own unsent edits stay pending while new pages load.

### Page size

```pascal
FDS.PageSize := 50;   // items per request (default 100)
```

`PageSize` is sent as `items_page(limit:…)` on every page request.

### Select columns

```pascal
FDS.Columns.CommaText := 'project_status,Due date';   // ids and/or titles
FDS.Open;
```

By default every board column becomes a field. When `Columns` is non-empty, only the listed columns are defined as fields and requested from the API (`column_values(ids:[…])`). `id` and `name` are always present, whether listed or not.

Each entry is matched against the column **id** first, then the column **title**, case-insensitively. The id is the canonical form — it is what ends up in the DFM when you use the Object Inspector editor, and it is the only form that always works, because monday.com allows two columns to share a title. `Open` raises `EGraphQLError` if an entry matches no column, or if a title matches more than one column (use the id then). At design time, when the connection is connected and a `BoardId` is chosen, the `Columns` property opens a checklist of `Title (id) · type`; otherwise it falls back to the plain text list.

### Raw GraphQL queries (TGraphQLQuery)

`TGraphQLQuery` runs GraphQL text you write - the counterpart of FireDAC's `TFDQuery` next to `TFDTable` (`TMondayDataSet` generates the query for you, `TGraphQLQuery` sends yours). It works with any `TGraphQLConnection` (also on the palette) or `TMondayConnection`, and is on the `GraphQLClients4D` palette. Its fields are **inferred** from the first page of rows, and it is **read-only** until you give it mutation templates (see [Writing back from the grid](#writing-back-from-the-grid)).

```pascal
GraphQLQuery1.Connection := MondayConnection1;
GraphQLQuery1.Query.Text :=
  'query($limit:Int,$cursor:String){' +
  '  boards(ids:[1234567890]){ items_page(limit:$limit, cursor:$cursor){ cursor items{ id name state } } }' +
  '}';
GraphQLQuery1.ItemsPath  := 'boards[0].items_page.items';   // where the rows are
GraphQLQuery1.CursorPath := 'boards[0].items_page.cursor';  // next-page cursor (optional)
GraphQLQuery1.Open;
```

- **Paths** (`ItemsPath` is required unless you assign your own `ResponseExtractor`; `CursorPath` and `TotalCountPath` are optional) are relative to the response's `data` object: names separated by dots, with `[n]` array indexes. An object at `ItemsPath` becomes a single row.
- **Variables.** If the text uses `$limit` and/or `$cursor`, they are filled from `PageSize` and the paging cursor, so `FetchNextPage` works. `QueryVariables` is an optional JSON object with more variables (its entries win).
- **Fields** come from the keys of the rows on the first page: whole numbers become integer fields (`Largeint` when they do not fit 32 bits), other numbers float, booleans boolean, objects and arrays JSON text (memo), everything else - and mixed columns - Unicode text. Keys that only appear on later pages are not picked up.
- **No rows on the first page** means nothing can be inferred, so `Open` raises - unless the component has persistent fields, which are then used.
- There is no board schema, `Columns` or `FilterRules` - those belong to `TMondayDataSet`. Without mutation templates, rows cannot be edited, inserted or deleted.

#### Discovering the schema and generating a query

You do not have to write every query from scratch. `TGraphQLIntrospection` reads an API's schema (types, fields, arguments, the query and mutation roots) through the standard introspection query, and `TGraphQLQueryGenerator` turns a field selection into GraphQL text that is checked against that schema - and works out what `TGraphQLQuery` needs to run it. Neither has any UI types, so a tree view, a wizard or plain code can drive them.

```pascal
Schema := TGraphQLIntrospection.Create;
Schema.Load(GraphQLConnection1);                    // one request; the API must allow introspection

Root := TGraphQLSelectionNode.Create('continent');  // a field of the Query type
Root.Args.Values['code'] := '$code';                // $name = a GraphQL variable
Root.AddChild('name');
Root.AddChild('countries').AddChild('capital');

TGraphQLQueryGenerator.Generate(Schema, rkQuery, Root, Generated);
TGraphQLQueryGenerator.Apply(Generated, GraphQLQuery1);   // Query.Text, ItemsPath, ... all set
GraphQLQuery1.QueryVariables.Text := '{"code":"EU"}';
GraphQLQuery1.Open;
```

- The generated text declares the variables with the types the schema gives them (`query($code:ID!) { ... }`) and raises `EGraphQLError` for an unknown field or argument, a missing required argument, or sub-fields on a scalar.
- A composite field with no sub-fields gets the scalar fields of its type, so `Root := TGraphQLSelectionNode.Create('countries')` alone already produces a runnable query. Deprecated fields, composites and fields that need arguments are left out.
- `Apply` sets `ItemsPath` to the deepest list of objects on the selection's first path (`boards[0].items_page.items`, `posts.data`), suggests `CursorPath` and `TotalCountPath` when the selection has a `cursor` or `totalCount` field, and puts a `{"name":null}` skeleton for the variables into `QueryVariables`. `$limit` and `$cursor` are left to `TGraphQLQuery`.
- For mutations use `rkMutation`; `Generate` returns the document and you run it with `Execute`.
- Values in `Args` are GraphQL literals or `$variables`, inserted as written. Interfaces and unions (`... on Type`) are not covered yet.
- The Generic example's **Schema explorer** tab shows both classes behind a tree view: tick fields, type arguments, press Run. Ticking a field turns its required arguments into variables, and also ids, plus limit/cursor on a field that has a cursor (monday's items_page): TGraphQLQuery fills limit/cursor from PageSize and the cursor path, so the generated query pages as it is and you only supply ids in QueryVariables.
- **Design time:** with a `Connection` assigned, the `Query` property of `TGraphQLQuery` opens a query builder in the Object Inspector (the same tree as the explorer tab). Load the schema, tick fields, set the arguments, press **Use this query**: `Query`, `ItemsPath`, `CursorPath`, `TotalCountPath` and the variable skeleton are written into the component. **Edit as text...** (or no `Connection`) opens the ordinary text editor. The tree behind both is `TGraphQLSelectionTree` (`GraphQL.Core.SelectionTree`), a VCL-free model, so it is tested and reusable.

#### Writing back from the grid

Give the component mutation templates and ApplyUpdates writes grid edits back - the counterpart of `TFDUpdateSQL`. Set `CachedUpdates := True`, edit in the grid, then call `ApplyUpdates` (or the navigator's Apply Updates button).

```pascal
GraphQLQuery1.CachedUpdates := True;
GraphQLQuery1.QueryVariables.Text := '{"board":"1234567890"}';          // a constant every template can use
GraphQLQuery1.InsertMutation.Text :=
  'mutation($board:ID!,$name:String!){ create_item(board_id:$board, item_name:$name){ id } }';
GraphQLQuery1.UpdateMutation.Text :=
  'mutation($board:ID!,$id:ID!,$name:String!){ change_simple_column_value(board_id:$board, item_id:$id, column_id:"name", value:$name){ id } }';
GraphQLQuery1.DeleteMutation.Text :=
  'mutation($id:ID!){ delete_item(item_id:$id){ id } }';
GraphQLQuery1.MutationResults.Text := 'id=create_item.id';              // copy the new id into the row
```

- **Binding by name.** Every `$name` in a template is filled from the changed row: `$name` is the field's current value, `$old_name` its original value (`null` for a new row). For a deleted row every variable is the original value. A variable that is not a field can come from `QueryVariables`; anything else raises `EGraphQLError` naming the template and the variable, and nothing is sent.
- **Typed values.** Variables go out as real GraphQL variables - numbers, booleans, `null`, ISO dates, JSON for memo fields - never pasted into the text, so there is nothing to escape. All variables a template mentions are sent, changed or not.
- **Only what you template.** With no template the component stays read-only. With some, only those changes are allowed: an update-only component refuses `Append` and `Delete` (`UpdateOptions.EnableInsert` / `EnableUpdate` / `EnableDelete`), while loading, `FetchNextPage` and `Refresh` keep working.
- **Results.** `MutationResults` lines (`Field=path`) copy values from an insert or update response into the row - typically the server-assigned id - so later edits and deletes target the right item. The path is relative to the mutation response's `data`.
- **Errors.** One request per changed row, with the same semantics as `TMondayDataSet`: failures go through `OnUpdateError` (skip / retry / ignore / abort), a failed row stays pending, accepted rows are not sent again. If copying a result back into an accepted row fails, the row is still accepted (so it cannot be sent twice) and the error is raised after `ApplyUpdates` has finished the batch.

**Try it:** the example project's **TGraphQLQuery demo...** button opens an editable grid on a `TGraphQLQuery` with all three templates (`Examples\Monday\MondayRawQueryDemo.pas` - every property is set in one `Configure` procedure). Edit a name, add or delete a row, press **Apply updates**.

#### Running a mutation
`Execute` sends the `Query` text once and returns the response - the `TFDQuery.ExecSQL` counterpart. It does not open the dataset (it works on a closed or an open one) and raises `EGraphQLResponseError` if the response carries `errors[]`.

```pascal
GraphQLQuery1.Query.Text :=
  'mutation($board:ID!,$name:String!){ create_item(board_id:$board, item_name:$name){ id } }';

LVars := TJSONObject.Create;
try
  LVars.AddPair('board', '1234567890');
  LVars.AddPair('name', 'New task');
  LResponse := GraphQLQuery1.Execute(LVars);       // or Execute without arguments
  NewId := TGraphQLPathExtractor.ResolvePath(LResponse.Data, 'create_item.id').Value;
finally
  LVars.Free;                                      // you keep ownership of the variables
end;
```

Variables come from `QueryVariables`; the object you pass is merged on top and wins. Values travel as real GraphQL variables, so no quoting or escaping is needed. To see the change in a dataset, `Close` and `Open` (or `Refresh`) it afterwards.

The example project (`Examples\Monday\MondayDemo`) has two buttons that do exactly this on the monday board: **Add item (mutation)** runs `create_item` and **Rename current item** runs `change_simple_column_value`, both through a `TGraphQLQuery` placed next to the `TMondayConnection`. They reload the grid afterwards, and refuse to run while the grid has unapplied edits, because a reload would drop them. `Execute` deliberately hides `TFDDataSet.Execute` (FireDAC's batch execute, which does not apply here).

### Status colours in a grid

monday.com gives every status label (the `Status` and `Priority` columns are both of type status) a colour. The library exposes it without any UI types: `TMondayDataSet.TryGetStatusColor(FieldName, out Color)` returns the colour of the label in the current record (the cell being painted, when called from `OnDrawColumnCell`), or `TryGetStatusColor(FieldName, LabelText, out Color)` for a given label. `TMondayLabelColor` has `Fill` and `Border` as plain `$00RRGGBB` values, so a VCL or FMX grid can convert them to its own colour type. The lookup only reads what the schema has already fetched and never makes a request, so it is safe to call while painting; it returns `False` for non-status fields, unknown labels or before `Open`.

No special grid is needed. The Monday example fills the whole cell with the label's colour, like monday.com's own board view, with `Examples\Monday\GridStatusPainter.pas`, a VCL helper that does not belong to the packages:

```pascal
procedure TMondayDemoForm.DBGrid1DrawColumnCell(Sender: TObject; const Rect: TRect;
  DataCol: Integer; Column: TColumn; State: TGridDrawState);
begin
  if not TGridStatusPainter.TryDrawColumnCell(DBGrid1, MondayDataSet1, Rect, Column, State) then
    DBGrid1.DefaultDrawColumnCell(Rect, DataCol, Column, State);
end;
```

Set `DBGrid.DefaultDrawing := False`. A label that contains an emoji (such as `Critical` with a warning sign) keeps its colour glyph on the coloured cell: the painter hands the text to `TGridEmojiPainter.DrawTextWithEmoji` from `Vcl\`, which any custom cell painter can use. `TMondayBoardSchema.TryGetLabelColor(BoardId, ColumnId, Label, out Color)` is the same lookup one level down.

### Persistent fields at design time

Right-click `TMondayDataSet` → **Load fields from board** (needs a connected `Connection` and a `BoardId`), then open the Fields Editor and choose **Add all fields** (or just the ones you want). The persistent fields bind by name when the dataset opens, so you can set `DisplayLabel`, `DisplayFormat` or `Visible` on them and drop columns you do not need. Re-run the verb after the board's columns change.

**Text field sizes.** monday.com status and item name fields hold 255 characters, all other text columns 4000, and `TGraphQLQuery` infers text fields at 4000 (longer on the first page becomes a memo). Grid columns are not made wider than 255 characters. A value from the server that does not fit its field raises `EGraphQLError` naming the field, rather than being cut and later written back shortened. If a persistent field raises this, enlarge its `Size` or delete it and add it again.

**Field names and captions.** The field name is always the column id (`FieldByName('status')`, write-back and filters all use it). With `UseColumnTitles = True` (the default) each field's `DisplayLabel` — the grid header — is the column title, and the item name field uses the board's own title for its name column. Set `UseColumnTitles := False` to keep the raw ids as captions.

### Progress, refresh and `Open`

```pascal
procedure TForm1.FDSFetchProgress(Sender: TObject; AFetchedSoFar, ATotalItems: Integer);
begin
  Label1.Caption := Format('%d / %d', [AFetchedSoFar, ATotalItems]);   // ATotalItems = -1 when unknown
end;
```

`OnFetchProgress` fires after every page is loaded — the first page on `Open`, each `FetchNextPage`, and every page of an `AutoFetchAll` fetch. `ATotalItems` is `-1` when any `FilterRules` is active.

`Open`, `Active := True` and a streamed `Active = True` all behave identically and fetch the first page. `Refresh` reloads **in place**: current rows and any pending cached updates are discarded and the first page (all pages with `AutoFetchAll`) is fetched again. It works the same whether you call `FDS.Refresh` or a `TDBNavigator` Refresh button does. `Refresh` does not re-read the board's column schema or rebuild the fields; call `Close` then `Open` after changing `Columns`, or after a board's columns change.

### Loading in the background

```pascal
FDS.OpenAsync(HandleLoaded);   // procedure HandleLoaded(Sender: TObject; const AError: string)
```

`OpenAsync` fetches and loads on a background thread. Bound controls are detached while it runs and see the data when it is done. `HandleLoaded`, `OnAfterOpen` and `OnFetchProgress` are called on the main thread, so they may update the UI (a program without a message loop has to call `CheckSynchronize`). The standard `TDataSet` events such as `AfterOpen` or `AfterScroll` still run on the loading thread.

While `FDS.Loading` is `True` the dataset raises `EGraphQLError` on `Open`, `Close`, `Refresh`, `FetchNextPage`, `ApplyUpdates` and a change of `Connection`; do not edit or navigate it either. Freeing the dataset or its connection waits for the load to finish (at most the connection's `Timeout` per request).

### Emoji and Unicode in a grid

Text fields are Unicode (`ftWideString`), so emoji and non-Latin text survive intact in the dataset. `TDBGrid` draws text with GDI, which shows emoji as small monochrome glyphs. For colour emoji, `Vcl\GraphQL.Vcl.GridEmoji.pas` is a small VCL-only helper (Direct2D/DirectWrite, Windows 10+): set `DBGrid.DefaultDrawing := False` and call `TGridEmojiPainter.DrawColumnCell(...)` from `OnDrawColumnCell`. Cells without emoji use the grid's normal drawing. It lives in the example, not in the packages, so the dataset and connection code stay free of VCL/FMX specifics.

### Schema cache

Column definitions are cached per board. `SchemaMaxAgeMinutes` expires the cache:

```pascal
MondayConnection1.SchemaMaxAgeMinutes := 30;   // all datasets on this connection (0 = never expire, default)
FDS.SchemaMaxAgeMinutes := 5;                  // this dataset only (-1 = inherit from the connection, default)
```

The cache is checked each time the dataset is opened. `FDS.Schema.Invalidate(BoardId)` clears it manually.

## Writing Back (Cached Updates)

Edits accumulate locally; `ApplyUpdates` posts them to the monday.com API using `change_multiple_column_values`, `create_item`, or `delete_item` as appropriate.

```pascal
// Edit an existing item
FDS.Edit;
FDS.FieldByName('status').AsString := 'Done';
FDS.Post;

// Insert a new item
FDS.Append;
FDS.FieldByName('name').AsString := 'New task';
FDS.FieldByName('status').AsString := 'Working on it';
FDS.Post;

// Delete the current item
FDS.Delete;

// Commit all pending changes (0 = abort on first error)
FDS.ApplyUpdates(0);
```

`CachedUpdates` must be `True` for edits to be tracked and sent.

`ApplyUpdates` fires `OnUpdateError(Sender, Delta, MutationIndex, Error, Action)` for each failure. `Action` is a `TGraphQLUpdateErrorAction`:

| Action | Effect |
|---|---|
| `uaSkip` (default) | Continue with the next row; the failed row **stays pending** for the next `ApplyUpdates` |
| `uaIgnore` | Continue with the next row and drop the failed change |
| `uaRetry` | Send the same mutation again |
| `uaAbort` | Re-raise the error and stop |

`AMaxErrors` is the number of failures tolerated before `ApplyUpdates` raises: `0` stops at the first error, a negative value (what `TDBNavigator` passes by default) never stops. A `TDBNavigator` with `nbApplyUpdates` visible works too — its button calls this same `ApplyUpdates`.

Rows the server accepted are acknowledged individually, so after a partial failure only the failed rows remain pending and a second `ApplyUpdates` does not re-send the successful ones (which would duplicate inserts). `ApplyUpdates` returns the number of errors.

After an insert, the id returned by `create_item` is written back into the new row's `id` field, so the row can be edited or deleted afterwards.

All values placed into generated queries and mutations (item names, filter values, column ids, cursors, item ids, column values) are escaped as GraphQL string literals.

> Values are sent to `change_multiple_column_values` / `create_item` in the format each column type expects, chosen from the board schema: `text`/`name`/`numbers` as plain strings (numbers use a `.` decimal separator), `status` as `{"label":...}`, `date` as `{"date":"yyyy-mm-dd"}`, `checkbox` as `{"checked":"true"|"false"}`, `dropdown` as `{"labels":[...]}` (comma-separated field text), `long_text`, `rating` and `email`. Clearing a field sends an empty string (text/numbers) or `null` (all other types). Writing a column type that is not covered yet (for example `people`, `link`, `phone`, `timeline`) raises an `EGraphQLError` naming the column instead of sending a value monday.com would reject. Fields of those types are opened `ReadOnly`, so the grid refuses the edit up front (server data still loads into them).

## Examples

Open `Examples\Examples.groupproj` in the IDE (or build either project with MSBuild). The two examples are separate so you can see what needs monday.com and what does not.

| Project | Components | What it shows |
|---|---|---|
| `Examples\Generic\GenericDemo` | `TGraphQLConnection`, `TGraphQLQuery` | **No monday.com.** Tab 1 reads a public countries API with a query variable and a nested result path (read-only). Tab 2 is an editable grid on the GraphQLZero API with insert, update and delete mutation templates (the API is fake: mutations succeed, nothing is stored). Tab 3 is a **schema explorer** (`SchemaExplorerFrame.pas`): load any API's schema (there is one optional header box, e.g. `Authorization` with a token for APIs that need one - the value box is masked and nothing is saved), tick fields in a tree (arguments in a box beside it), watch the GraphQL text and the paths being generated, and run the query into a grid - or run a mutation. The paths are editable: clear `ItemsPath` to see the whole response on the *Full response* tab, or try another path (a path that matches nothing shows the response too, so you can find the right one). Needs internet access, no token. |
| `Examples\Monday\MondayDemo` | `TMondayConnection`, `TMondayDataSet`, `TGraphQLQuery` | The vendor layer on a real board: columns by id or title, filter rules, paging, status and priority cells in monday.com's label colours, cached updates with structured column values, plus `Execute` mutations and a second window with `TGraphQLQuery` write-back templates on the monday connection. **Open** loads the board with `OpenAsync`, so the window stays responsive meanwhile. Needs a monday.com token in `MONDAY_API_TOKEN` and the board to show in `MONDAY_BOARD_ID` (environment variables; nothing account-specific is stored in the forms). It expects a board with the default `project_status`, `date` and `priority_1` columns. |

`Vcl\GraphQL.Vcl.GridEmoji.pas` is a small VCL helper (it lives in `Vcl\`, outside the packages, like `GraphQL.Vcl.SchemaExplorer`) used by both (see [Emoji and Unicode in a grid](#emoji-and-unicode-in-a-grid)). Every demo sets its component properties in code, so each one reads top to bottom.
## Key Published Properties

### TMondayConnection

| Property | Type | Description |
|---|---|---|
| `ApiToken` | `string` | monday.com API v2 personal access token |
| `Connected` | `Boolean` | When set to `True`, fetches the accessible board list; setting `ApiToken` while connected drops the connection |
| `ApiVersion` | `string` | Value of the `API-Version` header (default `2026-10`) |
| `SchemaMaxAgeMinutes` | `Integer` | Default board-schema cache lifetime for datasets on this connection; `0` = never expire (default) |
| `Timeout` | `Integer` | HTTP timeout in milliseconds (default 30 000) |
| `Boards` | `TArray<TMondayBoardInfo>` | Read-only list of boards populated when `Connected := True`; each entry has `Id: Int64` and `Name: string` |
| `ComplexityBudgetUsed` | `Integer` | Complexity points consumed by the last call |

`TMondayConnection` automatically retries on HTTP 429 (1 s then 2 s back-off) before raising `EMondayRateLimitError`.

Any other HTTP status of 300 or higher raises `EGraphQLNetworkError`, unless the body carries a GraphQL `errors[]` array, which is reported as usual.

Setting `Connected := True` with no token is a silent no-op. Assigning a new `ApiToken` while connected automatically sets `Connected := False` and clears `Boards`; set `Connected := True` again to reconnect with the new token. Assigning an empty `ApiToken` stops the `Authorization` header from being sent.

> `Connected` is a published property, so a form saved with `Connected = True` calls the API every time it is created. Leave it `False` in the saved form if that is not what you want, and set it from code instead. Don't save API tokens into DFM files that are committed to source control — assign `ApiToken` from code (for example from an environment variable).

### TMondayDataSet

| Property | Type | Description |
|---|---|---|
| `Connection` | `TMondayConnection` | The connection component |
| `BoardId` | `Int64` | monday.com board ID — shows as a named dropdown in the Object Inspector when the connection is connected |
| `FilterRules` | `TMondayFilterRules` | Collection of column filter rules mapped to `query_params.rules`. Each item has `ColumnId`, `CompareValue` (comma-delimited for multi-value operators), and `Operator` (`foAnyOf`, `foNotAnyOf`, `foIsEmpty`, `foIsNotEmpty`, `foGreaterThan`, `foLowerThan`, `foContainsText`, `foNotContainsText`). Editable at design time (`ColumnId` offers a `Title (id)` dropdown; `CompareValue` offers the status labels when the column is a status column) and in code. |
| `AutoFetchAll` | `Boolean` | When `True`, `Open` (and `Refresh`) fetch all pages before returning |
| `PageSize` | `Integer` | Items requested per page (default 100) |
| `Columns` | `TStrings` | Column ids or titles to include; empty = all columns. `id` and `name` are always present. Unknown or ambiguous names raise `EGraphQLError` on `Open` |
| `UseColumnTitles` | `Boolean` | `True` (default): `DisplayLabel` of each field is the column title; `FieldName` is always the id |
| `SchemaMaxAgeMinutes` | `Integer` | Schema cache lifetime for this dataset; `-1` = inherit from the connection (default), `0` = never expire |
| `CachedUpdates` | `Boolean` | Must be `True` to track edits for `ApplyUpdates` |
| `OnFetchProgress` | event | `(Sender, AFetchedSoFar, ATotalItems)` — fired after every page is loaded |
| `OnUpdateError` | event | Fired for each failed mutation during `ApplyUpdates` |
| `Schema` | `TMondayBoardSchema` | Read-only access to the cached board schema. `GetColumnType(BoardId, ColumnId)` returns the column type string. `FindStatusIndex(BoardId, ColumnId, 'Label')` and `GetStatusLabels(BoardId, ColumnId)` expose the status label→index map for advanced use (e.g. building mutation values). Not needed for `FilterRules` — label text is resolved automatically. |
| `ResponseExtractor` | `IGraphQLResponseExtractor` | Inject a custom extractor (auto-created if nil) |
| `CurrentCursor` | `string` | Pagination cursor from the last fetched page (empty when done) |
| `TotalItemCount` | `Integer` | Public, read-only. Board item count; `-1` when unknown or when `FilterRules` is active |
| `FetchedCount` | `Integer` | Public, read-only. Items loaded so far |
| `LastQuery` | `string` | Public, read-only. The most recent query sent — handy for debugging |

Fields are populated dynamically from the board's column schema. Two fields are always present: `id` (key) and `name`. Additional fields correspond to the board's columns by their column ID.

### TGraphQLConnection

For any GraphQL API other than monday.com. Drop it on a form next to a `TGraphQLQuery`.

| Property | Type | Description |
|---|---|---|
| `Endpoint` | `string` | The API's GraphQL URL |
| `Headers` | `TStrings` | Request headers as `Name=Value` lines, e.g. `Authorization=Bearer <token>` |
| `Timeout` | `Integer` | Request timeout in milliseconds (default 30000) |
| `Transport` | `IGraphQLTransport` | Public. Replace the HTTP transport, e.g. with a mock in tests |
| `Execute(query, variables)` | method | Sends one query and returns an `IGraphQLResponse` |

### TGraphQLQuery

| Property | Type | Description |
|---|---|---|
| `Connection` | `TGraphQLConnection` | Any connection - `TGraphQLConnection` or `TMondayConnection` |
| `Query` | `TStrings` | The GraphQL text to send. `$limit` / `$cursor` in it are filled from `PageSize` and the paging cursor |
| `QueryVariables` | `TStrings` | Optional JSON object with extra variables; its entries win over `limit` / `cursor` |
| `ItemsPath` | `string` | Path to the row objects inside the response's `data`, e.g. `boards[0].items_page.items`. Required unless a `ResponseExtractor` is assigned |
| `CursorPath` | `string` | Optional path to the next-page cursor (empty or null = last page) |
| `TotalCountPath` | `string` | Optional path to the total item count (`TotalItemCount` is `-1` without it) |
| `PageSize` | `Integer` | Value of the `$limit` variable (default 100) |
| `ResponseExtractor` | `IGraphQLResponseExtractor` | Optional custom extractor; otherwise a path extractor is built from the three paths |
| `OnFetchProgress` | event | Fired after every page is loaded |
| `InsertMutation`, `UpdateMutation`, `DeleteMutation` | `TStrings` | Mutation templates for `ApplyUpdates`; `` / `` variables are bound from the changed row, other names from `QueryVariables`. See [Writing back from the grid](#writing-back-from-the-grid) |
| `MutationResults` | `TStrings` | `Field=path` lines copied from an insert/update response into the row (e.g. `id=create_item.id`) |
| `CachedUpdates` | `Boolean` | Must be `True` to track edits for `ApplyUpdates` |
| `Execute` / `Execute(AVariables)` | methods | Send `Query` once (for mutations) and return the `IGraphQLResponse`; see [Running a mutation](#running-a-mutation) |
| `CurrentCursor`, `TotalItemCount`, `FetchedCount`, `LastQuery`, `LastResponse` | public, read-only | Paging state, the last query text sent and the last response in full (`IGraphQLResponse`, `.Data` is the whole `data` object) - useful to find the right `ItemsPath`, also after an `Open` that failed because the path matched nothing |

Without mutation templates the component is read-only (`CanModify` is `False`) while `FetchNextPage` and `Refresh` still load rows. All FireDAC dataset features that read data (filters, indexes, master/detail) work as on any `TFDMemTable`.
## Error Hierarchy

```
EDatabaseError
  EGraphQLError
    EGraphQLNetworkError       — transport / HTTP failure
    EGraphQLResponseError      — HTTP 200 but errors[] present in body
      EMondayAPIError
        EMondayRateLimitError  — 429 exhausted after three retry attempts
```

Catch `EGraphQLError` to handle all GraphQL-layer errors without coupling to the monday.com vendor type. Existing `EDatabaseError` handlers keep working without modification.

## Architecture

```
Core\Source\
  GraphQL.Core.Transport    IGraphQLTransport — HTTP seam; inject TMockTransport in tests
  GraphQL.Core.Response     IGraphQLResponse  — ref-counted parsed response, owns TJSONObject
  GraphQL.Core.Connection   TGraphQLConnection — TComponent; Endpoint, Headers, Timeout; GraphQL string-literal helpers
  GraphQL.Core.DataSet      TGraphQLDataSet   — TFDMemTable subclass; pagination, CachedUpdates
  GraphQL.Core.Extractor    IGraphQLResponseExtractor — vendor JSON navigation contract
  GraphQL.Core.Query        TGraphQLQuery     — read-only dataset that runs GraphQL text (the TFDQuery counterpart)
  GraphQL.Core.Introspection TGraphQLIntrospection — reads an API's schema through the introspection query (types, fields, arguments)
  GraphQL.Core.SelectionTree TGraphQLSelectionTree — VCL-free model for a tick-the-fields tree (nodes, arguments, selection)
  GraphQL.Core.QueryGenerator TGraphQLQueryGenerator — field selection -> checked GraphQL text, plus the paths TGraphQLQuery needs
  GraphQL.Core.PathExtractor TGraphQLPathExtractor — extractor driven by dotted paths (ItemsPath/CursorPath/TotalCountPath); used for raw queries
  GraphQL.Core.TypeMapper   Global type-mapper registry (String→ftWideString, Int→ftInteger, …)
  GraphQL.Core.Delta        TGraphQLDelta — carries operation + field changes to BuildMutation
  GraphQL.Core.Errors       EGraphQLError / EGraphQLNetworkError / EGraphQLResponseError

Monday\Source\
  GraphQL.Monday.Connection  TMondayConnection — fixed endpoint, auth header, 429 retry, board discovery
  GraphQL.Monday.Schema      TMondayBoardSchema — per-board column schema with in-process cache
  GraphQL.Monday.Extractor   TMondayResponseExtractor — flattens items_page JSON to flat rows
  GraphQL.Monday.DataSet     TMondayDataSet — concrete dataset for monday.com boards
  GraphQL.Monday.TypeMapper  Locale-safe type mappers for monday column types (date, numbers, checkbox)
  GraphQL.Monday.Errors      EMondayAPIError / EMondayRateLimitError
```

### Extending to other GraphQL APIs

Implement `IGraphQLResponseExtractor` to navigate your API's response structure (or reuse `TGraphQLPathExtractor`, which locates rows, cursor and total count by path), subclass `TGraphQLConnection` for auth and retry logic, and subclass `TGraphQLDataSet` overriding `DefineFields`, `BuildQuery`, and `BuildMutation`. The Core layer has no monday.com knowledge.

Optional hooks on `TGraphQLDataSet`:
- `PrepareOpen` — runs before the dataset opens (for example to create a default extractor); call `inherited` last.
- `LoadInitialData` — loads the first page; extend it to fetch more.
- `DoMutationApplied(Delta, MutationIndex, Response)` — called after each successful mutation with the cursor on the affected row; use it to write server-generated values (such as a new id) back into the row.

Use `GraphQLStringLiteral` and `GraphQLIdLiteral` (in `GraphQL.Core.Connection`) for every value you interpolate into a hand-built query.

## Build and Test

```
# Build packages
msbuild "packages\RAD Studio 13.0\GraphQLClients4D.dproj"   /t:Build /p:Config=Debug;Platform=Win32
msbuild "packages\RAD Studio 13.0\GraphQLClients4D_D.dproj" /t:Build /p:Config=Debug;Platform=Win32

# Build and run all tests
msbuild "Core\Tests\GraphQL.Core.Tests.dproj"     /t:Build /p:Config=Debug;Platform=Win32
msbuild "Monday\Tests\GraphQL.Monday.Tests.dproj"  /t:Build /p:Config=Debug;Platform=Win32

"Core\Tests\GraphQL.Core.Tests.exe"
"Monday\Tests\GraphQL.Monday.Tests.exe"

# Run a single fixture
"Core\Tests\GraphQL.Core.Tests.exe" --filter TGraphQLDataSetTests

# Build, run both suites and refresh the badge in docs\badges
.\scripts\Update-TestBadge.ps1
```

All tests use `TMockTransport` or `TCapturingTransport`. No real HTTP calls are made in the test suite.
