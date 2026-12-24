# Automated data-quality monitor for a 311 extract

A public-data portfolio project: 22 data-quality checks run against every month of a year of
New York City 311 service requests, with thresholds, a pass/warn/fail scorecard, a trend and a
breach log.

**This is a portfolio project built on public data. It is not client work, and it does not
represent employment with the City of New York or any agency named in the data.**

![Data-quality scorecard](previews/01_dq_scorecard.png)

## The business problem

A data team can spend a month building a report and a morning discovering that the source started
writing closed timestamps before created timestamps in March. The number was wrong for six weeks
and nobody noticed, because nothing was watching the input.

This monitor watches the input. It answers three questions every month, before anyone opens a
dashboard:

1. Is the extract still shaped the way the reports assume?
2. Which specific defect got worse, by how much, and against what limit?
3. Who owns the fix?

## The data

| | |
|---|---|
| Source | NYC Open Data, **311 Service Requests from 2020 to Present** |
| Dataset id | `erm2-nwe9` |
| Endpoint | `https://data.cityofnewyork.us/resource/erm2-nwe9.csv` |
| Extract | `created_date` 2025-01-01 to 2025-12-31, twelve monthly pulls |
| Rows | **3,655,761** |
| Pulled | 24 December 2026 |

## The 22 checks

Each check has a dimension, a threshold expressed as the maximum acceptable defect rate in
percent, a severity, an owner role and a written rationale. The rationale matters as much as the
threshold: a check nobody can explain gets switched off in month three.

| ID | Dimension | Check | Limit | Severity |
|---|---|---|---|---|
| D-01 | completeness | Incident ZIP is populated | 2.0% | high |
| D-02 | completeness | Borough is populated and specific | 0.5% | high |
| D-03 | completeness | Problem detail (descriptor) is populated | 1.0% | medium |
| D-04 | completeness | Coordinates are populated | 3.0% | low |
| D-05 | completeness | Resolution text is populated | 3.0% | medium |
| D-06 | uniqueness | Request key is unique within the month | 0 | high |
| D-07 | uniqueness | No soft duplicates on type + address + created minute | 0.5% | medium |
| D-08 | validity | ZIP is five digits | 0.01% | medium |
| D-09 | validity | Coordinates fall inside the NYC bounding box | 0.1% | medium |
| D-10 | validity | Created timestamp is a real timestamp | 0.001% | high |
| D-11 | validity | Closed timestamp is not in the future | 0 | high |
| D-12 | consistency | Closed status always has a closed timestamp | 0.25% | high |
| D-13 | consistency | A closed timestamp only appears on a closed record | 0.15% | medium |
| D-14 | consistency | Closed timestamp is never earlier than created | 0.03% | high |
| D-15 | consistency | Council district is a number between 1 and 51 | 0.2% | low |
| D-16 | consistency | Agency code is a known agency | 0 | high |
| D-17 | timeliness | No closure takes longer than 365 days | 1.0% | low |
| D-18 | timeliness | Share of the month still open after 180 days | 15.0% | medium |
| D-19 | domain | No new problem codes against the January baseline | 0.5% | high |
| D-20 | domain | No new descriptor codes against the January baseline | 5.0% | medium |
| D-21 | volume | Monthly volume stays within 20% of the previous month | 20.0% | high |
| D-22 | consistency | Closed records carry resolution text | 3.0% | medium |

## What the year says

| Finding | Evidence |
|---|---|
| **The extract is broadly sound.** 19 to 21 of 22 checks pass every month, and the pass rate settles at 95% from May onward. | `output/dq_monthly_summary.csv` |
| **One check fails every single month: soft duplicates.** 5.2-5.7% of rows share the same problem type, the same address and the same created minute as another row - 17,369 rows in December alone. | D-07 |
| **A spring spike in status/timestamp disagreement.** Records marked closed with no closed timestamp more than doubled from 0.30% in January to 0.76% in April (2,070 records), then corrected itself. | D-12 |
| **Impossible closures are small but persistent.** 91-136 records a month are stamped closed before they were created, peaking at 0.05% in February. | D-14 |
| **Nothing else moves.** Every validity, domain and volume check passes all twelve months, including the volume-drift check despite the February dip. | `output/dq_scorecard.csv` |

## What the soft-duplicate result actually means

A 5.4% soft-duplicate rate is too high to be double submission by the same caller and too stable
to be noise, so the honest reading is that the rule is wrong, not the data. Same type, same
address and same minute is normal in a building with dozens of units: twelve heat complaints from
one block arrive as twelve records that are all legitimate.

The recommendation is therefore not "clean the data" but **replace the rule**: add a unit or
apartment field where the source has one, or move the duplicate test to a window that accounts
for address density. The check stays in the scorecard as FAIL until that decision is made, which
is the point of a monitor: it holds the open question in front of the owner instead of hiding it
inside a threshold that was quietly relaxed.

## Repository layout

```
sql/
  10_checks.sql        the 22 check definitions, the row-level flag view, the monthly metrics,
                       the pass/warn/fail result table, and the four published result sets
tools/
  build_local_db.py    download the extract, build the local DuckDB copy
  run_sql.py           execute sql/*.sql (T-SQL) against it
  tsql_dialect.md      exactly which T-SQL constructs are rewritten
  make_pack.py         render the previews from output/*.csv
output/
  dq_scorecard.csv     one row per check: months failed, months warned, average and worst rate
  dq_matrix.csv        check x month status, the data behind the heatmap
  dq_monthly_summary.csv  pass rate per month
  dq_breaches.csv      every non-PASS result with the record count behind it
  dq_top_defects.csv   December ranked by defect rate
previews/              the three images in this README
```

## How the thresholds were set

Thresholds are analyst-set, not published service standards, and the repository says so:

* **Structural checks are zero-tolerance** (D-06, D-11, D-16): a duplicated key or an unknown
  agency means a report is wrong, not that the data is imperfect.
* **Consistency checks get a small allowance** (D-12, D-13, D-14) because a live operational
  system will always have a few records mid-update at the moment of extraction.
* **Completeness checks are set from the observed baseline rounded up**, so a check fires when a
  field gets materially worse, not when it is merely imperfect. D-01 at 2% against an observed
  0.82% gives the source room to be human.
* **Volume drift uses a wide band (20%)** because a real 311 month can move a lot; the check is
  there to catch an extraction fault, not a busy month.

## How to run it

```bash
python3 tools/build_local_db.py     # ~1.8 GB download, twelve monthly extracts
python3 tools/run_sql.py            # runs sql/*.sql, writes output/*.csv
python3 tools/make_pack.py          # renders previews/*.png from output/*.csv
```

On SQL Server, `sql/10_checks.sql` runs as-is once `raw.service_requests` is loaded (see the
sibling project `p06-governed-kpi-311/sql/server/` for the database and `BULK INSERT` scripts).

`tools/tsql_dialect.md` lists every rewrite the runner applies so the same file executes on
DuckDB without a SQL Server instance.

## What I could not verify

* **Thresholds are judgement, not policy.** No published data-quality SLA exists for this dataset;
  the limits are argued in the table above and would be agreed with the data owner in a real
  engagement.
* **D-19 and D-20 use January as the baseline.** That is a choice, not a truth: a code introduced
  in January is invisible to the check. A rolling 12-month baseline would be stricter.
* **The soft-duplicate rule is known to be too naive** and is left failing on purpose rather than
  tuned until it passes.
* **Business-level accuracy is out of scope.** Every check here tests the shape and internal
  consistency of the extract. None of them can tell you whether a request was genuinely resolved.

## Skills this demonstrates

T-SQL, set-based profiling of a 3.6-million-row extract, window functions for duplicate detection,
threshold design, scorecard and breach reporting, and the discipline to report a failing check as
a real question instead of adjusting the limit.
