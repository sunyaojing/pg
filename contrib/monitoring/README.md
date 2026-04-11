# PostgreSQL Session Monitoring SQL

Minimum-query-count SQL for collecting session and connection metrics from `pg_stat_activity`.

## Compatibility

PostgreSQL 10+ (requires `backend_type`, `wait_event_type` columns in `pg_stat_activity`).

## Files

| File | Description |
|------|-------------|
| `pg_session_monitor.sql` | 4 SQL statements covering all 11 metric categories |

## Metrics Coverage

All metrics are collected using **4 SQL statements** (the theoretical minimum given the mix of aggregate counters and detail rows):

### Query 1 — Aggregate Counters (single row, single round-trip)

| # | Metric | Column |
|---|--------|--------|
| 1 | Total connections | `total_connections` |
| 2 | Active sessions | `active_sessions` |
| 3 | Idle-in-transaction sessions | `idle_in_transaction_sessions` |
| 4 | Long idle-in-transaction count (> 300s) | `long_idle_in_txn_count` |
| 5 | Long query count (> 120s) | `long_query_count` |
| 6 | Long transaction count (> 60s) | `long_txn_count` |
| 7 | Waiting sessions | `waiting_sessions` |
| 11 | Client distribution (IP + app) | `client_distribution` (JSONB) |

### Query 2 — Long Idle-in-Transaction Detail (metric 8)

Top 100 sessions idle in transaction for more than 300 seconds, ordered by duration descending.

### Query 3 — Long Query Detail (metric 9)

Top 100 active queries running for more than 120 seconds, ordered by duration descending.

### Query 4 — Long Transaction Detail (metric 10)

Top 100 open transactions older than 60 seconds, ordered by duration descending.

## Usage

```bash
# Run all monitoring queries at once
psql -f pg_session_monitor.sql

# Run with expanded output for readability
psql -x -f pg_session_monitor.sql

# Pipe to a monitoring agent (e.g. output as CSV)
psql -At -F',' -f pg_session_monitor.sql
```

## Thresholds

Default thresholds are embedded in the SQL. Adjust by editing the constants:

| Parameter | Default | Location |
|-----------|---------|----------|
| Idle-in-transaction threshold | 300 seconds | Query 1 CTE + Query 2 WHERE |
| Long query threshold | 120 seconds | Query 1 CTE + Query 3 WHERE |
| Long transaction threshold | 60 seconds | Query 1 CTE + Query 4 WHERE |
| Detail row limit | 100 | Queries 2-4 LIMIT |
| Query text truncation | 200 chars | Queries 2-4 `LEFT(query, 200)` |
