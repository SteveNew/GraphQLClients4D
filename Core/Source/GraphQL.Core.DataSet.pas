{*
 * GraphQL.Core.DataSet
 *
 * Copyright (c) 2026 Steffen Nyeland/FixedByCode
 * Licensed under the MIT License — see LICENSE in the repository root.
 *
 * TGraphQLDataSet — TFDMemTable subclass with paginated Open, field mapping, and CachedUpdates support.
 *}

unit GraphQL.Core.DataSet;

interface

{$SCOPEDENUMS ON}

uses
  System.Classes, System.SysUtils, System.JSON, System.Variants,
  System.Generics.Collections,
  Data.DB,
  FireDAC.Comp.Client,
  FireDAC.Stan.Intf,
  GraphQL.Core.Connection,
  GraphQL.Core.Response,
  GraphQL.Core.Delta,
  GraphQL.Core.Extractor,
  GraphQL.Core.TypeMapper,
  GraphQL.Core.Errors;

type
  TGraphQLOpenEvent = procedure(Sender: TObject;
                                const AError: string) of object;

  TGraphQLUpdateErrorAction = (uaSkip, uaAbort, uaRetry, uaIgnore);

  TGraphQLUpdateErrorEvent = procedure(Sender: TObject;
                                       const ADelta: TGraphQLDelta;
                                       AMutationIndex: Integer;
                                       const AError: string;
                                       var AAction: TGraphQLUpdateErrorAction) of object;

  TGraphQLFetchProgressEvent = procedure(Sender: TObject;
                                          AFetchedSoFar: Integer;
                                          ATotalItems: Integer) of object;

  TGraphQLDataSet = class(TFDMemTable)
  private
    FResponseExtractor: IGraphQLResponseExtractor;
    FFieldGraphQLTypes: TDictionary<string, string>;
    FFieldLabels:       TDictionary<string, string>;   // field name -> DisplayLabel
    FKeyFieldNames:     TArray<string>;
    FCurrentCursor:     string;
    FTotalItemCount:    Integer;
    FFetchedCount:      Integer;
    FLastQuery:         string;
    FLastResponse:      IGraphQLResponse;
    FOnAfterOpen:       TGraphQLOpenEvent;
    FOnUpdateError:     TGraphQLUpdateErrorEvent;
    FOnFetchProgress:   TGraphQLFetchProgressEvent;
    FLoadThread:        TThread;            // non-nil from OpenAsync until its callbacks are delivered
    FLoadCallback:      TGraphQLOpenEvent;
    FLoadError:         string;
    FLoadWaits:         Integer;            // > 0 while the main thread waits for the load to end

    function  OnLoadThread: Boolean;
    procedure CheckNotLoading(const AAction: string);
    procedure WaitForLoad;
    procedure FinishLoad;                   // main thread, after OpenAsync
    procedure ConnectionClosing(Sender: TObject);
    procedure ReportProgress;

    // Hide inapplicable TFDMemTable published properties
    // (never used by design, so the "private symbol never used" hint is switched off)
    {$HINTS OFF}
    property FileName;
    property LocalSQL;
    property FetchOptions;
    property ResourceOptions;
    property FormatOptions;
    {$HINTS ON}

    procedure CheckReady;
    procedure ResetLoadState;
    procedure RebuildFieldDefs;
    procedure DoPopulatePage(AItems: TJSONArray);
    function  BuildDeltaRecord(ADeltaDS: TDataSet): TGraphQLDelta;
    procedure CheckConnection;

  protected
    FConnection: TGraphQLConnection;
    FPageSize:   Integer;

    // Assigns Connection and asks to be told when it is freed. Vendors override it to keep
    // their own per-connection objects in step.
    procedure SetConnection(AValue: TGraphQLConnection); virtual;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;

    procedure DefineFields; virtual;
    // Validates connection/extractor, resets paging state and rebuilds FieldDefs.
    // Vendors may override to prepare defaults (call inherited last).
    procedure PrepareOpen; virtual;
    // Fetches and loads the first page. Vendors may extend it (e.g. fetch all pages).
    procedure LoadInitialData; virtual;
    procedure OpenCursor(InfoQuery: Boolean); override;
    procedure DoBeforeOpen; override;
    procedure DoBeforeClose; override;
    procedure DoAfterOpen; override;
    procedure InternalRefresh; override;
    // TDBNavigator's Apply Updates button runs through IDataSetCommandSupport, which
    // TFDDataSet implements by calling its own (non-virtual) ApplyUpdates.
    procedure ExecuteCommand(const ACommand: string;
                             const AArgs: array of const); override;
    function  BuildQuery(const ACursor: string): string; virtual; abstract;
    // GraphQL variables sent with the page query (caller frees). nil = none.
    function  BuildVariables(const ACursor: string): TJSONObject; virtual;
    // Runs the query for one page (BuildQuery + BuildVariables), records it in LastQuery and
    // raises on errors[]. Subclasses may override, e.g. to reuse an already fetched page.
    function  ExecutePage(const ACursor: string): IGraphQLResponse; virtual;
    function  BuildMutation(const ADelta: TGraphQLDelta): TArray<string>; virtual; abstract;
    // What ApplyUpdates actually sends for a changed row (the cursor is on that row). The
    // default wraps the strings of BuildMutation, without variables. Override it to attach
    // GraphQL variables; the caller frees each request's Variables.
    function  BuildMutationRequests(const ADelta: TGraphQLDelta): TArray<TGraphQLMutationRequest>; virtual;
    // Called by ApplyUpdates after a mutation succeeds, while the cursor is on the
    // row it belongs to. Vendors override it to read server-generated values
    // (e.g. the new item id after an insert) out of AResponse and write them back.
    procedure DoMutationApplied(const ADelta: TGraphQLDelta;
                                AMutationIndex: Integer;
                                const AResponse: IGraphQLResponse); virtual;

    procedure AddGraphQLField(const AFieldName, AGraphQLType: string;
                               AFieldType: TFieldType;
                               ASize: Integer = 0;
                               AIsKey: Boolean = False;
                               const ADisplayLabel: string = '');
  public
    constructor Create(AOwner: TComponent); override;
    destructor  Destroy; override;
    // Waits for a running OpenAsync before anything is torn down
    procedure BeforeDestruction; override;

    // Fills FieldDefs from DefineFields without opening the dataset. Used at design
    // time so the Fields Editor can create persistent fields ("Add all fields").
    // Raises when the dataset is active or has no Connection.
    procedure LoadFieldDefs;
    // Opens on a background thread. Bound controls are detached while it loads, and AOnComplete,
    // OnAfterOpen and OnFetchProgress are called on the main thread (a program without a message
    // loop must call CheckSynchronize). The standard TDataSet events such as AfterOpen still run
    // on the loading thread. Until then the dataset refuses Open, Close, Refresh, FetchNextPage,
    // ApplyUpdates and a new Connection; freeing it, or its Connection, waits for the load.
    procedure OpenAsync(AOnComplete: TGraphQLOpenEvent = nil);
    procedure FetchNextPage;
    function  ApplyUpdates(AMaxErrors: Integer): Integer; reintroduce;

    property ResponseExtractor: IGraphQLResponseExtractor
      read FResponseExtractor write FResponseExtractor;
    property TotalItemCount:  Integer read FTotalItemCount;
    property FetchedCount:    Integer read FFetchedCount;
    property CurrentCursor:   string  read FCurrentCursor;
    // True from OpenAsync until its callbacks are delivered
    function  Loading: Boolean;
    property LastQuery:       string  read FLastQuery;
    // The most recent page response (or Execute response), whole - handy to see what the server
    // actually returned, e.g. to find the right ItemsPath. nil before the first request.
    property LastResponse:    IGraphQLResponse read FLastResponse;

  published
    property Connection:    TGraphQLConnection     read FConnection    write SetConnection;
    property PageSize:      Integer                read FPageSize      write FPageSize    default 100;
    property OnAfterOpen:   TGraphQLOpenEvent      read FOnAfterOpen   write FOnAfterOpen;
    property OnUpdateError: TGraphQLUpdateErrorEvent
      read FOnUpdateError write FOnUpdateError;
    property OnFetchProgress: TGraphQLFetchProgressEvent
      read FOnFetchProgress write FOnFetchProgress;
    // TFDMemTable properties that remain applicable:
    property CachedUpdates;
    property FilterOptions;
    property IndexDefs;
    property IndexName;
    property Filter;
    property Filtered;
    property MasterSource;
    property MasterFields;
  end;

implementation

uses
  FireDAC.DatS,          // TFDDatSRow — per-row AcceptChanges
  FireDAC.Comp.DataSet;  // TFDUpdateRecordTypes, TFDUpdateRecordType

{ TGraphQLDataSet }

constructor TGraphQLDataSet.Create(AOwner: TComponent);
begin
  inherited;
  FFieldGraphQLTypes := TDictionary<string, string>.Create;
  FFieldLabels       := TDictionary<string, string>.Create;
  FTotalItemCount    := -1;
  FPageSize          := 100;
end;

destructor TGraphQLDataSet.Destroy;
begin
  FFieldLabels.Free;
  FFieldGraphQLTypes.Free;
  inherited;
end;

procedure TGraphQLDataSet.SetConnection(AValue: TGraphQLConnection);
begin
  if AValue = FConnection then
    Exit;
  if (FLoadThread <> nil) and not FLoadThread.Finished then
    CheckNotLoading('change Connection');
  if FConnection <> nil then
    FConnection.RemoveFreeNotification(Self);
  FConnection := AValue;
  if FConnection <> nil then
    FConnection.FreeNotification(Self);
end;

procedure TGraphQLDataSet.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and (AComponent = FConnection) then
    SetConnection(nil);
end;

function TGraphQLDataSet.Loading: Boolean;
begin
  Result := FLoadThread <> nil;
end;

function TGraphQLDataSet.OnLoadThread: Boolean;
begin
  Result := (FLoadThread <> nil) and (TThread.CurrentThread.ThreadID = FLoadThread.ThreadID);
end;

// The loading thread owns the dataset until FinishLoad; only it may work on it
procedure TGraphQLDataSet.CheckNotLoading(const AAction: string);
begin
  if Loading and not OnLoadThread then
    raise EGraphQLError.CreateFmt('TGraphQLDataSet: cannot %s while OpenAsync is loading', [AAction]);
end;

procedure TGraphQLDataSet.DoBeforeOpen;
begin
  CheckNotLoading('open');
  inherited;
end;

procedure TGraphQLDataSet.DoBeforeClose;
begin
  CheckNotLoading('close');
  inherited;
end;

// TThread.WaitFor on the main thread also runs queued calls, FinishLoad among them; the counter
// makes that one do nothing, as the caller is not ready for callbacks.
procedure TGraphQLDataSet.WaitForLoad;
begin
  if (FLoadThread = nil) or OnLoadThread then
    Exit;
  Inc(FLoadWaits);
  try
    FLoadThread.WaitFor;
  finally
    Dec(FLoadWaits);
  end;
end;

procedure TGraphQLDataSet.BeforeDestruction;
begin
  if FLoadThread <> nil then
  begin
    Inc(FLoadWaits);   // stays up: a dataset that is going away calls nobody back
    WaitForLoad;
    if FConnection <> nil then
      FConnection.RemoveLoadWaiter(ConnectionClosing);
    FreeAndNil(FLoadThread);   // also drops what the thread still had queued
  end;
  inherited;
end;

// The connection is about to be destroyed: let the load finish while it is still whole
procedure TGraphQLDataSet.ConnectionClosing(Sender: TObject);
begin
  (Sender as TGraphQLConnection).RemoveLoadWaiter(ConnectionClosing);
  WaitForLoad;
  if FLoadThread <> nil then
    TThread.ForceQueue(FLoadThread, FinishLoad);   // deliver the callbacks after all
end;

procedure TGraphQLDataSet.FinishLoad;
var
  LThread:    TThread;
  LCallback:  TGraphQLOpenEvent;
  LAfterOpen: TGraphQLOpenEvent;
  LError:     string;
begin
  if (FLoadThread = nil) or (FLoadWaits > 0) then
    Exit;
  LThread     := FLoadThread;
  FLoadThread := nil;
  LThread.WaitFor;
  LThread.Free;
  if FConnection <> nil then
    FConnection.RemoveLoadWaiter(ConnectionClosing);

  LCallback  := FLoadCallback;
  LAfterOpen := FOnAfterOpen;
  LError     := FLoadError;
  EnableControls;   // bound controls see the result from here
  if Assigned(LCallback)  then LCallback(Self, LError);
  if Assigned(LAfterOpen) then LAfterOpen(Self, LError);
end;

procedure TGraphQLDataSet.ReportProgress;
var
  LFetched: Integer;
  LTotal:   Integer;
begin
  if not Assigned(FOnFetchProgress) then
    Exit;
  if not OnLoadThread then
  begin
    FOnFetchProgress(Self, FFetchedCount, FTotalItemCount);
    Exit;
  end;
  LFetched := FFetchedCount;
  LTotal   := FTotalItemCount;
  TThread.Queue(FLoadThread,
    procedure
    begin
      if (FLoadWaits = 0) and Assigned(FOnFetchProgress) then
        FOnFetchProgress(Self, LFetched, LTotal);
    end);
end;

procedure TGraphQLDataSet.CheckConnection;
begin
  if FConnection = nil then
    raise EGraphQLError.Create('TGraphQLDataSet: Connection is not assigned');
end;

procedure TGraphQLDataSet.AddGraphQLField(const AFieldName, AGraphQLType: string;
                                           AFieldType: TFieldType;
                                           ASize: Integer;
                                           AIsKey: Boolean;
                                           const ADisplayLabel: string);
var
  LDef: TFieldDef;
begin
  // Always update lookups before the FieldDef guard so re-open works correctly
  FFieldGraphQLTypes.AddOrSetValue(AFieldName, AGraphQLType);
  if ADisplayLabel <> '' then
    FFieldLabels.AddOrSetValue(AFieldName, ADisplayLabel);
  if AIsKey then
    FKeyFieldNames := FKeyFieldNames + [AFieldName];

  if FieldDefs.IndexOf(AFieldName) >= 0 then
    Exit;

  LDef          := FieldDefs.AddFieldDef;
  LDef.Name     := AFieldName;
  LDef.DataType := AFieldType;
  if ASize > 0 then
    LDef.Size := ASize;
  if AIsKey then
    LDef.Attributes := LDef.Attributes + [faRequired];
end;

procedure TGraphQLDataSet.DefineFields;
begin
  // Override to call AddGraphQLField for each column
end;

function TGraphQLDataSet.BuildMutationRequests(const ADelta: TGraphQLDelta): TArray<TGraphQLMutationRequest>;
var
  LMutations: TArray<string>;
  I:          Integer;
begin
  LMutations := BuildMutation(ADelta);
  SetLength(Result, Length(LMutations));
  for I := 0 to High(LMutations) do
  begin
    Result[I].Query     := LMutations[I];
    Result[I].Variables := nil;
  end;
end;

procedure TGraphQLDataSet.DoMutationApplied(const ADelta: TGraphQLDelta;
  AMutationIndex: Integer; const AResponse: IGraphQLResponse);
begin
  // Default: nothing to write back
end;

procedure TGraphQLDataSet.CheckReady;
begin
  if FConnection = nil then
    raise EGraphQLError.Create('TGraphQLDataSet: Connection is not assigned');
  if FResponseExtractor = nil then
    raise EGraphQLError.Create('TGraphQLDataSet: ResponseExtractor is not assigned');
end;

procedure TGraphQLDataSet.ResetLoadState;
begin
  FFetchedCount   := 0;
  FCurrentCursor  := '';
  FTotalItemCount := -1;
end;

// Rebuild field definitions from scratch so a reopen reflects the current
// schema / Columns, and reset key-field tracking so DefineFields starts clean.
procedure TGraphQLDataSet.RebuildFieldDefs;
begin
  FieldDefs.Clear;
  FFieldGraphQLTypes.Clear;
  FFieldLabels.Clear;
  SetLength(FKeyFieldNames, 0);
  DefineFields;
end;

procedure TGraphQLDataSet.PrepareOpen;
begin
  CheckReady;
  ResetLoadState;
  RebuildFieldDefs;

  if FieldDefs.Count = 0 then
    raise EGraphQLError.Create('TGraphQLDataSet.Open: No fields defined');
end;

procedure TGraphQLDataSet.LoadFieldDefs;
begin
  CheckNotLoading('load field definitions');
  if Active then
    raise EGraphQLError.Create('TGraphQLDataSet.LoadFieldDefs: close the dataset first');
  if FConnection = nil then
    raise EGraphQLError.Create('TGraphQLDataSet.LoadFieldDefs: Connection is not assigned');
  RebuildFieldDefs;
  if FieldDefs.Count = 0 then
    raise EGraphQLError.Create('TGraphQLDataSet.LoadFieldDefs: No fields defined');
end;

function TGraphQLDataSet.BuildVariables(const ACursor: string): TJSONObject;
begin
  Result := nil;
end;

function TGraphQLDataSet.ExecutePage(const ACursor: string): IGraphQLResponse;
var
  LVars: TJSONObject;
begin
  CheckConnection;
  FLastQuery := BuildQuery(ACursor);
  LVars := BuildVariables(ACursor);
  try
    Result := FConnection.Execute(FLastQuery, LVars);
  finally
    LVars.Free;
  end;
  FLastResponse := Result;   // kept even when it has errors[], for inspection
  if Result.HasErrors then
    raise EGraphQLResponseError.Create(Result.ErrorMessage);
end;

procedure TGraphQLDataSet.LoadInitialData;
var
  LResponse: IGraphQLResponse;
  LItems:    TJSONArray;
begin
  LResponse := ExecutePage('');

  FCurrentCursor  := FResponseExtractor.ExtractCursor(LResponse.Data);
  FTotalItemCount := FResponseExtractor.ExtractTotalCount(LResponse.Data);
  LItems          := FResponseExtractor.ExtractItems(LResponse.Data);
  try
    if LItems <> nil then
      DoPopulatePage(LItems);
  finally
    LItems.Free;
  end;

  First;
end;

// Open, Active := True, CreateDataSet and the form streaming of Active all end up
// here, so they behave identically (TDataSet.Open itself is not virtual).
procedure TGraphQLDataSet.OpenCursor(InfoQuery: Boolean);
begin
  if InfoQuery or (csDesigning in ComponentState) then
  begin
    inherited;
    Exit;
  end;

  PrepareOpen;
  try
    inherited;
  except
    on E: Exception do
      raise EGraphQLError.Create('TGraphQLDataSet.Open failed: ' + E.Message);
  end;
end;

procedure TGraphQLDataSet.DoAfterOpen;
var
  LKeyName: string;
  LKField:  TField;
  LLabel:   TPair<string, string>;
begin
  if not (csDesigning in ComponentState) then
  begin
    // Propagate key-field metadata to TField.ProviderFlags for BuildDeltaRecord
    for LKeyName in FKeyFieldNames do
    begin
      LKField := FindField(LKeyName);
      if LKField <> nil then
        LKField.ProviderFlags := LKField.ProviderFlags + [pfInKey];
    end;

    // Grid headers: FireDAC rebuilds FieldDefs when it opens, so labels are applied
    // to the TFields directly rather than through TFieldDef.DisplayName.
    // Large string fields would otherwise make grid columns thousands of characters wide
    for LKField in Fields do
      if (LKField.LifeCycle = lcAutomatic) and (LKField.DataType in [ftString, ftWideString]) and
         (LKField.DisplayWidth > 255) then
        LKField.DisplayWidth := 255;

    for LLabel in FFieldLabels do
    begin
      LKField := FindField(LLabel.Key);
      if LKField <> nil then
        LKField.DisplayLabel := LLabel.Value;
    end;

    LoadInitialData;
  end;
  inherited;
end;

// Refresh reloads from the server in place: rows and pending changes are
// discarded and the first page is fetched again. Running as InternalRefresh
// makes TDBNavigator's Refresh button and any TDataSet.Refresh call behave the
// same as calling Refresh on the component directly.
procedure TGraphQLDataSet.ExecuteCommand(const ACommand: string;
  const AArgs: array of const);
var
  LMaxErrors: Integer;
begin
  if SameText(ACommand, sApplyUpdatesDataSetCommand) then
  begin
    if Length(AArgs) = 1 then
      LMaxErrors := AArgs[0].VInteger
    else
      LMaxErrors := -1;
    ApplyUpdates(LMaxErrors);
  end
  else
    inherited;
end;

procedure TGraphQLDataSet.InternalRefresh;
begin
  CheckNotLoading('refresh');
  CheckReady;
  EmptyDataSet;
  ResetLoadState;
  LoadInitialData;
end;

procedure TGraphQLDataSet.DoPopulatePage(AItems: TJSONArray);
var
  LItem:        TJSONValue;
  LObj:         TJSONObject;
  LField:       TField;
  LMapper:      IGraphQLTypeMapper;
  LValue:       TJSONValue;
  LGraphQLType: string;
  LWasReadOnly: Boolean;
  LWasDSReadOnly: Boolean;
  LWasNoInsert:   Boolean;
  LText:          string;
begin
  DisableControls;
  // A read-only dataset (e.g. TGraphQLQuery) still has to accept rows from the server.
  LWasDSReadOnly := UpdateOptions.ReadOnly;
  if LWasDSReadOnly then
    UpdateOptions.ReadOnly := False;
  LWasNoInsert := not UpdateOptions.EnableInsert;   // e.g. a dataset that only allows updates
  if LWasNoInsert then
    UpdateOptions.EnableInsert := True;
  try
    for LItem in AItems do
    begin
      LObj := LItem as TJSONObject;
      Append;
      try
        for LField in Fields do
        begin
          LValue := LObj.GetValue(LField.FieldName);
          if (LValue = nil) or (LValue is TJSONNull) then
            Continue;   // a new row's fields start out Null

          if FFieldGraphQLTypes.TryGetValue(LField.FieldName, LGraphQLType) then
            LMapper := FindTypeMapper(LGraphQLType)
          else
            LMapper := nil;

          // Server data may fill read-only fields; only user edits are refused.
          LWasReadOnly := LField.ReadOnly;
          if LWasReadOnly then
            LField.ReadOnly := False;
          try
            // Nested data is kept as JSON text, with non-ASCII characters left readable
            if (LValue is TJSONObject) or (LValue is TJSONArray) then
              LText := LValue.ToJSON([TJSONAncestor.TJSONOutputOption.EncodeBelow32])
            else
              LText := LValue.Value;

            // A string field cuts what does not fit without saying so, and an edit of that row
            // would then write the shortened text back to the server
            if (LField.DataType in [ftString, ftWideString, ftFixedChar, ftFixedWideChar]) and
               (Length(LText) > LField.Size) then
              raise EGraphQLError.CreateFmt(
                'Field "%s" holds %d characters, but the value from the server has %d. ' +
                'Enlarge or remove the persistent field.',
                [LField.FieldName, LField.Size, Length(LText)]);

            if (LMapper <> nil) and not ((LValue is TJSONObject) or (LValue is TJSONArray)) then
              LField.Value := LMapper.JSONToVariant(LValue)
            else
              LField.AsString := LText;
          finally
            if LWasReadOnly then
              LField.ReadOnly := True;
          end;
        end;
        Post;
      except
        Cancel;
        raise;
      end;
      // Server data is not a user change: take the freshly loaded row out of the
      // CachedUpdates journal, leaving any pending user edits untouched.
      if CachedUpdates then
        GetRow.AcceptChanges;
    end;
    Inc(FFetchedCount, AItems.Count);
    ReportProgress;
  finally
    if LWasNoInsert then
      UpdateOptions.EnableInsert := False;
    if LWasDSReadOnly then
      UpdateOptions.ReadOnly := True;
    EnableControls;
  end;
end;

procedure TGraphQLDataSet.FetchNextPage;
var
  LResponse: IGraphQLResponse;
  LItems:    TJSONArray;
begin
  CheckNotLoading('fetch a page');
  if FCurrentCursor = '' then
    Exit;

  LResponse      := ExecutePage(FCurrentCursor);

  FCurrentCursor := FResponseExtractor.ExtractCursor(LResponse.Data);
  LItems         := FResponseExtractor.ExtractItems(LResponse.Data);
  try
    if LItems <> nil then
      DoPopulatePage(LItems);
  finally
    LItems.Free;
  end;
end;

procedure TGraphQLDataSet.OpenAsync(AOnComplete: TGraphQLOpenEvent);
begin
  if Loading then
    raise EGraphQLError.Create('TGraphQLDataSet: OpenAsync is already loading');

  FLoadCallback := AOnComplete;
  FLoadError    := '';
  DisableControls;   // the background thread must not reach any bound control
  FLoadThread := TThread.CreateAnonymousThread(procedure
    begin
      try
        Open;
      except
        on E: Exception do FLoadError := E.Message;
      end;
      TThread.Queue(TThread.CurrentThread, FinishLoad);
    end);
  FLoadThread.FreeOnTerminate := False;
  if FConnection <> nil then
    FConnection.AddLoadWaiter(ConnectionClosing);
  FLoadThread.Start;
end;
function TGraphQLDataSet.BuildDeltaRecord(ADeltaDS: TDataSet): TGraphQLDelta;
var
  LField:  TField;
  LChange: TGraphQLFieldChange;
begin
  case ADeltaDS.UpdateStatus of
    usInserted: Result.Operation := TGraphQLOperation.goInsert;
    usModified: Result.Operation := TGraphQLOperation.goUpdate;
    usDeleted:  Result.Operation := TGraphQLOperation.goDelete;
  else
    Result.Operation := TGraphQLOperation.goUpdate;
  end;

  SetLength(Result.KeyFields,    0);
  SetLength(Result.FieldChanges, 0);

  for LField in ADeltaDS.Fields do
  begin
    LChange.FieldName := LField.FieldName;
    LChange.OldValue  := LField.OldValue;
    LChange.NewValue  := LField.Value;

    if pfInKey in LField.ProviderFlags then
      Result.KeyFields := Result.KeyFields + [LChange]
    else if not VarSameValue(LField.Value, LField.OldValue) then
      Result.FieldChanges := Result.FieldChanges + [LChange];
  end;
end;

function TGraphQLDataSet.ApplyUpdates(AMaxErrors: Integer): Integer;
var
  LSavedFilter: TFDUpdateRecordTypes;
  LDelta:       TGraphQLDelta;
  LRequests:    TArray<TGraphQLMutationRequest>;
  I:            Integer;
  LResponse:    IGraphQLResponse;
  LErrorCount:  Integer;
  LAction:      TGraphQLUpdateErrorAction;
  LSucceeded:   Boolean;
  LRowDone:     Boolean;
  LDoneRows:    TList<TFDDatSRow>;
  LRow:         TFDDatSRow;
  LDeferred:    TObject;   // an exception from DoMutationApplied, raised once the rows are accepted
begin
  CheckNotLoading('apply updates');
  CheckConnection;
  LErrorCount  := 0;
  LDeferred    := nil;
  LSavedFilter := FilterChanges;
  LDoneRows    := TList<TFDDatSRow>.Create;
  DisableControls;
  try
    FilterChanges := [rtModified, rtInserted, rtDeleted];
    try
      First;
      while not EOF do
      begin
        LDelta     := BuildDeltaRecord(Self);
        LRequests  := BuildMutationRequests(LDelta);
        LRowDone   := True;

        try
          I := 0;
          while I <= High(LRequests) do
          begin
            LSucceeded := False;
            try
              FLastQuery := LRequests[I].Query;   // LastQuery is the most recent text sent
              LResponse := FConnection.Execute(LRequests[I].Query, LRequests[I].Variables);
              if LResponse.HasErrors then
                raise EGraphQLResponseError.Create(LResponse.ErrorMessage);
              LSucceeded := True;
            except
              on E: Exception do
              begin
                Inc(LErrorCount);
                LAction := TGraphQLUpdateErrorAction.uaSkip;
                if Assigned(FOnUpdateError) then
                  FOnUpdateError(Self, LDelta, I, E.Message, LAction);
                case LAction of
                  TGraphQLUpdateErrorAction.uaAbort: raise;
                  TGraphQLUpdateErrorAction.uaRetry: { retry: don't Inc(I) };
                  TGraphQLUpdateErrorAction.uaSkip:
                  begin
                    LRowDone := False;  // stays pending for the next ApplyUpdates
                    Inc(I);
                  end;
                  TGraphQLUpdateErrorAction.uaIgnore: Inc(I);
                end;
                // Like FireDAC: a negative AMaxErrors means "never stop on errors"
                if (AMaxErrors >= 0) and (LErrorCount > AMaxErrors) then
                  raise EGraphQLError.CreateFmt(
                    'ApplyUpdates exceeded MaxErrors (%d)', [AMaxErrors]);
              end;
            end;

            // Outside the try: a failure while handling the result must not
            // cause a mutation the server already accepted to be re-sent.
            if LSucceeded then
            begin
              try
                DoMutationApplied(LDelta, I, LResponse);
              except
                // The server already accepted this mutation. Finish the row and accept it, so the
                // next ApplyUpdates cannot send it a second time; the error is raised at the end.
                if LDeferred = nil then
                  LDeferred := AcquireExceptionObject;
              end;
              Inc(I);
            end;
          end;
        finally
          for I := 0 to High(LRequests) do
            LRequests[I].Variables.Free;
        end;

        if LRowDone then
          LDoneRows.Add(GetRow);

        Next;
      end;
    except
      LDeferred.Free;   // another error is already on its way out
      raise;
    end;
  finally
    FilterChanges := LSavedFilter;
    // Acknowledge only the rows the server accepted, so a partial failure does
    // not cause them to be re-sent (and inserts duplicated) on the next call.
    try
      if LDoneRows.Count > 0 then
      begin
        for LRow in LDoneRows do
          LRow.AcceptChanges;
        UpdateCursorPos;
        Resync([]);
      end;
    finally
      LDoneRows.Free;
      EnableControls;
    end;
  end;

  if LDeferred <> nil then
    raise LDeferred;   // the rows are accepted by now; surface the write-back problem
  Result := LErrorCount;
end;

end.
