# Integration Test Report (DBX4ODBC)

- **Test Date**: `2026-12-28 08:23 +08:00`
- **Build Timestamp**: `2026-12-28 08:23:54` (`TDBXClientDataSetTests.exe`, `3,156,992` bytes)
- **Result**: **`8 PASSED, 0 FAILED`** (ExitCode: `0`)

## Environment

- **Compiler**: Delphi 11 (Win32, `dcc32` v35.0)
- **DBX Driver**: `dbxoodbc` (`D:\Source\[ComponentTest]\Database\OpenDbexpress\dbxoodbc\source`, `DbxOpenOdbc`)
- **ODBC Driver**: `SQL Server Native Client 10.0`
- **Database**: `.\SQLEXPRESS` (`tempdb`, Windows Auth, `MARS_Connection=yes;`)
- **Component Defaults**: `Query.GetMetadata = False`, `Provider.Options = [poAllowCommandText, poUseQuoteChar]`, `AutoApplyUpdates = True`

## Test Checklist

- [x] Compile runtime unit (`DBXClientDataSet.pas`) and design-time package (`DBXClientDataSet_DT.dpk`)
- [x] 1. Component wiring & `SetSubComponent(True)` boundaries (including `Query.GetMetadata = False` default)
- [x] 2. Single-table CRUD (Insert / Edit / Delete + manual `ApplyUpdates`, `GetMetadata = True` & `upWhereKeyOnly`, no manual `pfInKey`)
- [x] 3. `AutoApplyUpdates` (`AfterPost` / `AfterDelete`, including raising `EDatabaseError` when no `OnApplyError` / `OnReconcileError` handler is assigned)
- [x] 4. Unicode `NVARCHAR` round-trip (Traditional Chinese & Japanese)
- [x] 5. `FMTBCD` / `FLOAT` precision & update matching
- [x] 6. Composite primary key (`NVARCHAR` + `SQLTimeStamp`) Master-Detail (`MasterSource`, `MasterFields`, `IndexFieldNames`, `PacketRecords`)
- [x] 7. `ApplyUpdates` reconcile error reporting (`OnApplyError` + `LastErrorMessage`, both with and without external `OnReconcileError`)
- [x] 8. `GetMetadata = False` comparison (`upWhereKeyOnly` without manual `pfInKey` fails with `No key specified`; `upWhereAll` succeeds)
- [ ] Design-time round-trip: drop on DataModule, set `Query.SQLConnection` / `Query.SQL` / `Provider.UpdateMode`, save DFM, close & reopen, run

## Multi-Driver `GetMetadata` Verification (`2026-12-28`)

Tested against `.\SQLEXPRESS` (`tempdb`, Windows Auth, Delphi 11 Win32 `dcc32` v35.0) with `AutoApplyUpdates = True` (default) and no `OnApplyError` / `OnReconcileError` handler:

| Driver | `GetMetadata=True` Single PK (`pfInKey`) | `GetMetadata=True` Composite PK (`pfInKey`) | Duplicate PK Error | `GetMetadata=False` (`upWhereKeyOnly` / `upWhereAll`) | Result |
| :--- | :--- | :--- | :--- | :--- | :---: |
| `DBXMSSQL` (`dbxmss.dll` / `sqlncli10.dll`) | `ItemID` | `Code,DocTime` | `EDatabaseError: Key violation.` | `No key specified` / `OK` | **PASS** |
| `DBXMSSQL` (`dbxmss.dll` / `sqlncli11.dll`) | `ItemID` | `Code,DocTime` | `EDatabaseError: Key violation.` | `No key specified` / `OK` | **PASS** |
| `DBXMSSQL9` (`dbxmss9.dll` / `sqlncli10.dll`) | `ItemID` | `Code,DocTime` | `EDatabaseError: Key violation.` | `No key specified` / `OK` | **PASS** |
| `DevartSQLServerDirect` (`dbexpsda41.dll`) | `ItemID` | `Code,DocTime` | `EDatabaseError: Key violation.` | `No key specified` / `OK` | **PASS** |

> Note: Official `dbxmss.dll` / `dbxmss9.dll` required `CoInitialize(nil)` in the console test runner (VCL GUI apps already initialize COM).

## Raw Output

```text
=== TDBXClientDataSet DBX4ODBC Integration Tests ===
[PASS] 1. Component Wiring & SubComponent Boundaries
Connected to .\SQLEXPRESS (tempdb) via DbxOpenOdbc
[PASS] 2. Single-table CRUD (Manual ApplyUpdates)
[PASS] 3. AutoApplyUpdates (AfterPost / AfterDelete)
[PASS] 4. Unicode NVARCHAR Round-Trip (TW / JP)
[PASS] 5. FMTBCD / FLOAT Precision & Update
[PASS] 6. Composite Key (NVARCHAR + SQLTimeStamp) Master-Detail
[PASS] 7. ApplyUpdates Reconcile Error Reporting
[PASS] 8. GetMetadata=False (upWhereKeyOnly fails / upWhereAll succeeds)

=== Summary: 8 PASSED, 0 FAILED ===
ExitCode: 0
```
