unit DBXClientDataSet;

{
  TDBXClientDataSet
  -----------------
  Standalone replacement for Delphi 6 TSQLClientDataSet and TSimpleDataSet.

  Design goals:
  - Inherits directly from TCustomClientDataSet (hides CommandText,
    ProviderName, RemoteServer, ConnectionBroker from Object Inspector / DFM).
  - Exposes owned subcomponents Query (TSQLQuery) and Provider (TDataSetProvider)
    via SetSubComponent(True) so all native properties and events are accessible
    without splitting back into three separate components.
  - Provides AutoApplyUpdates, LastErrorMessage, and OnApplyError without
    permanently occupying external OnReconcileError or Provider.OnUpdateError.
  - Compatible with Delphi 2009+ using unqualified unit names (no XE2+ unit
    scope prefixes).

  License: MIT (clean-room implementation, independent of Borland/Embarcadero source).
}

interface

uses
  SysUtils, Classes, DB, DBClient, Provider, SqlExpr;

type
  TDBXApplyErrorEvent = procedure(Sender: TObject; E: EReconcileError;
    UpdateKind: TUpdateKind; var Action: TReconcileAction) of object;

  TDBXClientDataSet = class(TCustomClientDataSet)
  private
    FQuery: TSQLQuery;
    FProvider: TDataSetProvider;
    FAutoApplyUpdates: Boolean;
    FOnApplyError: TDBXApplyErrorEvent;
    FLastErrorMessage: string;
    FApplyingUpdates: Boolean;
    FSavedReconcileError: TReconcileErrorEvent;
    procedure InternalReconcileError(DataSet: TCustomClientDataSet;
      E: EReconcileError; UpdateKind: TUpdateKind;
      var Action: TReconcileAction);
    procedure DoAutoApply(const UndoOnError: Boolean);
  protected
    procedure DoBeforeOpen; override;
    procedure DoAfterPost; override;
    procedure DoAfterDelete; override;
    procedure DoApplyError(E: EReconcileError; UpdateKind: TUpdateKind;
      var Action: TReconcileAction); virtual;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function ApplyUpdates(MaxErrors: Integer): Integer; override;
    property LastErrorMessage: string read FLastErrorMessage;
  published
    { Owned subcomponents: full native access to Query and Provider }
    property Query: TSQLQuery read FQuery;
    property Provider: TDataSetProvider read FProvider;

    { Auto-apply and error reporting controls }
    property AutoApplyUpdates: Boolean read FAutoApplyUpdates
      write FAutoApplyUpdates default True;
    property OnApplyError: TDBXApplyErrorEvent read FOnApplyError
      write FOnApplyError;

    { Selected TCustomClientDataSet properties (D2009+ baseline).
      CommandText, ProviderName, RemoteServer and ConnectionBroker are
      intentionally NOT published here to avoid conflicting with Query.SQL. }
    property Active;
    property Aggregates;
    property AggregatesActive;
    property AutoCalcFields;
    property Constraints;
    property DisableStringTrim;
    property FetchOnDemand;
    property Filter;
    property Filtered;
    property FilterOptions;
    property IndexDefs;
    property IndexFieldNames;
    property IndexName;
    property MasterFields;
    property MasterSource;
    property ObjectView;
    property PacketRecords;
    property Params;
    property ReadOnly;
    property StoreDefs;

    { Standard TDataSet / TCustomClientDataSet events }
    property BeforeOpen;
    property AfterOpen;
    property BeforeClose;
    property AfterClose;
    property BeforeInsert;
    property AfterInsert;
    property BeforeEdit;
    property AfterEdit;
    property BeforePost;
    property AfterPost;
    property BeforeCancel;
    property AfterCancel;
    property BeforeDelete;
    property AfterDelete;
    property BeforeScroll;
    property AfterScroll;
    property BeforeRefresh;
    property AfterRefresh;
    property OnCalcFields;
    property OnDeleteError;
    property OnEditError;
    property OnFilterRecord;
    property OnNewRecord;
    property OnPostError;
    property OnReconcileError;
    property BeforeApplyUpdates;
    property AfterApplyUpdates;
    property BeforeGetRecords;
    property AfterGetRecords;
    property BeforeRowRequest;
    property AfterRowRequest;
    property BeforeExecute;
    property AfterExecute;
    property BeforeGetParams;
    property AfterGetParams;
  end;

implementation

{ TDBXClientDataSet }

constructor TDBXClientDataSet.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FAutoApplyUpdates := True;
  FApplyingUpdates := False;
  FLastErrorMessage := '';

  FQuery := TSQLQuery.Create(Self);
  FQuery.Name := 'Query';
  FQuery.SetSubComponent(True);

  FProvider := TDataSetProvider.Create(Self);
  FProvider.Name := 'Provider';
  FProvider.SetSubComponent(True);
  FProvider.Options := [poAllowCommandText, poUseQuoteChar];
  FProvider.DataSet := FQuery;

  SetProvider(FProvider);
end;

destructor TDBXClientDataSet.Destroy;
begin
  if Active then
    Close;
  SetProvider(nil);
  // FQuery and FProvider are owned by Self and freed by inherited Destroy.
  inherited Destroy;
end;

procedure TDBXClientDataSet.InternalReconcileError(
  DataSet: TCustomClientDataSet; E: EReconcileError; UpdateKind: TUpdateKind;
  var Action: TReconcileAction);
begin
  if E <> nil then
    FLastErrorMessage := E.Message;

  if Assigned(FSavedReconcileError) then
    FSavedReconcileError(DataSet, E, UpdateKind, Action);

  DoApplyError(E, UpdateKind, Action);
end;

procedure TDBXClientDataSet.DoApplyError(E: EReconcileError;
  UpdateKind: TUpdateKind; var Action: TReconcileAction);
begin
  if Assigned(FOnApplyError) then
    FOnApplyError(Self, E, UpdateKind, Action);
end;

function TDBXClientDataSet.ApplyUpdates(MaxErrors: Integer): Integer;
begin
  if FApplyingUpdates then
  begin
    Result := 0;
    Exit;
  end;

  FApplyingUpdates := True;
  FLastErrorMessage := '';
  FSavedReconcileError := OnReconcileError;
  try
    OnReconcileError := InternalReconcileError;
    try
      Result := inherited ApplyUpdates(MaxErrors);
    finally
      OnReconcileError := FSavedReconcileError;
      FSavedReconcileError := nil;
    end;
  finally
    FApplyingUpdates := False;
  end;
end;

procedure TDBXClientDataSet.DoBeforeOpen;
begin
  // TCustomClientDataSet.CloseCursor clears FAppServer when ProviderName is empty.
  // Re-attach the owned FProvider so Close -> Open works reliably.
  if (not HasAppServer) and Assigned(FProvider) then
    SetProvider(FProvider);
  if FQuery.GetMetadata and (FProvider.UpdateMode = upWhereAll) then
    FProvider.UpdateMode := upWhereKeyOnly;
  inherited DoBeforeOpen;
end;

procedure TDBXClientDataSet.DoAutoApply(const UndoOnError: Boolean);
var
  ErrMsg: string;
  ShouldRaise: Boolean;
begin
  if FAutoApplyUpdates and (not FApplyingUpdates) and (ChangeCount > 0) then
  begin
    if ApplyUpdates(0) > 0 then
    begin
      ErrMsg := FLastErrorMessage;
      ShouldRaise := (not Assigned(FOnApplyError)) and (not Assigned(OnReconcileError));
      if UndoOnError and (ChangeCount > 0) then
        UndoLastChange(True);
      if ShouldRaise then
        DatabaseError(ErrMsg, Self);
    end;
  end;
end;

procedure TDBXClientDataSet.DoAfterPost;
begin
  inherited DoAfterPost;
  DoAutoApply(False);
end;

procedure TDBXClientDataSet.DoAfterDelete;
begin
  inherited DoAfterDelete;
  DoAutoApply(True);
end;

end.
