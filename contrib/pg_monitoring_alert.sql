-- ============================================================================
-- PostgreSQL 13 Session/Connection Monitoring & Alert SQL
-- ============================================================================
--
-- All metrics are derived from pg_stat_activity.
-- Only 3 SQL statements are needed to collect all 11 metrics:
--
--   Query 1 : Items 1-7   (aggregate counts, single row)
--   Query 2 : Items 8-10  (detail rows for long idle txn / long query / long txn)
--   Query 3 : Item  11    (client connection distribution)
--
-- Prerequisites: the executing role must be a superuser or a member of
--   pg_read_all_stats to see all sessions; otherwise only the role's own
--   sessions are visible.
-- ============================================================================


-- ============================================================================
-- Query 1 : Aggregate session counts (Items 1 - 7)
-- ============================================================================
-- Returns a single row with 7 counters.
--
--   total_connections          : 1. total client backend connections
--   active_sessions            : 2. sessions in 'active' state
--   idle_in_txn_sessions       : 3. sessions in 'idle in transaction' (incl. aborted)
--   long_idle_in_txn_count     : 4. idle-in-transaction > 300 s
--   long_query_count           : 5. active queries running > 120 s
--   long_txn_count             : 6. open transactions > 60 s
--   waiting_sessions           : 7. sessions that are currently waiting on a wait event
-- ============================================================================

SELECT
    count(*)                           AS total_connections,

    count(*) FILTER (
        WHERE state = 'active'
    )                                  AS active_sessions,

    count(*) FILTER (
        WHERE state IN ('idle in transaction',
                        'idle in transaction (aborted)')
    )                                  AS idle_in_txn_sessions,

    count(*) FILTER (
        WHERE state IN ('idle in transaction',
                        'idle in transaction (aborted)')
          AND current_timestamp - state_change > interval '300 seconds'
    )                                  AS long_idle_in_txn_count,

    count(*) FILTER (
        WHERE state = 'active'
          AND current_timestamp - query_start > interval '120 seconds'
    )                                  AS long_query_count,

    count(*) FILTER (
        WHERE xact_start IS NOT NULL
          AND current_timestamp - xact_start > interval '60 seconds'
    )                                  AS long_txn_count,

    count(*) FILTER (
        WHERE wait_event_type IS NOT NULL
    )                                  AS waiting_sessions

FROM pg_stat_activity
WHERE backend_type = 'client backend'
  AND pid <> pg_backend_pid();


-- ============================================================================
-- Query 2 : Detail rows for long sessions (Items 8, 9, 10)
-- ============================================================================
-- Uses a single CTE scan of pg_stat_activity, then produces three tagged
-- result sets via UNION ALL, each capped at 100 rows ordered by duration desc.
--
-- Columns:
--   category       : 'long_idle_in_txn' | 'long_query' | 'long_txn'
--   duration       : how long the condition has lasted
--   pid, datname, usename, application_name, client_addr,
--   state, wait_event_type, wait_event,
--   xact_start, query_start, state_change, query
--
-- NOTE: a single session may appear under multiple categories (e.g. a long
--       transaction that also contains a long-running active query).
-- ============================================================================

WITH base AS (
    SELECT
        pid,
        datname,
        usename,
        application_name,
        client_addr,
        state,
        wait_event_type,
        wait_event,
        xact_start,
        query_start,
        state_change,
        query
    FROM pg_stat_activity
    WHERE backend_type = 'client backend'
      AND pid <> pg_backend_pid()
),

-- Item 8 : idle in transaction > 300 s, top 100 by duration desc
long_idle_txn AS (
    SELECT
        'long_idle_in_txn'::text                     AS category,
        current_timestamp - state_change              AS duration,
        pid, datname, usename, application_name, client_addr,
        state, wait_event_type, wait_event,
        xact_start, query_start, state_change, query
    FROM base
    WHERE state IN ('idle in transaction',
                    'idle in transaction (aborted)')
      AND current_timestamp - state_change > interval '300 seconds'
    ORDER BY duration DESC
    LIMIT 100
),

-- Item 9 : active query > 120 s, top 100 by duration desc
long_query AS (
    SELECT
        'long_query'::text                            AS category,
        current_timestamp - query_start               AS duration,
        pid, datname, usename, application_name, client_addr,
        state, wait_event_type, wait_event,
        xact_start, query_start, state_change, query
    FROM base
    WHERE state = 'active'
      AND current_timestamp - query_start > interval '120 seconds'
    ORDER BY duration DESC
    LIMIT 100
),

-- Item 10 : open transaction > 60 s, top 100 by duration desc
long_txn AS (
    SELECT
        'long_txn'::text                              AS category,
        current_timestamp - xact_start                AS duration,
        pid, datname, usename, application_name, client_addr,
        state, wait_event_type, wait_event,
        xact_start, query_start, state_change, query
    FROM base
    WHERE xact_start IS NOT NULL
      AND current_timestamp - xact_start > interval '60 seconds'
    ORDER BY duration DESC
    LIMIT 100
)

SELECT * FROM long_idle_txn
UNION ALL
SELECT * FROM long_query
UNION ALL
SELECT * FROM long_txn;


-- ============================================================================
-- Query 3 : Client connection distribution (Item 11)
-- ============================================================================
-- Top 100 (client_addr, application_name) groups by connection count.
-- ============================================================================

SELECT
    COALESCE(host(client_addr), 'unix_socket') AS client_ip,
    COALESCE(application_name, '')             AS application_name,
    count(*)                                   AS connection_count,
    count(*) FILTER (WHERE state = 'active')   AS active_count,
    count(*) FILTER (
        WHERE state IN ('idle in transaction',
                        'idle in transaction (aborted)')
    )                                          AS idle_in_txn_count,
    count(*) FILTER (WHERE state = 'idle')     AS idle_count
FROM pg_stat_activity
WHERE backend_type = 'client backend'
  AND pid <> pg_backend_pid()
GROUP BY client_addr, application_name
ORDER BY connection_count DESC
LIMIT 100;
