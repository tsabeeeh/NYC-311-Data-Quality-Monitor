#!/usr/bin/env python3
"""Execute this project's SQL against a local DuckDB build of the extract.

The SQL in sql/ is written for SQL Server 2019+ (T-SQL) and is the deployment
target. This runner applies a small, documented set of dialect substitutions
(tools/tsql_dialect.md) so the same files can be executed here without a SQL
Server instance.

Usage:
    python3 tools/build_local_db.py          # once: download + load the extract
    python3 tools/run_sql.py                 # run every sql/*.sql in order
    python3 tools/run_sql.py --only 40       # run files whose name starts with 40
"""
import argparse, glob, os, re, sys
import duckdb
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tsql import translate, split_statements

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DB = os.path.join(HERE, 'build', 'portfolio.duckdb')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--db', default=DB)
    ap.add_argument('--only', default=None)
    ap.add_argument('--sql-dir', default=os.path.join(HERE, 'sql'))
    args = ap.parse_args()
    con = duckdb.connect(args.db)
    outdir = os.path.join(HERE, 'output')
    os.makedirs(outdir, exist_ok=True)
    files = sorted(glob.glob(os.path.join(args.sql_dir, '*.sql')))
    if args.only:
        files = [f for f in files if os.path.basename(f).startswith(args.only)]
    for f in files:
        print('--- ' + os.path.basename(f))
        sql = translate(open(f, encoding='utf-8').read())
        for batch in split_statements(sql):
            m = re.search(r'--\s*@out\s+(\S+)', batch)
            stmt = re.sub(r'--\s*@out\s+\S+', '', batch).strip()
            if not stmt:
                continue
            cur = con.execute(stmt)
            if m and cur.description:
                target = os.path.join(outdir, m.group(1))
                cur.fetchdf().to_csv(target, index=False)
                print('    wrote output/' + m.group(1))
            elif cur.description:
                print('    rows:', len(cur.fetchall()))
    con.close()


if __name__ == '__main__':
    main()
