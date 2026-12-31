program TDBXClientDataSetTests;

{$APPTYPE CONSOLE}

uses
  SysUtils,
  Classes,
  Variants,
  DB,
  DBXCommon,
  SqlExpr,
  MidasLib,
  Provider,
  DBClient,
  FMTBcd,
  SqlTimSt,
  OdbcApi in '..\..\dbx4odbc\source\OdbcApi.pas',
  DbxOpenOdbcDialects in '..\..\dbx4odbc\source\DbxOpenOdbcDialects.pas',
  DbxOpenOdbcCore in '..\..\dbx4odbc\source\DbxOpenOdbcCore.pas',
  DbxOpenOdbcDriver in '..\..\dbx4odbc\source\DbxOpenOdbcDriver.pas',
  DBXClientDataSet in '..\src\DBXClientDataSet.pas';

type
  TTestTracker = class
  public
    ApplyErrorFired: Boolean;
    ApplyErrorMsg: string;
    ExternalReconcileFired: Boolean;
    ExternalReconcileMsg: string;
    procedure Reset;
    procedure HandleApplyError(Sender: TObject; E: EReconcileError;
      UpdateKind: TUpdateKind; var Action: TReconcileAction);
    procedure HandleExternalReconcile(DataSet: TCustomClientDataSet;
      E: EReconcileError; UpdateKind: TUpdateKind;
      var Action: TReconcileAction);
  end;

const
  TABLE_ITEM   = 'TDBXCDS_TEST_ITEM';
  TABLE_MASTER = 'TDBXCDS_TEST_MASTER';
  TABLE_DETAIL = 'TDBXCDS_TEST_DETAIL';

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure TTestTracker.Reset;
begin
  ApplyErrorFired := False;
  ApplyErrorMsg := '';
  ExternalReconcileFired := False;
  ExternalReconcileMsg := '';
end;

procedure TTestTracker.HandleApplyError(Sender: TObject; E: EReconcileError;
  UpdateKind: TUpdateKind; var Action: TReconcileAction);
begin
  ApplyErrorFired := True;
  if E <> nil then
    ApplyErrorMsg := E.Message;
  Action := raAbort;
end;

procedure TTestTracker.HandleExternalReconcile(DataSet: TCustomClientDataSet;
  E: EReconcileError; UpdateKind: TUpdateKind; var Action: TReconcileAction);
begin
  ExternalReconcileFired := True;
  if E <> nil then
    ExternalReconcileMsg := E.Message;
  Action := raAbort;
end;

procedure AssertTrue(const Cond: Boolean; const Msg: string);
begin
  if not Cond then
    raise Exception.Create('Assertion failed: ' + Msg);
end;

procedure RunTest(const Name: string; Proc: TProc);
begin
  try
    Proc;
    Inc(GPassed);
    Writeln('[PASS] ', Name);
  except
    on E: Exception do
    begin
      Inc(GFailed);
      Writeln('[FAIL] ', Name, ' -> ', E.ClassName, ': ', E.Message);
    end;
  end;
end;

function CreateConnection: TSQLConnection;
var
  ConnStr: string;
begin
  ConnStr := 'DRIVER={SQL Server Native Client 10.0};SERVER=.\SQLEXPRESS;DATABASE=tempdb;Trusted_Connection=yes;MARS_Connection=yes;';
  Result := TSQLConnection.Create(nil);
  Result.DriverName := sDbxOpenOdbcDriverName;
  Result.LoginPrompt := False;
  Result.LoadParamsOnConnect := False;
  Result.Params.Values[TDBXPropertyNames.DriverName] := sDbxOpenOdbcDriverName;
  Result.Params.Values[TDBXOpenOdbcProperties.StrConnectionString] := ConnStr;
  Result.Open;
end;

procedure ExecSQL(Conn: TSQLConnection; const SQL: string);
begin
  Conn.ExecuteDirect(SQL);
end;

procedure DropTestTables(Conn: TSQLConnection);
begin
  ExecSQL(Conn, 'IF OBJECT_ID(''dbo.' + TABLE_DETAIL + ''', ''U'') IS NOT NULL DROP TABLE dbo.' + TABLE_DETAIL);
  ExecSQL(Conn, 'IF OBJECT_ID(''dbo.' + TABLE_MASTER + ''', ''U'') IS NOT NULL DROP TABLE dbo.' + TABLE_MASTER);
  ExecSQL(Conn, 'IF OBJECT_ID(''dbo.' + TABLE_ITEM   + ''', ''U'') IS NOT NULL DROP TABLE dbo.' + TABLE_ITEM);
end;

procedure CreateTestTables(Conn: TSQLConnection);
begin
  DropTestTables(Conn);
  ExecSQL(Conn,
    'CREATE TABLE dbo.' + TABLE_ITEM + ' (' +
    '  ItemID INT NOT NULL PRIMARY KEY,' +
    '  ItemName NVARCHAR(100) NULL,' +
    '  UnitPrice DECIMAL(18,4) NULL,' +
    '  Weight FLOAT NULL' +
    ')');
  ExecSQL(Conn,
    'CREATE TABLE dbo.' + TABLE_MASTER + ' (' +
    '  Code NVARCHAR(20) NOT NULL,' +
    '  DocTime DATETIME NOT NULL,' +
    '  Title NVARCHAR(100) NULL,' +
    '  PRIMARY KEY (Code, DocTime)' +
    ')');
  ExecSQL(Conn,
    'CREATE TABLE dbo.' + TABLE_DETAIL + ' (' +
    '  Code NVARCHAR(20) NOT NULL,' +
    '  DocTime DATETIME NOT NULL,' +
    '  LineNum INT NOT NULL,' +
    '  Note NVARCHAR(100) NULL,' +
    '  PRIMARY KEY (Code, DocTime, LineNum)' +
    ')');
end;

function NewCDS(Conn: TSQLConnection; const SQLText: string): TDBXClientDataSet;
begin
  Result := TDBXClientDataSet.Create(nil);
  Result.Query.SQLConnection := Conn;
  Result.Query.SQL.Text := SQLText;
  Result.Query.GetMetadata := True;
  Result.Provider.UpdateMode := upWhereKeyOnly;
  Result.AutoApplyUpdates := False;
end;

procedure Test1_Wiring;
var
  CDS: TDBXClientDataSet;
begin
  CDS := TDBXClientDataSet.Create(nil);
  try
    AssertTrue(CDS.Query <> nil, 'Query subcomponent must exist');
    AssertTrue(CDS.Provider <> nil, 'Provider subcomponent must exist');
    AssertTrue(CDS.Query.Owner = CDS, 'Query.Owner must be CDS');
    AssertTrue(CDS.Provider.Owner = CDS, 'Provider.Owner must be CDS');
    AssertTrue(csSubComponent in CDS.Query.ComponentStyle, 'Query must be csSubComponent');
    AssertTrue(csSubComponent in CDS.Provider.ComponentStyle, 'Provider must be csSubComponent');
    AssertTrue(CDS.Provider.DataSet = CDS.Query, 'Provider.DataSet must point to Query');
    AssertTrue(poAllowCommandText in CDS.Provider.Options, 'poAllowCommandText default missing');
    AssertTrue(poUseQuoteChar in CDS.Provider.Options, 'poUseQuoteChar default missing');
    AssertTrue(not CDS.Query.GetMetadata, 'Query.GetMetadata must default to False');
    AssertTrue(CDS.AutoApplyUpdates, 'AutoApplyUpdates must default to True');
  finally
    CDS.Free;
  end;
end;

procedure Test2_SingleTableCRUD(Conn: TSQLConnection);
var
  CDS, VerifyCDS: TDBXClientDataSet;
  ErrCount: Integer;
begin
  ExecSQL(Conn, 'DELETE FROM dbo.' + TABLE_ITEM);
  CDS := NewCDS(Conn, 'SELECT ItemID, ItemName, UnitPrice, Weight FROM dbo.' + TABLE_ITEM + ' ORDER BY ItemID');
  try
    CDS.Open;
    CDS.Append;
    CDS.FieldByName('ItemID').AsInteger := 1;
    CDS.FieldByName('ItemName').AsString := 'Alpha';
    CDS.FieldByName('UnitPrice').AsFloat := 10.25;
    CDS.FieldByName('Weight').AsFloat := 1.5;
    CDS.Post;

    CDS.Append;
    CDS.FieldByName('ItemID').AsInteger := 2;
    CDS.FieldByName('ItemName').AsString := 'Beta';
    CDS.FieldByName('UnitPrice').AsFloat := 20.5;
    CDS.FieldByName('Weight').AsFloat := 2.75;
    CDS.Post;

    ErrCount := CDS.ApplyUpdates(0);
    AssertTrue(ErrCount = 0, Format('Insert ApplyUpdates failed (%d): %s', [ErrCount, CDS.LastErrorMessage]));

    CDS.First;
    CDS.Edit;
    CDS.FieldByName('ItemName').AsString := 'Alpha-Updated';
    CDS.Post;
    ErrCount := CDS.ApplyUpdates(0);
    AssertTrue(ErrCount = 0, Format('Update ApplyUpdates failed (%d): %s', [ErrCount, CDS.LastErrorMessage]));

    AssertTrue(CDS.Locate('ItemID', 2, []), 'Locate ItemID=2 failed');
    CDS.Delete;
    ErrCount := CDS.ApplyUpdates(0);
    AssertTrue(ErrCount = 0, Format('Delete ApplyUpdates failed (%d): %s', [ErrCount, CDS.LastErrorMessage]));
  finally
    CDS.Free;
  end;

  VerifyCDS := NewCDS(Conn, 'SELECT ItemID, ItemName FROM dbo.' + TABLE_ITEM + ' ORDER BY ItemID');
  try
    VerifyCDS.Open;
    AssertTrue(VerifyCDS.RecordCount = 1, Format('Expected 1 row after CRUD, got %d', [VerifyCDS.RecordCount]));
    AssertTrue(VerifyCDS.FieldByName('ItemID').AsInteger = 1, 'Expected ItemID=1');
    AssertTrue(VerifyCDS.FieldByName('ItemName').AsString = 'Alpha-Updated', 'Expected Alpha-Updated');
  finally
    VerifyCDS.Free;
  end;
end;

procedure Test3_AutoApplyUpdates(Conn: TSQLConnection);
var
  CDS, VerifyCDS: TDBXClientDataSet;
  RaisedOnError: Boolean;
begin
  ExecSQL(Conn, 'DELETE FROM dbo.' + TABLE_ITEM);
  CDS := NewCDS(Conn, 'SELECT ItemID, ItemName FROM dbo.' + TABLE_ITEM + ' ORDER BY ItemID');
  try
    CDS.AutoApplyUpdates := True;
    CDS.Open;
    CDS.Append;
    CDS.FieldByName('ItemID').AsInteger := 10;
    CDS.FieldByName('ItemName').AsString := 'AutoRow';
    CDS.Post;
    AssertTrue(CDS.LastErrorMessage = '', 'AutoApply insert error: ' + CDS.LastErrorMessage);

    VerifyCDS := NewCDS(Conn, 'SELECT ItemID, ItemName FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 10');
    try
      VerifyCDS.Open;
      AssertTrue(VerifyCDS.RecordCount = 1, 'AutoApply insert was not persisted');
      AssertTrue(VerifyCDS.FieldByName('ItemName').AsString = 'AutoRow', 'AutoApply insert value mismatch');
    finally
      VerifyCDS.Free;
    end;

    CDS.Edit;
    CDS.FieldByName('ItemName').AsString := 'AutoRow-Edited';
    CDS.Post;
    AssertTrue(CDS.LastErrorMessage = '', 'AutoApply update error: ' + CDS.LastErrorMessage);

    VerifyCDS := NewCDS(Conn, 'SELECT ItemName FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 10');
    try
      VerifyCDS.Open;
      AssertTrue(VerifyCDS.FieldByName('ItemName').AsString = 'AutoRow-Edited', 'AutoApply update not persisted');
    finally
      VerifyCDS.Free;
    end;

    // Without OnApplyError / OnReconcileError, AutoApply failure must raise EDatabaseError
    ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_ITEM + ' (ItemID, ItemName) VALUES (11, N''ServerDup-11'')');
    RaisedOnError := False;
    try
      CDS.Append;
      CDS.FieldByName('ItemID').AsInteger := 11;
      CDS.FieldByName('ItemName').AsString := 'ClientDup-11';
      CDS.Post;
    except
      on E: EDatabaseError do
      begin
        RaisedOnError := True;
        AssertTrue(E.Message <> '', 'Expected non-empty EDatabaseError message');
      end;
    end;
    AssertTrue(RaisedOnError, 'AutoApply duplicate insert without error handler must raise EDatabaseError');
    AssertTrue(CDS.LastErrorMessage <> '', 'LastErrorMessage must be populated on auto-apply error');
    // On failed auto-apply Post (Insert), stay in dsBrowse with Delta and entered values kept
    AssertTrue(CDS.State = dsBrowse, 'Failed AutoApply insert must return to dsBrowse');
    AssertTrue(CDS.ChangeCount = 1, 'Failed AutoApply insert must keep Delta (ChangeCount = 1)');
    AssertTrue(CDS.FieldByName('ItemID').AsInteger = 11, 'Failed AutoApply insert must preserve ItemID');
    AssertTrue(CDS.FieldByName('ItemName').AsString = 'ClientDup-11', 'Failed AutoApply insert must preserve ItemName');
    // Edit the pending insert in place and re-Post (merges into the same ukInsert Delta)
    CDS.Edit;
    CDS.FieldByName('ItemID').AsInteger := 12;
    CDS.Post;
    AssertTrue(CDS.State = dsBrowse, 'Corrected AutoApply insert must stay in dsBrowse');
    AssertTrue(CDS.ChangeCount = 0, 'Corrected AutoApply insert must have ChangeCount = 0');
    AssertTrue(CDS.LastErrorMessage = '', 'Corrected AutoApply insert error: ' + CDS.LastErrorMessage);

    // Failed Edit -> Post must stay in dsBrowse with Delta and edited values kept
    AssertTrue(CDS.Locate('ItemID', 10, []), 'Locate ItemID=10 failed before edit-dup test');
    RaisedOnError := False;
    try
      CDS.Edit;
      CDS.FieldByName('ItemID').AsInteger := 11;
      CDS.FieldByName('ItemName').AsString := 'EditedDup-11';
      CDS.Post;
    except
      on E: EDatabaseError do
        RaisedOnError := True;
    end;
    AssertTrue(RaisedOnError, 'AutoApply duplicate edit without error handler must raise EDatabaseError');
    AssertTrue(CDS.State = dsBrowse, 'Failed AutoApply edit must return to dsBrowse');
    AssertTrue(CDS.ChangeCount = 1, 'Failed AutoApply edit must keep Delta (ChangeCount = 1)');
    AssertTrue(CDS.FieldByName('ItemID').AsInteger = 11, 'Failed AutoApply edit must preserve edited ItemID');
    AssertTrue(CDS.FieldByName('ItemName').AsString = 'EditedDup-11', 'Failed AutoApply edit must preserve edited ItemName');
    CDS.CancelUpdates;
    AssertTrue(CDS.State = dsBrowse, 'CancelUpdates after failed edit must stay in dsBrowse');
    AssertTrue(CDS.ChangeCount = 0, 'CancelUpdates after failed edit must clear ChangeCount');
    AssertTrue(CDS.Locate('ItemID', 10, []), 'CancelUpdates must restore original ItemID=10');

    // Failed Delete (deleted on server concurrently) must UndoLastChange and keep the row visible
    ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_ITEM + ' (ItemID, ItemName) VALUES (13, N''DelConflict-13'')');
    CDS.Close;
    CDS.Open;
    AssertTrue(CDS.Locate('ItemID', 13, []), 'Locate ItemID=13 failed before delete-conflict test');
    ExecSQL(Conn, 'DELETE FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 13');
    RaisedOnError := False;
    try
      CDS.Delete;
    except
      on E: EDatabaseError do
        RaisedOnError := True;
    end;
    AssertTrue(RaisedOnError, 'AutoApply conflicting delete without error handler must raise EDatabaseError');
    AssertTrue(CDS.ChangeCount = 0, 'Failed AutoApply delete must undo last change (ChangeCount = 0)');
    AssertTrue(CDS.Locate('ItemID', 13, []), 'Failed AutoApply delete must restore row ItemID=13');

    CDS.Close;
    CDS.Open;
    AssertTrue(CDS.Locate('ItemID', 10, []), 'Locate ItemID=10 failed before delete');
    CDS.Delete;
    AssertTrue(CDS.LastErrorMessage = '', 'AutoApply delete error: ' + CDS.LastErrorMessage);

    VerifyCDS := NewCDS(Conn, 'SELECT ItemID FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 10');
    try
      VerifyCDS.Open;
      AssertTrue(VerifyCDS.RecordCount = 0, 'AutoApply delete not persisted');
    finally
      VerifyCDS.Free;
    end;
  finally
    CDS.Free;
  end;
end;

procedure Test4_UnicodeNVarchar(Conn: TSQLConnection);
const
  S_TW = '繁體中文測試-台灣新竹科學園區-產品A';
  S_JP = '日本語テスト-漢字ひらがなカタカナ';
var
  CDS, VerifyCDS: TDBXClientDataSet;
  ErrCount: Integer;
begin
  ExecSQL(Conn, 'DELETE FROM dbo.' + TABLE_ITEM);
  CDS := NewCDS(Conn, 'SELECT ItemID, ItemName FROM dbo.' + TABLE_ITEM + ' ORDER BY ItemID');
  try
    CDS.Open;
    CDS.Append;
    CDS.FieldByName('ItemID').AsInteger := 100;
    CDS.FieldByName('ItemName').AsString := S_TW;
    CDS.Post;

    CDS.Append;
    CDS.FieldByName('ItemID').AsInteger := 101;
    CDS.FieldByName('ItemName').AsString := S_JP;
    CDS.Post;

    ErrCount := CDS.ApplyUpdates(0);
    AssertTrue(ErrCount = 0, Format('Unicode ApplyUpdates failed (%d): %s', [ErrCount, CDS.LastErrorMessage]));
  finally
    CDS.Free;
  end;

  VerifyCDS := NewCDS(Conn, 'SELECT ItemID, ItemName FROM dbo.' + TABLE_ITEM + ' ORDER BY ItemID');
  try
    VerifyCDS.Open;
    AssertTrue(VerifyCDS.RecordCount = 2, 'Expected 2 unicode rows');
    AssertTrue(VerifyCDS.FieldByName('ItemName').AsString = S_TW,
      'TW mismatch: got [' + VerifyCDS.FieldByName('ItemName').AsString + ']');
    VerifyCDS.Next;
    AssertTrue(VerifyCDS.FieldByName('ItemName').AsString = S_JP,
      'JP mismatch: got [' + VerifyCDS.FieldByName('ItemName').AsString + ']');
  finally
    VerifyCDS.Free;
  end;
end;

procedure Test5_FmtBcdAndFloat(Conn: TSQLConnection);
var
  CDS, VerifyCDS: TDBXClientDataSet;
  ErrCount: Integer;
  FVal: Double;
  PVal: string;
begin
  ExecSQL(Conn, 'DELETE FROM dbo.' + TABLE_ITEM);
  CDS := NewCDS(Conn, 'SELECT ItemID, ItemName, UnitPrice, Weight FROM dbo.' + TABLE_ITEM + ' ORDER BY ItemID');
  try
    CDS.Open;
    CDS.Append;
    CDS.FieldByName('ItemID').AsInteger := 200;
    CDS.FieldByName('ItemName').AsString := 'Precision';
    CDS.FieldByName('UnitPrice').AsString := '123456.7891';
    CDS.FieldByName('Weight').AsFloat := 3.1415926;
    CDS.Post;
    ErrCount := CDS.ApplyUpdates(0);
    AssertTrue(ErrCount = 0, Format('Precision insert failed (%d): %s', [ErrCount, CDS.LastErrorMessage]));
  finally
    CDS.Free;
  end;

  VerifyCDS := NewCDS(Conn, 'SELECT ItemID, UnitPrice, Weight FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 200');
  try
    VerifyCDS.Open;
    PVal := VerifyCDS.FieldByName('UnitPrice').AsString;
    FVal := VerifyCDS.FieldByName('Weight').AsFloat;
    AssertTrue(Abs(StrToFloat(PVal) - 123456.7891) < 0.0001, 'UnitPrice mismatch: ' + PVal);
    AssertTrue(Abs(FVal - 3.1415926) < 0.00001, 'Weight mismatch: ' + FloatToStr(FVal));

    VerifyCDS.Edit;
    VerifyCDS.FieldByName('UnitPrice').AsString := '987654.3219';
    VerifyCDS.Post;
    ErrCount := VerifyCDS.ApplyUpdates(0);
    AssertTrue(ErrCount = 0, Format('Precision update failed (%d): %s', [ErrCount, VerifyCDS.LastErrorMessage]));
  finally
    VerifyCDS.Free;
  end;

  VerifyCDS := NewCDS(Conn, 'SELECT UnitPrice FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 200');
  try
    VerifyCDS.Open;
    PVal := VerifyCDS.FieldByName('UnitPrice').AsString;
    AssertTrue(Abs(StrToFloat(PVal) - 987654.3219) < 0.0001, 'Updated UnitPrice mismatch: ' + PVal);
  finally
    VerifyCDS.Free;
  end;
end;

procedure Test6_CompositeKeyMasterDetail(Conn: TSQLConnection);
var
  MasterCDS, DetailCDS, VerifyCDS: TDBXClientDataSet;
  MasterDS: TDataSource;
  ErrCount: Integer;
begin
  ExecSQL(Conn, 'DELETE FROM dbo.' + TABLE_DETAIL);
  ExecSQL(Conn, 'DELETE FROM dbo.' + TABLE_MASTER);

  // Seed two masters with same Code but different SQLTimeStamp (DATETIME)
  ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_MASTER + ' (Code, DocTime, Title) VALUES (N''ORD'', ''2026-01-15 08:30:00'', N''晨間訂單'')');
  ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_MASTER + ' (Code, DocTime, Title) VALUES (N''ORD'', ''2026-01-15 14:45:00'', N''午後訂單'')');

  ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_DETAIL + ' (Code, DocTime, LineNum, Note) VALUES (N''ORD'', ''2026-01-15 08:30:00'', 1, N''M1-L1'')');
  ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_DETAIL + ' (Code, DocTime, LineNum, Note) VALUES (N''ORD'', ''2026-01-15 08:30:00'', 2, N''M1-L2'')');
  ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_DETAIL + ' (Code, DocTime, LineNum, Note) VALUES (N''ORD'', ''2026-01-15 14:45:00'', 1, N''M2-L1'')');
  ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_DETAIL + ' (Code, DocTime, LineNum, Note) VALUES (N''ORD'', ''2026-01-15 14:45:00'', 2, N''M2-L2'')');

  MasterCDS := NewCDS(Conn, 'SELECT Code, DocTime, Title FROM dbo.' + TABLE_MASTER + ' ORDER BY Code, DocTime');
  DetailCDS := NewCDS(Conn, 'SELECT Code, DocTime, LineNum, Note FROM dbo.' + TABLE_DETAIL + ' ORDER BY Code, DocTime, LineNum');
  MasterDS := TDataSource.Create(nil);
  try
    MasterDS.DataSet := MasterCDS;
    MasterCDS.PacketRecords := -1;
    DetailCDS.PacketRecords := -1;
    DetailCDS.MasterSource := MasterDS;
    DetailCDS.IndexFieldNames := 'Code;DocTime';
    DetailCDS.MasterFields := 'Code;DocTime';

    MasterCDS.Open;
    DetailCDS.Open;

    AssertTrue(MasterCDS.RecordCount = 2, 'Expected 2 master rows');
    AssertTrue(DetailCDS.RecordCount = 2, Format('Expected 2 detail rows for master 1, got %d', [DetailCDS.RecordCount]));
    AssertTrue(DetailCDS.FieldByName('Note').AsString = 'M1-L1', 'Unexpected M1-L1 note: ' + DetailCDS.FieldByName('Note').AsString);

    MasterCDS.Next;
    AssertTrue(DetailCDS.RecordCount = 2, Format('Expected 2 detail rows for master 2, got %d', [DetailCDS.RecordCount]));
    AssertTrue(DetailCDS.FieldByName('Note').AsString = 'M2-L1', 'Unexpected M2-L1 note: ' + DetailCDS.FieldByName('Note').AsString);

    DetailCDS.Edit;
    DetailCDS.FieldByName('Note').AsString := 'M2-L1-Updated';
    DetailCDS.Post;
    ErrCount := DetailCDS.ApplyUpdates(0);
    AssertTrue(ErrCount = 0, Format('Detail ApplyUpdates failed (%d): %s', [ErrCount, DetailCDS.LastErrorMessage]));
  finally
    MasterDS.Free;
    DetailCDS.Free;
    MasterCDS.Free;
  end;

  VerifyCDS := NewCDS(Conn, 'SELECT Note FROM dbo.' + TABLE_DETAIL + ' WHERE Code = N''ORD'' AND DocTime = ''2026-01-15 14:45:00'' AND LineNum = 1');
  try
    VerifyCDS.Open;
    AssertTrue(VerifyCDS.FieldByName('Note').AsString = 'M2-L1-Updated', 'Detail update not persisted');
  finally
    VerifyCDS.Free;
  end;
end;

procedure Test7_ApplyUpdatesErrorReporting(Conn: TSQLConnection);
var
  CDS: TDBXClientDataSet;
  Tracker: TTestTracker;
  ErrCount: Integer;
begin
  ExecSQL(Conn, 'DELETE FROM dbo.' + TABLE_ITEM);

  Tracker := TTestTracker.Create;
  CDS := NewCDS(Conn, 'SELECT ItemID, ItemName FROM dbo.' + TABLE_ITEM + ' WHERE ItemID IN (998, 999)');
  try
    CDS.OnApplyError := Tracker.HandleApplyError;

    // 7a: without external OnReconcileError (concurrent insert on server after CDS.Open)
    Tracker.Reset;
    CDS.Open;
    ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_ITEM + ' (ItemID, ItemName) VALUES (999, N''ServerRow-999'')');
    CDS.Append;
    CDS.FieldByName('ItemID').AsInteger := 999;
    CDS.FieldByName('ItemName').AsString := 'Duplicate-7a';
    CDS.Post;
    ErrCount := CDS.ApplyUpdates(-1);
    AssertTrue(ErrCount > 0, '7a: Expected reconcile error count > 0');
    AssertTrue(Tracker.ApplyErrorFired, '7a: OnApplyError must fire');
    AssertTrue(CDS.LastErrorMessage <> '', '7a: LastErrorMessage must not be empty');
    AssertTrue(not Assigned(CDS.OnReconcileError), '7a: OnReconcileError must stay nil after ApplyUpdates');
    CDS.CancelUpdates;

    // 7b: with external OnReconcileError (concurrent insert on server)
    Tracker.Reset;
    CDS.OnReconcileError := Tracker.HandleExternalReconcile;
    ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_ITEM + ' (ItemID, ItemName) VALUES (998, N''ServerRow-998'')');
    CDS.Append;
    CDS.FieldByName('ItemID').AsInteger := 998;
    CDS.FieldByName('ItemName').AsString := 'Duplicate-7b';
    CDS.Post;
    ErrCount := CDS.ApplyUpdates(-1);
    AssertTrue(ErrCount > 0, '7b: Expected reconcile error count > 0');
    AssertTrue(Tracker.ExternalReconcileFired, '7b: External OnReconcileError must fire');
    AssertTrue(Tracker.ApplyErrorFired, '7b: OnApplyError must also fire');
    AssertTrue(CDS.LastErrorMessage <> '', '7b: LastErrorMessage must not be empty');
    AssertTrue(Assigned(CDS.OnReconcileError), '7b: External OnReconcileError must remain assigned');
    CDS.CancelUpdates;
  finally
    CDS.Free;
    Tracker.Free;
  end;
end;

procedure Test8_GetMetadataFalseVsTrue(Conn: TSQLConnection);
var
  CDS, VerifyCDS: TDBXClientDataSet;
  ErrCount: Integer;
begin
  ExecSQL(Conn, 'DELETE FROM dbo.' + TABLE_ITEM);
  ExecSQL(Conn, 'INSERT INTO dbo.' + TABLE_ITEM + ' (ItemID, ItemName) VALUES (500, N''MetaTest'')');

  // 8a: GetMetadata = False + upWhereKeyOnly (no manual pfInKey) -> should fail with No key specified
  CDS := NewCDS(Conn, 'SELECT ItemID, ItemName FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 500');
  try
    CDS.Query.GetMetadata := False;
    CDS.Provider.UpdateMode := upWhereKeyOnly;
    CDS.Open;
    CDS.Edit;
    CDS.FieldByName('ItemName').AsString := 'MetaFalse-KeyOnly';
    CDS.Post;
    ErrCount := CDS.ApplyUpdates(-1);
    AssertTrue(ErrCount > 0, '8a: Expected error when GetMetadata=False and upWhereKeyOnly');
    AssertTrue(Pos('No key specified', CDS.LastErrorMessage) > 0,
      '8a: Expected No key specified, got: ' + CDS.LastErrorMessage);
    CDS.CancelUpdates;
  finally
    CDS.Free;
  end;

  // 8b: GetMetadata = False + upWhereAll (default Provider mode) -> should succeed
  CDS := NewCDS(Conn, 'SELECT ItemID, ItemName FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 500');
  try
    CDS.Query.GetMetadata := False;
    CDS.Provider.UpdateMode := upWhereAll;
    CDS.Open;
    CDS.Edit;
    CDS.FieldByName('ItemName').AsString := 'MetaFalse-WhereAll';
    CDS.Post;
    ErrCount := CDS.ApplyUpdates(0);
    AssertTrue(ErrCount = 0, Format('8b: Expected upWhereAll to succeed (%d): %s', [ErrCount, CDS.LastErrorMessage]));
  finally
    CDS.Free;
  end;

  VerifyCDS := NewCDS(Conn, 'SELECT ItemName FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 500');
  try
    VerifyCDS.Open;
    AssertTrue(VerifyCDS.FieldByName('ItemName').AsString = 'MetaFalse-WhereAll',
      '8b: Persisted value mismatch: ' + VerifyCDS.FieldByName('ItemName').AsString);
  finally
    VerifyCDS.Free;
  end;

  // 8c: GetMetadata = True with default Provider.UpdateMode (upWhereAll) -> auto-switches to upWhereKeyOnly on Open
  CDS := TDBXClientDataSet.Create(nil);
  try
    CDS.Query.SQLConnection := Conn;
    CDS.Query.SQL.Text := 'SELECT ItemID, ItemName FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 500';
    CDS.Query.GetMetadata := True;
    AssertTrue(CDS.Provider.UpdateMode = upWhereAll, '8c: Provider.UpdateMode must start at upWhereAll');
    CDS.Open;
    AssertTrue(CDS.Provider.UpdateMode = upWhereKeyOnly, '8c: Open must auto-switch UpdateMode to upWhereKeyOnly when GetMetadata=True');
    CDS.Edit;
    CDS.FieldByName('ItemName').AsString := 'MetaTrue-AutoKeyOnly';
    CDS.Post;
  finally
    CDS.Free;
  end;

  VerifyCDS := NewCDS(Conn, 'SELECT ItemName FROM dbo.' + TABLE_ITEM + ' WHERE ItemID = 500');
  try
    VerifyCDS.Open;
    AssertTrue(VerifyCDS.FieldByName('ItemName').AsString = 'MetaTrue-AutoKeyOnly',
      '8c: Persisted value mismatch: ' + VerifyCDS.FieldByName('ItemName').AsString);
  finally
    VerifyCDS.Free;
  end;
end;

var
  Conn: TSQLConnection;
begin
  ReportMemoryLeaksOnShutdown := False;
  Writeln('=== TDBXClientDataSet DBX4ODBC Integration Tests ===');
  try
    RunTest('1. Component Wiring & SubComponent Boundaries', Test1_Wiring);

    Conn := CreateConnection;
    try
      Writeln('Connected to .\SQLEXPRESS (tempdb) via ', sDbxOpenOdbcDriverName);
      CreateTestTables(Conn);
      try
        RunTest('2. Single-table CRUD (Manual ApplyUpdates)', procedure begin Test2_SingleTableCRUD(Conn); end);
        RunTest('3. AutoApplyUpdates (AfterPost / AfterDelete)', procedure begin Test3_AutoApplyUpdates(Conn); end);
        RunTest('4. Unicode NVARCHAR Round-Trip (TW / JP)', procedure begin Test4_UnicodeNVarchar(Conn); end);
        RunTest('5. FMTBCD / FLOAT Precision & Update', procedure begin Test5_FmtBcdAndFloat(Conn); end);
        RunTest('6. Composite Key (NVARCHAR + SQLTimeStamp) Master-Detail', procedure begin Test6_CompositeKeyMasterDetail(Conn); end);
        RunTest('7. ApplyUpdates Reconcile Error Reporting', procedure begin Test7_ApplyUpdatesErrorReporting(Conn); end);
        RunTest('8. GetMetadata=False (upWhereKeyOnly fails / upWhereAll succeeds)', procedure begin Test8_GetMetadataFalseVsTrue(Conn); end);
      finally
        DropTestTables(Conn);
      end;
    finally
      Conn.Free;
    end;
  except
    on E: Exception do
    begin
      Inc(GFailed);
      Writeln('[FATAL] ', E.ClassName, ': ', E.Message);
    end;
  end;

  Writeln;
  Writeln(Format('=== Summary: %d PASSED, %d FAILED ===', [GPassed, GFailed]));
  if GFailed > 0 then
    ExitCode := 1
  else
    ExitCode := 0;
end.
