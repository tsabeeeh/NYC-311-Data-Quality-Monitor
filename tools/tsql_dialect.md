# Dialect contract

`sql/` is T-SQL for SQL Server 2019+ and is the deployment target. To keep the
numbers in this repository reproducible on a machine without SQL Server,
`tools/run_sql.py` executes the same files on DuckDB after the rewrites below.

| T-SQL | DuckDB | Note |
|---|---|---|
| `[dbo].[table]` | `dbo.table` | brackets stripped |
| `GETDATE()` | `CURRENT_TIMESTAMP` | |
| `ISNULL(a,b)` | `COALESCE(a,b)` | |
| `LEN(x)` | `LENGTH(x)` | |
| `DATEPART(month,x)` | `date_part('month',x)` | |
| `DATEDIFF(day,a,b)` | `date_diff('day',a,b)` | |
| `DATEADD(day,n,x)` | `x + CAST(n AS INTEGER) * INTERVAL 1 DAY` | |
| `NVARCHAR(n)` | `VARCHAR` | length is not enforced |
| `DATETIME2` | `TIMESTAMP` | |
| `BIT` | `BOOLEAN` | |
| `CREATE OR ALTER VIEW` | `CREATE OR REPLACE VIEW` | |
| `WITH (NOLOCK)` | removed | |
| `OPTION (MAXRECURSION n)` | removed | |

Rules for writing the analysis SQL so both engines agree:

* no `TOP`, no `LIMIT`: use `ROW_NUMBER()` and filter on it
* no `IIF`: use `CASE`
* no `PERCENTILE_CONT`: medians use the portable ranked-row pattern in `sql/40_metric_layer.sql`
* no integer division (`/ 60.0`, never `/ 60`), because the two engines disagree
* `GROUPING SETS` instead of `ROLLUP`/`CUBE` (both engines support it)

Files under `sql/server/` are SQL Server only (database creation, `BULK INSERT`,
Agent jobs) and are not executed by the runner.
