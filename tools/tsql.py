"""Minimal, documented T-SQL -> DuckDB dialect layer used by tools/run_sql.py.

Every rule below is a deliberate, narrow rewrite. See tools/tsql_dialect.md.
"""
import re

RULES = [
    (r'\bGETDATE\(\)', 'CURRENT_TIMESTAMP'),
    (r'\bISNULL\(', 'COALESCE('),
    (r'\bLEN\(', 'LENGTH('),
    (r'\bDATEPART\(\s*(\w+)\s*,', r"date_part('\1',"),
    (r'\bDATEDIFF\(\s*(day|hour|minute|month|year|second)\s*,', r"date_diff('\1',"),
    (r'\bNVARCHAR\s*\(\s*\d+\s*\)', 'VARCHAR'),
    (r'\bDATETIME2\s*(\(\s*\d+\s*\))?', 'TIMESTAMP'),
    (r'\bBIT\b', 'BOOLEAN'),
    (r'\[([A-Za-z0-9_]+)\]', r'\1'),
    (r'\bCREATE\s+OR\s+ALTER\s+VIEW\b', 'CREATE OR REPLACE VIEW'),
    (r'\bWITH\s*\(NOLOCK\)', ''),
    (r'\bOPTION\s*\(\s*MAXRECURSION\s*\d+\s*\)', ''),
]


def translate(sql):
    s = sql
    for pat, rep in RULES:
        s = re.sub(pat, rep, s, flags=re.IGNORECASE)

    def _dateadd(m):
        return '(' + m.group(2).strip() + ' + CAST(' + m.group(1).strip() + ' AS INTEGER) * INTERVAL 1 DAY)'

    s = re.sub(r'\bDATEADD\(\s*day\s*,\s*([^,]+?)\s*,\s*([^)]+?)\)', _dateadd, s, flags=re.IGNORECASE)
    return s


def split_batches(sql):
    return [b.strip() for b in re.split(r'^\s*GO\s*$', sql, flags=re.MULTILINE | re.IGNORECASE) if b.strip()]


def split_statements(sql):
    """Split on ; and GO, but never inside a string literal or a comment."""
    out, buf = [], []
    i, n = 0, len(sql)
    in_str = in_line = in_block = False
    while i < n:
        ch = sql[i]
        nxt = sql[i + 1] if i + 1 < n else ''
        if in_line:
            buf.append(ch)
            if ch == '\n':
                in_line = False
        elif in_block:
            buf.append(ch)
            if ch == '*' and nxt == '/':
                buf.append(nxt); i += 1; in_block = False
        elif in_str:
            buf.append(ch)
            if ch == "'":
                if nxt == "'":
                    buf.append(nxt); i += 1
                else:
                    in_str = False
        else:
            if ch == '-' and nxt == '-':
                in_line = True; buf.append(ch)
            elif ch == '/' and nxt == '*':
                in_block = True; buf.append(ch)
            elif ch == "'":
                in_str = True; buf.append(ch)
            elif ch == ';':
                if ''.join(buf).strip():
                    out.append(''.join(buf).strip())
                buf = []
            else:
                buf.append(ch)
        i += 1
    if ''.join(buf).strip():
        out.append(''.join(buf).strip())
    result = []
    for stmt in out:
        parts = split_batches(stmt)
        result.extend(parts)
    return [s for s in result if s.strip()]
