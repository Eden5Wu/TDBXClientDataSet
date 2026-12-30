# TDBXClientDataSet

> **【TDBXClientDataSet 上架】**  
> ── TSimpleDataset 官方沒改好的怨念，終在 AI 時代做出理想中的元件
>
> D6 時代的 `TSQLClientDataSet` 的架構就是 DBX 三件套的合格版本。
>
> D7 卻立即宣告它 Deprecated，改推 `TSimpleDataset` ，並奠定其 Demo 的丑角定位，直到 DBX 走進棺材的那一刻，它都沒有扶正過。
>
> 進入 AI 時代，究竟能否做出 DBX 三件套合而為一的元件，AI 還是那句話：
>
> .  
> .  
> .  
> .  
> .  
> .  
>
> **我●可●以！**
>
> 於是又開源了這個早就該做出來，真正意義上的 `TSimpleDataset`，我命名為 `TDBXClientDataSet`。
>
> 讓 DBX 2-Tier 化, 做為最後的 End.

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
| Auto apply updates | Manual | `AutoApplyUpdates` (`True` by default; raises `EDatabaseError` on failure when neither `OnApplyError` nor `OnReconcileError` is assigned) |
| Reconcile error tracking | Manual `OnReconcileError` | `LastErrorMessage` + `OnApplyError` without overwriting external `OnReconcileError` or `Provider.OnUpdateError` |

## Compatibility

- **Target Delphi versions**: Delphi 2009 and above (unqualified unit names `SysUtils, Classes, DB, DBClient, Provider, SqlExpr` — no XE2+ dotted unit scope prefixes).
- **Verified environment**:
  - Delphi 11 (Win32, `dcc32` v35.0) & Delphi 12 CE (Win32)
  - `dbx4odbc v4.2612.3` (`DbxOpenOdbc`)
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
    CDS.Open;
    // Post / Delete write to the database immediately (ADO-like).
    // On failure, EDatabaseError is raised, ChangeCount stays 0, and your
    // cursor stays in dsInsert / dsEdit with your entered values intact
    // (or restores the deleted row). No error events required.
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
| **`Query.GetMetadata = True`** | Automatically reads primary key and index info from the database so `Provider.UpdateMode := upWhereKeyOnly` and local primary key checks work **without manually setting `pfInKey`**. On `Open`, if `Provider.UpdateMode` is still the default `upWhereAll`, it is automatically switched to `upWhereKeyOnly`. | Using `dbx4odbc v4.2612.3+`, `DBXMSSQL`, `DBXMSSQL9`, or `DevartSQLServerDirect` and you want automatic primary key detection with `upWhereKeyOnly`. |

> **Note:** The automatic switch to `upWhereKeyOnly` is one-way. If you later turn `Query.GetMetadata` back to `False` on the same component, switch `Provider.UpdateMode` back to `upWhereAll` yourself (otherwise, without manual `pfInKey`, updates will report `Unable to find record. No key specified`).

### Driver Notes
- **SQL Server ODBC (`SQL Server Native Client 10.0` / `11.0`, `ODBC Driver 11+`)**: Starting with **`dbx4odbc v4.2612.3`** (#36), `MARS_Connection=yes;` is enabled automatically when not explicitly specified. On earlier `dbx4odbc` versions (e.g. `4.2612.2`), add `MARS_Connection=yes;` manually to the ODBC connection string when `Query.GetMetadata = True` to avoid "connection is busy with results for another command" errors.
- **Verified drivers** (`.\SQLEXPRESS`, `tempdb`, Windows Auth, single & composite PK `GetMetadata` + `AutoApplyUpdates`):
  - `dbx4odbc v4.2612.3` (`DbxOpenOdbc`, `SQL Server Native Client 10.0`) — **PASS**.
  - Official Embarcadero `MSSQL` (`dbxmss.dll` / `sqlncli10.dll`, `sqlncli11.dll`) and `MSSQL9` (`dbxmss9.dll` / `sqlncli10.dll`) — **PASS** (no MARS option needed; console apps require `CoInitialize(nil)`).
  - `DevartSQLServerDirect` (`dbexpsda41.dll`) — **PASS**.

## Error Handling (`AutoApplyUpdates` / `OnReconcileError` / `OnApplyError`)

Whenever `ApplyUpdates` runs, `TDBXClientDataSet` records the error message in `LastErrorMessage`. What happens next depends on which events you assign:

| `OnReconcileError` | `OnApplyError` | With `AutoApplyUpdates = True` (default) | With `AutoApplyUpdates = False` (manual `ApplyUpdates`) |
| :--- | :--- | :--- | :--- |
| Not set | Not set | Raises `EDatabaseError` with `LastErrorMessage` right on `Post` / `Delete` | Does not raise; returns error count `> 0` and stores the message in `LastErrorMessage` |
| **Set** | Not set | Calls `OnReconcileError`; does **not** raise | Same; returns error count `> 0` |
| Not set | **Set** | Calls `OnApplyError`; does **not** raise | Same; returns error count `> 0` |
| **Set** | **Set** | Runs `OnReconcileError` **first**, then `OnApplyError` (**both fire**); does **not** raise | Same; returns error count `> 0` |

- **Normally, just pick one event.** If you attach **both**, both will run for every failed row—`OnReconcileError` runs first, and `OnApplyError` runs second with the chance to change `Action`.
- **Don't show a popup in both events**, or the user will get two dialogs for the same error. A common split (if you really want both) is logging in `OnReconcileError` and handling UI or retry policy in `OnApplyError`.
- **If you want fail-fast errors like ADO**, leave both events unset with `AutoApplyUpdates = True`.

## Integration Tests

See [tests/TEST_REPORT.md](tests/TEST_REPORT.md) for the DBX4ODBC integration test checklist, environment details, timestamp, and latest result (`8 PASSED, 0 FAILED`).

## Advanced: Batch Mode & Error Events

You only need this section if you want to step outside the default ADO-like behavior.

- **Default (`AutoApplyUpdates = True`)**: Every `Post` or `Delete` goes straight to the database. If the database rejects it, `TDBXClientDataSet` rolls back the failed change (`ChangeCount` stays `0`), keeps you in `dsInsert` / `dsEdit` with the values you typed (or restores the deleted row), and raises `EDatabaseError`. You don't need to hook any error events or worry about leftover failed changes piling up in memory.
- **Batch / Cached Mode (`AutoApplyUpdates := False`)**: Turn this off only when you intentionally want to make many edits/inserts/deletes in memory first and send them all at once later with `ApplyUpdates(0)` (for example, bulk imports or saving a multi-row document together). In this mode, `Post` / `Delete` only update memory, and rollback-on-error does not run.
- **`OnApplyError` / `OnReconcileError`**: Most 2-tier code doesn't need these — standard `try ... except on E: EDatabaseError` is enough. Hook them only if you want per-record error control (custom logging, custom prompts, or choosing `raSkip` / `raCancel` / `raRetry` in batch mode). Assigning `OnApplyError` does **not** overwrite an existing `OnReconcileError` handler.

> Note: If you want `Provider.UpdateMode := upWhereKeyOnly` without manually marking `pfInKey` on fields, set `CDS.Query.GetMetadata := True;` before calling `Open` (see the Metadata table above).

## License

MIT License. Independent implementation containing no Borland/Embarcadero source code.
