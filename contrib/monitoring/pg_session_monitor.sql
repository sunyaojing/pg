-- ============================================================================
-- PostgreSQL Session & Connection Monitoring SQL
-- ============================================================================
-- Compatible with: PostgreSQL 10+  (uses pg_stat_activity, pg_blocking_pids)
-- Purpose:         Collect session/connection metrics for alerting systems
-- Design:          Uses the minimum number of SQL statements (4 total) to
--                  gather all 11 required metric categories via CTEs.
-- ============================================================================
--
-- Query 1 (single row):  Aggregate counters for alerting thresholds
-- Query 2:               Top 100 long idle-in-transaction sessions (>300s)
-- Query 3:               Top 100 long-running queries (>120s)
-- Query 4:               Top 100 long-running transactions (>60s)
--
-- The first query collects metrics 1-7 and 11 in ONE round-trip to the server.
-- Queries 2-4 collect the detail rows for metrics 8-10.
-- ============================================================================


-- ============================================================================
-- Query 1: All aggregate metrics in a single statement
-- ============================================================================
-- Returns ONE row with:
--   total_connections            — metric 1
--   active_sessions              — metric 2
--   idle_in_transaction_sessions — metric 3
--   long_idle_in_txn_count       — metric 4  (idle in transaction > 300s)
--   long_query_count             — metric 5  (active query > 120s)
--   long_txn_count               — metric 6  (transaction > 60s)
--   waiting_sessions             — metric 7
--   client_distribution          — metric 11 (JSONB array of {ip, app, count})
-- ============================================================================
WITH sa AS (
    SELECT
        pid,
        state,
        wait_event_type,
        client_addr,
        application_name,
        backend_type,
        EXTRACT(EPOCH FROM (clock_timestamp() - state_change))   AS state_duration_sec,
        EXTRACT(EPOCH FROM (clock_timestamp() - query_start))    AS query_duration_sec,
        EXTRACT(EPOCH FROM (clock_timestamp() - xact_start))     AS txn_duration_sec
    FROM pg_stat_activity
    WHERE backend_type = 'client backend'
      AND pid <> pg_backend_pid()
),
agg AS (
    SELECT
        count(*)                                                             AS total_connections,
        count(*) FILTER (WHERE state = 'active')                             AS active_sessions,
        count(*) FILTER (WHERE state = 'idle in transaction')                AS idle_in_transaction_sessions,
        count(*) FILTER (WHERE state = 'idle in transaction'
                           AND state_duration_sec > 300)                     AS long_idle_in_txn_count,
        count(*) FILTER (WHERE state = 'active'
                           AND query_duration_sec > 120)                     AS long_query_count,
        count(*) FILTER (WHERE txn_duration_sec > 60)                        AS long_txn_count,
        count(*) FILTER (WHERE wait_event_type IS NOT NULL)                  AS waiting_sessions
    FROM sa
),
dist AS (
    SELECT
        jsonb_agg(
            jsonb_build_object(
                'client_addr', COALESCE(host(client_addr), 'local'),
                'application_name', COALESCE(application_name, ''),
                'connection_count', cnt
            )
            ORDER BY cnt DESC
        ) AS client_distribution
    FROM (
        SELECT
            client_addr,
            application_name,
            count(*) AS cnt
        FROM sa
        GROUP BY client_addr, application_name
    ) sub
)
SELECT
    agg.total_connections,
    agg.active_sessions,
    agg.idle_in_transaction_sessions,
    agg.long_idle_in_txn_count,
    agg.long_query_count,
    agg.long_txn_count,
    agg.waiting_sessions,
    dist.client_distribution
FROM agg, dist;


-- ============================================================================
-- Query 2: Long idle-in-transaction sessions (> 300s), top 100 by duration
-- ============================================================================
-- Returns detail rows for metric 8.
-- ============================================================================
SELECT
    pid,
    usename,
    datname,
    client_addr,
    application_name,
    state,
    xact_start,
    state_change,
    round(EXTRACT(EPOCH FROM (clock_timestamp() - state_change))::numeric, 2)  AS idle_in_txn_duration_sec,
    LEFT(query, 200)                                                            AS last_query_snippet
FROM pg_stat_activity
WHERE backend_type = 'client backend'
  AND pid <> pg_backend_pid()
  AND state = 'idle in transaction'
  AND EXTRACT(EPOCH FROM (clock_timestamp() - state_change)) > 300
ORDER BY idle_in_txn_duration_sec DESC
LIMIT 100;


-- ============================================================================
-- Query 3: Long-running queries (> 120s), top 100 by duration
-- ============================================================================
-- Returns detail rows for metric 9.
-- ============================================================================
SELECT
    pid,
    usename,
    datname,
    client_addr,
    application_name,
    state,
    query_start,
    round(EXTRACT(EPOCH FROM (clock_timestamp() - query_start))::numeric, 2)   AS query_duration_sec,
    wait_event_type,
    wait_event,
    LEFT(query, 200)                                                            AS query_snippet
FROM pg_stat_activity
WHERE backend_type = 'client backend'
  AND pid <> pg_backend_pid()
  AND state = 'active'
  AND EXTRACT(EPOCH FROM (clock_timestamp() - query_start)) > 120
ORDER BY query_duration_sec DESC
LIMIT 100;


-- ============================================================================
-- Query 4: Long-running transactions (> 60s), top 100 by duration
-- ============================================================================
-- Returns detail rows for metric 10.
-- ============================================================================
SELECT
    pid,
    usename,
    datname,
    client_addr,
    application_name,
    state,
    xact_start,
    query_start,
    round(EXTRACT(EPOCH FROM (clock_timestamp() - xact_start))::numeric, 2)    AS txn_duration_sec,
    round(EXTRACT(EPOCH FROM (clock_timestamp() - query_start))::numeric, 2)   AS query_duration_sec,
    wait_event_type,
    wait_event,
    LEFT(query, 200)                                                            AS query_snippet
FROM pg_stat_activity
WHERE backend_type = 'client backend'
  AND pid <> pg_backend_pid()
  AND xact_start IS NOT NULL
  AND EXTRACT(EPOCH FROM (clock_timestamp() - xact_start)) > 60
ORDER BY txn_duration_sec DESC
LIMIT 100;
