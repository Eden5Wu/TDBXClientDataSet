# Integration Test Report (DBX4ODBC)

- **Test Date**: `2026-12-27 23:40 +08:00`
- **Build Timestamp**: `2026-12-27 23:40:14` (`TDBXClientDataSetTests.exe`, `3,189,760` bytes)
- **Result**: **`8 PASSED, 0 FAILED`** (ExitCode: `0`)

## Environment

- **Compiler**: Delphi 12 CE (Win32)
- **DBX Driver**: `dbx4odbc 4.2612.2` (`DbxOpenOdbc`)
- **ODBC Driver**: `SQL Server Native Client 10.0`
- **Database**: `.\SQLEXPRESS` (`tempdb`, Windows Auth, `MARS_Connection=yes;`)
- **Component Defaults**: `Query.GetMetadata = False`, `Provider.Options = [poAllowCommandText, poUseQuoteChar]`, `AutoApplyUpdates = False`

## Test Checklist

- [x] Compile runtime unit (`DBXClientDataSet.pas`) and design-time package (`DBXClientDataSet_DT.dpk`)
- [x] 1. Component wiring & `SetSubComponent(True)` boundaries (including `Query.GetMetadata = False` default)
- [x] 2. Single-table CRUD (Insert / Edit / Delete + manual `ApplyUpdates`, `GetMetadata = True` & `upWhereKeyOnly`, no manual `pfInKey`)
- [x] 3. `AutoApplyUpdates` (`AfterPost` / `AfterDelete`)
- [x] 4. Unicode `NVARCHAR` round-trip (Traditional Chinese & Japanese)
- [x] 5. `FMTBCD` / `FLOAT` precision & update matching
- [x] 6. Composite primary key (`NVARCHAR` + `SQLTimeStamp`) Master-Detail (`MasterSource`, `MasterFields`, `IndexFieldNames`, `PacketRecords`)
- [x] 7. `ApplyUpdates` reconcile error reporting (`OnApplyError` + `LastErrorMessage`, both with and without external `OnReconcileError`)
- [x] 8. `GetMetadata = False` comparison (`upWhereKeyOnly` without manual `pfInKey` fails with `No key specified`; `upWhereAll` succeeds)
- [ ] Design-time round-trip: drop on DataModule, set `Query.SQLConnection` / `Query.SQL` / `Provider.UpdateMode`, save DFM, close & reopen, run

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
