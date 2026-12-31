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
  - Delphi XE (Win32, `dcc32` v22.0), Delphi 11 (Win32, `dcc32` v35.0) & Delphi 12 CE (Win32)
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
    // Post and Delete save to the database right away.
    // If Post fails, the row stays on screen with everything you typed so you
    // can fix the bad field and Post again (or call CancelUpdates to discard it).
    // If Delete fails, the deleted row comes back automatically.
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

## Integration Tests

See [tests/TEST_REPORT.md](tests/TEST_REPORT.md) for the DBX4ODBC integration test checklist, environment details, timestamp, and latest result (`8 PASSED, 0 FAILED`).

## Advanced: Batch Mode & Error Events

Most of the time, the default behavior is all you need:

- **Default (`AutoApplyUpdates = True`)**: Every `Post` or `Delete` goes straight to the database. If you don't attach `OnApplyError` or `OnReconcileError`, a failure raises `EDatabaseError` with the database message in `LastErrorMessage`.
  - **When `Post` (insert or edit) fails**: Everything you typed stays right there in the row (back in `dsBrowse`, with the unsaved change still pending). You don't have to retype the whole row — just `Edit` the bad field and `Post` again, or call `CancelUpdates` if you want to throw it away. **Heads up:** if you ignore the error and go edit a *different* row, the next `Post` will try to save that earlier failed row too.
  - **When `Delete` fails**: Since the deleted row already vanished from view, `TDBXClientDataSet` automatically brings it back (`UndoLastChange(True)`) so it doesn't silently disappear.
- **Batch / Cached Mode (`AutoApplyUpdates := False`)**: Turn this off when you want to make a bunch of changes in memory first and send them all at once later with `ApplyUpdates(0)` (for example, bulk imports or saving a multi-row document together). In this mode, `Post` and `Delete` only touch memory, nothing is rolled back automatically, and `ApplyUpdates(0)` returns how many rows failed.
- **Custom Error Handling (`OnApplyError` / `OnReconcileError`)**: If `try ... except on E: EDatabaseError` is enough for you, leave both events empty. If you want your own logging, custom dialogs, or to pick `raSkip` / `raCancel` / `raRetry`, attach **one** of them — it suppresses the exception and puts the error message in `LastErrorMessage`.
  - **Watch out if you attach both**: `OnReconcileError` runs **first**, then `OnApplyError` (**both fire** for the same error). Don't show a popup in both — if you really use both, split the roles (e.g. log in `OnReconcileError`, handle UI in `OnApplyError`).

> Note: If you want `Provider.UpdateMode := upWhereKeyOnly` without manually marking `pfInKey` on fields, set `CDS.Query.GetMetadata := True;` before calling `Open` (see the Metadata table above).

## License

MIT License. Independent implementation containing no Borland/Embarcadero source code.
