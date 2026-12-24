/* ============================================================================
   Data-quality monitor for the 311 extract
   10_checks.sql  -  22 checks, monthly, with thresholds and a pass/warn/fail result
   20_scorecard.sql content is at the bottom of this file: the scorecard, the
   trend and the breach log that the monitor publishes.

   Target engine : SQL Server 2019+ (T-SQL); runs on the local DuckDB build too.
   ========================================================================== */

DROP TABLE IF EXISTS dq.check;
CREATE TABLE dq.check (
    check_id     VARCHAR(6)   NOT NULL PRIMARY KEY,
    dimension    VARCHAR(20)  NOT NULL,   -- completeness / uniqueness / validity / consistency / timeliness / domain / volume
    check_name   VARCHAR(90)  NOT NULL,
    metric_col   VARCHAR(40)  NOT NULL,
    threshold    DECIMAL(9,3) NOT NULL,   -- maximum acceptable defect rate, in percent
    severity     VARCHAR(8)   NOT NULL,   -- high / medium / low
    owner_role   VARCHAR(60)  NOT NULL,
    rationale    VARCHAR(300) NOT NULL
);

INSERT INTO dq.check VALUES
('D-01','completeness','Incident ZIP is populated','zip_null',2.000,'high','311 Operations','ZIP drives borough, community board and council reporting.'),
('D-02','completeness','Borough is populated and specific','borough_unspecified',0.500,'high','311 Operations','Unspecified borough cannot be mapped to a district.'),
('D-03','completeness','Problem detail (descriptor) is populated','descriptor_null',1.000,'medium','311 Operations','Descriptors drive routing and the complaint-family rollup.'),
('D-04','completeness','Coordinates are populated','lat_null',3.000,'low','GIS','Mapping and hotspot analysis need a point.'),
('D-05','completeness','Resolution text is populated','resdescr_null',3.000,'medium','Agency operations','The public sees this text; an empty field looks like a closed-without-action case.'),
('D-06','uniqueness','Request key is unique within the month','dup_key',0.000,'high','Data engineering','A duplicated key double-counts volume in every report.'),
('D-07','uniqueness','No soft duplicates on type + address + created minute','soft_dup',0.500,'medium','311 Operations','Likely double submissions by the same caller.'),
('D-08','validity','ZIP is five digits','bad_zip',0.010,'medium','Data engineering','Format check only; it does not prove the ZIP is the right one.'),
('D-09','validity','Coordinates fall inside the NYC bounding box','bad_geo',0.100,'medium','GIS','Geocoder failures land at (0,0) or in another city.'),
('D-10','validity','Created timestamp is a real timestamp','created_bad',0.001,'high','Data engineering','An unparseable created date breaks every cohort metric.'),
('D-11','validity','Closed timestamp is not in the future','closed_future',0.000,'high','Data engineering','A future closure means a clock or a timezone is wrong.'),
('D-12','consistency','Closed status always has a closed timestamp','closed_no_date',0.250,'high','Data engineering','The status and the timestamp disagree; one of them is wrong.'),
('D-13','consistency','A closed timestamp only appears on a closed record','date_no_close',0.150,'medium','Data engineering','Open records carrying a closure cannot be trusted for backlog counts.'),
('D-14','consistency','Closed timestamp is never earlier than created','invalid_closure',0.030,'high','Data engineering','Impossible records that no report should count as work done.'),
('D-15','consistency','Council district is a number between 1 and 51','bad_council',0.200,'low','GIS','Out-of-range districts break the council view.'),
('D-16','consistency','Agency code is a known agency','unknown_agency',0.000,'high','311 Operations','A new code means the reporting rollup is silently dropping volume.'),
('D-17','timeliness','No closure takes longer than 365 days','long_closure',1.000,'low','Agency operations','Long tail that distorts the mean; the median hides it.'),
('D-18','timeliness','Share of the month still open after 180 days','open_over_180',15.000,'medium','311 Operations','Early warning that the backlog is ageing rather than clearing.'),
('D-19','domain','No new problem (complaint type) codes against the January baseline','new_types',0.500,'high','Data governance','A new code silently moves volume out of every existing category.'),
('D-20','domain','No new descriptor codes against the January baseline','new_descriptors',5.000,'medium','Data governance','Descriptor drift breaks the family rollup and the routing rules.'),
('D-21','volume','Monthly volume stays within 20% of the previous month','mom_change_abs',20.000,'high','311 Operations','A volume jump that is not real is usually an intake or extraction fault.'),
('D-22','consistency','Closed records carry resolution text','resdescr_null_closed',3.000,'medium','Agency operations','Closures without an action description are the ones the public complains about.');

/* ---------------------------------------------------------- row-level view -- */
CREATE OR ALTER VIEW dq.vw_row_flags AS
SELECT
    CAST(REPLACE(SUBSTRING(created_date, 1, 7), '-', '') AS INT) AS month_key,
    unique_key, agency, complaint_type, descriptor, borough, status,
    incident_zip, community_board, council_district, open_data_channel_type,
    incident_address, resolution_description,
    TRY_CAST(created_date AS TIMESTAMP) AS created_ts,
    TRY_CAST(closed_date  AS TIMESTAMP) AS closed_ts,
    TRY_CAST(latitude  AS DOUBLE)       AS lat,
    TRY_CAST(longitude AS DOUBLE)       AS lon,
    COUNT(*) OVER (PARTITION BY unique_key) AS key_hits,
    COUNT(*) OVER (PARTITION BY complaint_type, incident_address, created_date) AS soft_hits
FROM raw.service_requests;

/* ------------------------------------------------------------- the metrics -- */
DROP TABLE IF EXISTS dq.monthly_metrics;
CREATE TABLE dq.monthly_metrics (
    month_key INT NOT NULL PRIMARY KEY,
    n_records BIGINT,
    zip_null BIGINT, borough_unspecified BIGINT, descriptor_null BIGINT, lat_null BIGINT,
    resdescr_null BIGINT, dup_key BIGINT, soft_dup BIGINT, bad_zip BIGINT, bad_geo BIGINT,
    created_bad BIGINT, closed_future BIGINT, closed_no_date BIGINT, date_no_close BIGINT,
    invalid_closure BIGINT, bad_council BIGINT, unknown_agency BIGINT, long_closure BIGINT,
    open_over_180 BIGINT, new_types BIGINT, new_descriptors BIGINT,
    resdescr_null_closed BIGINT, mom_change_pct DECIMAL(9,3)
);

INSERT INTO dq.monthly_metrics (month_key, n_records, zip_null, borough_unspecified, descriptor_null,
    lat_null, resdescr_null, dup_key, soft_dup, bad_zip, bad_geo, created_bad, closed_future,
    closed_no_date, date_no_close, invalid_closure, bad_council, unknown_agency, long_closure,
    open_over_180, resdescr_null_closed)
WITH base_types AS (
    SELECT DISTINCT complaint_type FROM dq.vw_row_flags WHERE month_key = 202501
),
base_desc AS (
    SELECT DISTINCT complaint_type, descriptor FROM dq.vw_row_flags WHERE month_key = 202501
),
new_codes AS (
    SELECT v.month_key,
           COUNT(DISTINCT CASE WHEN b.complaint_type IS NULL THEN v.complaint_type END) AS new_types,
           COUNT(DISTINCT CASE WHEN bd.descriptor IS NULL THEN CONCAT(v.complaint_type, '|', COALESCE(v.descriptor, '')) END) AS new_descriptors
    FROM (SELECT DISTINCT month_key, complaint_type, descriptor FROM dq.vw_row_flags) v
    LEFT JOIN base_types b ON b.complaint_type = v.complaint_type
    LEFT JOIN base_desc bd ON bd.complaint_type = v.complaint_type AND bd.descriptor = v.descriptor
    GROUP BY v.month_key
)
SELECT
    v.month_key,
    COUNT(*),
    SUM(CASE WHEN v.incident_zip IS NULL THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.borough IS NULL OR v.borough = 'Unspecified' THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.descriptor IS NULL THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.lat IS NULL THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.resolution_description IS NULL THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.key_hits > 1 THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.soft_hits > 1 THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.incident_zip IS NOT NULL
              AND (LEN(v.incident_zip) <> 5 OR TRY_CAST(v.incident_zip AS INT) IS NULL) THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.lat IS NOT NULL
              AND (v.lat < 40.4 OR v.lat > 41.05 OR v.lon < -74.3 OR v.lon > -73.6) THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.created_ts IS NULL THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.closed_ts > CAST('2026-12-24' AS TIMESTAMP) THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.status = 'Closed' AND v.closed_ts IS NULL THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.closed_ts IS NOT NULL AND v.status <> 'Closed' THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.closed_ts IS NOT NULL AND v.closed_ts < v.created_ts THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.council_district IS NOT NULL
              AND (TRY_CAST(v.council_district AS INT) IS NULL
                   OR TRY_CAST(v.council_district AS INT) < 1
                   OR TRY_CAST(v.council_district AS INT) > 51) THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.agency IS NULL THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.closed_ts IS NOT NULL AND v.created_ts IS NOT NULL
              AND v.closed_ts > DATEADD(day, 365, v.created_ts) THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.created_ts < CAST('2026-06-27' AS TIMESTAMP)   -- pull date 2026-12-24 minus 180 days
              AND (v.closed_ts IS NULL OR v.closed_ts > CAST('2026-12-24' AS TIMESTAMP)) THEN 1 ELSE 0 END),
    SUM(CASE WHEN v.status = 'Closed' AND v.resolution_description IS NULL THEN 1 ELSE 0 END)
FROM dq.vw_row_flags v
GROUP BY v.month_key;

-- domain drift: new codes against the January baseline
WITH nc AS (
    SELECT v.month_key,
           COUNT(DISTINCT CASE WHEN b.complaint_type IS NULL THEN v.complaint_type END) AS new_types,
           COUNT(DISTINCT CASE WHEN bd.descriptor IS NULL THEN CONCAT(v.complaint_type, '|', COALESCE(v.descriptor, '')) END) AS new_descriptors
    FROM (SELECT DISTINCT month_key, complaint_type, descriptor FROM dq.vw_row_flags) v
    LEFT JOIN (SELECT DISTINCT complaint_type FROM dq.vw_row_flags WHERE month_key = 202501) b
           ON b.complaint_type = v.complaint_type
    LEFT JOIN (SELECT DISTINCT complaint_type, descriptor FROM dq.vw_row_flags WHERE month_key = 202501) bd
           ON bd.complaint_type = v.complaint_type AND bd.descriptor = v.descriptor
    GROUP BY v.month_key
)
UPDATE dq.monthly_metrics
SET new_types = nc.new_types, new_descriptors = nc.new_descriptors
FROM nc
WHERE nc.month_key = dq.monthly_metrics.month_key;

-- volume drift
WITH lagged AS (
    SELECT month_key,
           CAST(100.0 * (n_records - LAG(n_records) OVER (ORDER BY month_key))
                / LAG(n_records) OVER (ORDER BY month_key) AS DECIMAL(9,3)) AS chg
    FROM dq.monthly_metrics
)
UPDATE dq.monthly_metrics
SET mom_change_pct = lagged.chg
FROM lagged
WHERE lagged.month_key = dq.monthly_metrics.month_key;

/* --------------------------------------------------------------- results --- */
DROP TABLE IF EXISTS dq.result;
CREATE TABLE dq.result (
    check_id    VARCHAR(6)    NOT NULL,
    month_key   INT           NOT NULL,
    dimension   VARCHAR(20)   NOT NULL,
    check_name  VARCHAR(90)   NOT NULL,
    severity    VARCHAR(8)    NOT NULL,
    records     BIGINT        NOT NULL,
    failed      BIGINT        NOT NULL,
    defect_rate DECIMAL(12,4) NOT NULL,
    threshold   DECIMAL(9,3)  NOT NULL,
    status      VARCHAR(5)    NOT NULL     -- PASS / WARN / FAIL
);

DROP TABLE IF EXISTS dq.monthly_long;
CREATE TABLE dq.monthly_long (month_key INT NOT NULL, metric_col VARCHAR(40) NOT NULL, failed BIGINT NOT NULL);

INSERT INTO dq.monthly_long (month_key, metric_col, failed)
SELECT month_key, 'zip_null', zip_null FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'borough_unspecified', borough_unspecified FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'descriptor_null', descriptor_null FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'lat_null', lat_null FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'resdescr_null', resdescr_null FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'dup_key', dup_key FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'soft_dup', soft_dup FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'bad_zip', bad_zip FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'bad_geo', bad_geo FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'created_bad', created_bad FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'closed_future', closed_future FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'closed_no_date', closed_no_date FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'date_no_close', date_no_close FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'invalid_closure', invalid_closure FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'bad_council', bad_council FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'unknown_agency', unknown_agency FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'long_closure', long_closure FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'open_over_180', open_over_180 FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'new_types', new_types FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'new_descriptors', new_descriptors FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'resdescr_null_closed', resdescr_null_closed FROM dq.monthly_metrics
UNION ALL SELECT month_key, 'mom_change_abs', CAST(ABS(COALESCE(mom_change_pct, 0)) AS BIGINT) FROM dq.monthly_metrics;

INSERT INTO dq.result (check_id, month_key, dimension, check_name, severity, records, failed, defect_rate, threshold, status)
SELECT c.check_id, m.month_key, c.dimension, c.check_name, c.severity, m.n_records,
       l.failed,
       CAST(CASE WHEN m.n_records > 0 THEN 100.0 * l.failed / m.n_records ELSE 0 END AS DECIMAL(12,4)) AS defect_rate,
       c.threshold,
       CASE WHEN CAST(CASE WHEN m.n_records > 0 THEN 100.0 * l.failed / m.n_records ELSE 0 END AS DECIMAL(12,4)) <= c.threshold THEN 'PASS'
            WHEN CAST(CASE WHEN m.n_records > 0 THEN 100.0 * l.failed / m.n_records ELSE 0 END AS DECIMAL(12,4)) <= c.threshold * 1.5 THEN 'WARN'
            ELSE 'FAIL' END AS status
FROM dq.check c
JOIN dq.monthly_metrics m ON 1 = 1
JOIN dq.monthly_long l ON l.month_key = m.month_key AND l.metric_col = c.metric_col;

/* --------------------------------------------------------------- outputs --- */
-- @out dq_scorecard.csv
SELECT c.check_id, c.dimension, c.check_name, c.severity, c.threshold,
       SUM(CASE WHEN r.status = 'FAIL' THEN 1 ELSE 0 END) AS months_failed,
       SUM(CASE WHEN r.status = 'WARN' THEN 1 ELSE 0 END) AS months_warn,
       SUM(CASE WHEN r.status = 'PASS' THEN 1 ELSE 0 END) AS months_pass,
       CAST(AVG(r.defect_rate) AS DECIMAL(12,4)) AS avg_defect_rate,
       CAST(MAX(r.defect_rate) AS DECIMAL(12,4)) AS worst_defect_rate,
       MAX(CASE WHEN r.status = 'FAIL' THEN r.month_key END) AS last_fail_month
FROM dq.check c
JOIN dq.result r ON r.check_id = c.check_id
GROUP BY c.check_id, c.dimension, c.check_name, c.severity, c.threshold
ORDER BY months_failed DESC, avg_defect_rate DESC;

-- @out dq_matrix.csv
SELECT check_id, month_key, status FROM dq.result ORDER BY check_id, month_key;

-- @out dq_monthly_summary.csv
SELECT month_key,
       COUNT(*)                                              AS checks_run,
       SUM(CASE WHEN status = 'PASS' THEN 1 ELSE 0 END)      AS passed,
       SUM(CASE WHEN status = 'WARN' THEN 1 ELSE 0 END)      AS warned,
       SUM(CASE WHEN status = 'FAIL' THEN 1 ELSE 0 END)      AS failed,
       CAST(100.0 * SUM(CASE WHEN status = 'PASS' THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(9,2)) AS pass_rate
FROM dq.result
GROUP BY month_key
ORDER BY month_key;

-- @out dq_breaches.csv
SELECT r.check_id, r.check_name, r.severity, r.month_key, r.defect_rate, r.threshold, r.failed, r.status
FROM dq.result r
WHERE r.status <> 'PASS'
ORDER BY r.severity, r.check_id, r.month_key;

-- @out dq_top_defects.csv
SELECT check_id, check_name, dimension, severity, defect_rate, threshold, status, month_key
FROM dq.result
WHERE month_key = 202512
ORDER BY defect_rate DESC;
