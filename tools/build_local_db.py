#!/usr/bin/env python3
"""Build the local DuckDB copy of the extract that tools/run_sql.py executes against.

Downloads the twelve 2025 monthly extracts from the NYC Open Data Socrata
endpoint (or reuses files already in data/raw/) and loads them into
raw.service_requests as all-text columns, which mirrors the staging table in
sql/server/10_bulk_load.sql.

    python3 tools/build_local_db.py            # full year (~1.8 GB of CSV)
    python3 tools/build_local_db.py --months 1 2 3
"""
import argparse, os, subprocess
import duckdb

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(HERE, 'data', 'raw')
DB = os.path.join(HERE, 'build', 'portfolio.duckdb')
DATASET = 'https://data.cityofnewyork.us/resource/erm2-nwe9.csv'
COLUMNS = ('unique_key,created_date,closed_date,agency,agency_name,complaint_type,descriptor,'
           'status,borough,incident_zip,community_board,council_district,police_precinct,'
           'open_data_channel_type,resolution_description,location_type,latitude,longitude,'
           'street_name,city,facility_type,address_type,incident_address')
SCHEMAS = ['raw', 'stg', 'ref', 'dw', 'kpi', 'qa']


def fetch(month, year=2025):
    os.makedirs(RAW, exist_ok=True)
    path = os.path.join(RAW, '311_%d_%02d.csv' % (year, month))
    if os.path.exists(path) and os.path.getsize(path) > 1000000:
        return path
    nxt = '%d-%02d-01' % (year, month + 1) if month < 12 else '%d-01-01' % (year + 1)
    where = "created_date>='%d-%02d-01T00:00:00' and created_date<'%sT00:00:00'" % (year, month, nxt)
    cmd = ['curl', '-sL', '-m', '900', '-o', path, '-G', DATASET,
           '--data-urlencode', '$select=' + COLUMNS,
           '--data-urlencode', '$where=' + where,
           '--data-urlencode', '$limit=1000000']
    subprocess.run(cmd, check=True)
    return path


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--months', type=int, nargs='*', default=list(range(1, 13)))
    ap.add_argument('--db', default=DB)
    ap.add_argument('--raw-dir', default=RAW)
    args = ap.parse_args()
    globals()['RAW'] = args.raw_dir
    os.makedirs(os.path.dirname(args.db), exist_ok=True)
    files = [fetch(m) for m in args.months]
    if os.path.exists(args.db):
        os.remove(args.db)
    con = duckdb.connect(args.db)
    for s in SCHEMAS:
        con.execute('CREATE SCHEMA ' + s)
    con.execute('CREATE TABLE raw.service_requests AS '
                'SELECT * FROM read_csv(?, header=true, all_varchar=true, union_by_name=true)',
                [files])
    print('raw.service_requests rows:',
          con.execute('SELECT COUNT(*) FROM raw.service_requests').fetchone()[0])
    con.close()


if __name__ == '__main__':
    main()
