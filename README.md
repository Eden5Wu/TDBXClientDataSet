# TDBXClientDataSet

A lightweight, clean-room replacement for Delphi 6's deprecated `TSQLClientDataSet` and the overly restrictive `TSimpleDataSet`.

## Why TDBXClientDataSet?

| Aspect | `TSimpleDataSet` | `TDBXClientDataSet` |
| :--- | :--- | :--- |
| Base class | `TCustomClientDataSet` | `TCustomClientDataSet` |
| Internal query | `TInternalSQLDataSet` (limited) | `Query: TSQLQuery` (`SetSubComponent(True)`, `GetMetadata = False` by default) |
| Provider access | Hidden | `Provider: TDataSetProvider` (`SetSubComponent(True)`) |
| Default `Provider.Options` | Fixed internally | `[poAllowCommandText, poUseQuoteChar]` (editable) |
| `UpdateMode` / `ResolveToDataSet` | Not exposed | Exposed natively via `Provider.*` |
| `CommandText` conflict | N/A | Intentionally not published (use `Query.SQL`) |
| Auto apply updates | Manual | `AutoApplyUpdates` (`False` by default) |
| Reconcile error tracking | Manual `OnReconcileError` | `LastErrorMessage` + `OnApplyError` without overwriting external `OnReconcileError` or `Provider.OnUpdateError` |

## Compatibility

- **Target Delphi versions**: Delphi 2009 and above (unqualified unit names `SysUtils, Classes, DB, DBClient, Provider, SqlExpr` — no XE2+ dotted unit scope prefixes).
- **Verified environment**:
  - Delphi 12 CE (Win32)
  - `dbx4odbc 4.2612.2` (`DbxOpenOdbc`)
  - ODBC Driver: `SQL Server Native Client 10.0` (`.\SQLEXPRESS`, Windows Auth, `tempdb`)

## Project Structure

```text
TDBXClientDataSet/
├── src/
│   ├── DBXClientDataSet.pas      # Pure runtime unit (standalone, zero DesignIntf dependency)
│   └── DBXClientDataSetReg.pas   # Design-time registration (Tool Palette: dbExpress)
├── pkg/
│   └── DBXClientDataSet_DT.dpk   # Optional design-time package
├── tests/                        # Planned DBX4ODBC integration tests
├── .gitignore
├── LICENSE
└── README.md
```

## Usage (Runtime)

```delphi
uses
  DBXClientDataSet;

var
  CDS: TDBXClientDataSet;
begin
  CDS := TDBXClientDataSet.Create(Self);
  try
    CDS.Query.SQLConnection := SQLConnection1;
    CDS.Query.SQL.Text := 'SELECT ID, Name FROM Customers';
    CDS.Provider.UpdateMode := upWhereKeyOnly;
    CDS.AutoApplyUpdates := True;
    CDS.OnApplyError := HandleApplyError;
    CDS.Open;
  except
    CDS.Free;
    raise;
  end;
end;
```

## Metadata (`Query.GetMetadata`) & Driver Behavior

| Setting | Behavior | Recommended When |
| :--- | :--- | :--- |
| **`Query.GetMetadata = False`** *(component default)* | Matches native `TSQLQuery`. Skips reading primary key and index info, avoiding extra database queries and compatibility surprises. With `Provider.UpdateMode := upWhereAll` (default), updates work without `pfInKey`. With `upWhereKeyOnly` and no manual `pfInKey`, `ApplyUpdates` reports `Unable to find record. No key specified`. | Default safe choice for all drivers, wanting fewer extra database queries, or connecting to SQL Server ODBC without MARS enabled. |
| **`Query.GetMetadata = True`** | Automatically reads primary key and index info from the database so `Provider.UpdateMode := upWhereKeyOnly` and local primary key checks work **without manually setting `pfInKey`**. | Using `dbx4odbc` (or another DBX4 driver that supports metadata) and you want automatic primary key detection with `upWhereKeyOnly`. |

### Driver Notes
- **SQL Server ODBC (`SQL Server Native Client 10.0`)**: MARS is turned off by default. When `Query.GetMetadata = True`, add **`MARS_Connection=yes;`** to the ODBC connection string to avoid "connection is busy with results for another command" errors when fetching primary key info.
- **Untested drivers**: Embarcadero's official MSSQL/SNC driver (`dbxmss.dll`) and Devart DBX drivers were not installed in the test environment and have not been verified. If you hit metadata errors with those drivers, set `CDS.Query.GetMetadata := False` and use `upWhereAll` (or assign `pfInKey` manually).

## Integration Test Checklist (DBX4ODBC on VM)

- [x] Compile runtime unit (`DBXClientDataSet.pas`) and design-time package (`DBXClientDataSet_DT.dpk`)
- [ ] Design-time round-trip: drop on DataModule, set `Query.SQLConnection` / `Query.SQL` / `Provider.UpdateMode`, save DFM, close & reopen, run
- [x] Single-table CRUD (Insert / Edit / Delete + `ApplyUpdates` and `AutoApplyUpdates`) with `GetMetadata = True` & `upWhereKeyOnly` (no manual `pfInKey`)
- [x] Composite primary key (`NVARCHAR` + `SQLTimeStamp`) Master-Detail (`MasterSource`, `MasterFields`, `IndexFieldNames`, `PacketRecords`)
- [x] Unicode `NVARCHAR` round-trip (Traditional Chinese & Japanese)
- [x] `FMTBCD` / `FLOAT` precision & update matching
- [x] `ApplyUpdates` reconcile error triggers `OnApplyError` and sets `LastErrorMessage` (both with and without external `OnReconcileError`)
- [x] `GetMetadata = False` comparison (`upWhereKeyOnly` without manual `pfInKey` fails with `No key specified`; `upWhereAll` succeeds)

Last run: `8 PASSED, 0 FAILED` (ExitCode `0`).

## License

MIT License. Independent implementation containing no Borland/Embarcadero source code.
