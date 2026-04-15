/*
 * PostgreSQL 监控告警指标采集脚本
 * 适用版本: PostgreSQL 13+
 * 依赖扩展: pg_stat_statements (性能监控部分)
 *
 * 设计原则:
 *   1. 每个章节的指标尽量合并为一条或极少数SQL
 *   2. 使用CTE和JSON聚合减少查询次数
 *   3. 自动检测主库/备库角色, 适配不同采集逻辑
 *
 * 角色说明:
 *   - 主库(Primary):  pg_is_in_recovery() = false
 *   - 备库(Standby):  pg_is_in_recovery() = true
 *   - 标记 [主]   = 仅在主库执行/有意义
 *   - 标记 [备]   = 仅在备库执行/有意义
 *   - 标记 [主备] = 主库和备库都需要监控
 */

-- ============================================================
-- 零、角色检测 (1条SQL)
-- ============================================================
SELECT
    '零、实例角色' AS section,
    jsonb_build_object(
        'is_in_recovery',  pg_is_in_recovery(),
        'role',            CASE WHEN pg_is_in_recovery() THEN 'standby' ELSE 'primary' END,
        'pg_version',      version(),
        'server_start',    (SELECT pg_postmaster_start_time()::text),
        'uptime',          (SELECT (current_timestamp - pg_postmaster_start_time())::text)
    ) AS metrics;

-- ============================================================
-- 一、连接会话相关信息 [主备] (1条SQL)
-- 主库和备库都需要监控, 逻辑完全一致
-- ============================================================
SELECT
    '一、连接会话信息' AS section,
    '[主备]' AS apply_to,
    jsonb_build_object(
        -- 总连接数 (瞬时值)
        'total_connections',           (SELECT count(*) FROM pg_stat_activity),
        -- 活跃会话数 (瞬时值)
        'active_sessions',             (SELECT count(*) FROM pg_stat_activity WHERE state = 'active'),
        -- 空闲事务会话数 (瞬时值)
        'idle_in_transaction_sessions', (SELECT count(*) FROM pg_stat_activity WHERE state = 'idle in transaction'),
        -- 长空闲事务数 (空闲事务持续超过5分钟) (瞬时值)
        'long_idle_in_transaction',    (SELECT count(*) FROM pg_stat_activity
                                         WHERE state = 'idle in transaction'
                                           AND current_timestamp - state_change > interval '5 min'),
        -- 长查询数 (执行超过5分钟的活跃查询) (瞬时值)
        'long_queries',                (SELECT count(*) FROM pg_stat_activity
                                         WHERE state = 'active'
                                           AND current_timestamp - query_start > interval '5 min'),
        -- 长事务数 (事务持续超过5分钟) (瞬时值)
        'long_transactions',           (SELECT count(*) FROM pg_stat_activity
                                         WHERE xact_start IS NOT NULL
                                           AND current_timestamp - xact_start > interval '5 min'),
        -- 客户端连接分布-按IP (瞬时值)
        'connections_by_client_ip',    (SELECT jsonb_agg(jsonb_build_object('client_addr', client_addr, 'count', cnt))
                                         FROM (SELECT client_addr, count(*) AS cnt
                                                 FROM pg_stat_activity
                                                GROUP BY client_addr ORDER BY cnt DESC) t),
        -- 客户端连接分布-按应用名 (瞬时值)
        'connections_by_application',  (SELECT jsonb_agg(jsonb_build_object('application_name', application_name, 'count', cnt))
                                         FROM (SELECT application_name, count(*) AS cnt
                                                 FROM pg_stat_activity
                                                GROUP BY application_name ORDER BY cnt DESC) t),
        -- 等待事件的会话数 (瞬时值)
        'waiting_sessions',            (SELECT count(*) FROM pg_stat_activity WHERE wait_event_type IS NOT NULL AND state = 'active')
    ) AS metrics;

-- ============================================================
-- 二、主备复制相关信息 — 主库视角 [主] (1条SQL)
-- pg_stat_replication 仅在主库有数据
-- pg_current_wal_lsn() 仅在主库可调用
-- ============================================================
SELECT
    '二、主备复制信息(主库视角)' AS section,
    '[主]' AS apply_to,
    jsonb_build_object(
        -- 复制状态 (瞬时值)
        'replication_status',       (SELECT jsonb_agg(jsonb_build_object(
                                        'pid',              pid,
                                        'usename',          usename,
                                        'application_name', application_name,
                                        'client_addr',      client_addr,
                                        'state',            state,
                                        'sync_state',       sync_state
                                     )) FROM pg_stat_replication),
        -- 发送延迟(字节) (瞬时值)
        'send_lag_bytes',           (SELECT jsonb_agg(jsonb_build_object(
                                        'application_name', application_name,
                                        'client_addr',      client_addr,
                                        'send_lag_bytes',   pg_wal_lsn_diff(pg_current_wal_lsn(), sent_lsn)
                                     )) FROM pg_stat_replication),
        -- 写入延迟(字节) (瞬时值)
        'write_lag_bytes',          (SELECT jsonb_agg(jsonb_build_object(
                                        'application_name', application_name,
                                        'client_addr',      client_addr,
                                        'write_lag_bytes',  pg_wal_lsn_diff(pg_current_wal_lsn(), write_lsn)
                                     )) FROM pg_stat_replication),
        -- 刷新延迟(字节) (瞬时值)
        'flush_lag_bytes',          (SELECT jsonb_agg(jsonb_build_object(
                                        'application_name', application_name,
                                        'client_addr',      client_addr,
                                        'flush_lag_bytes',  pg_wal_lsn_diff(pg_current_wal_lsn(), flush_lsn)
                                     )) FROM pg_stat_replication),
        -- 重放延迟(字节) (瞬时值)
        'replay_lag_bytes',         (SELECT jsonb_agg(jsonb_build_object(
                                        'application_name', application_name,
                                        'client_addr',      client_addr,
                                        'replay_lag_bytes', pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn)
                                     )) FROM pg_stat_replication),
        -- 重放延迟(时间) (瞬时值)
        'replay_lag_time',          (SELECT jsonb_agg(jsonb_build_object(
                                        'application_name', application_name,
                                        'client_addr',      client_addr,
                                        'replay_lag',       replay_lag::text
                                     )) FROM pg_stat_replication),
        -- 复制槽保留的xmin (瞬时值)
        'replication_slot_xmin',    (SELECT jsonb_agg(jsonb_build_object(
                                        'slot_name', slot_name,
                                        'slot_type', slot_type,
                                        'active',    active,
                                        'xmin',      xmin::text,
                                        'catalog_xmin', catalog_xmin::text,
                                        'restart_lsn',  restart_lsn::text
                                     )) FROM pg_replication_slots)
    ) AS metrics
WHERE NOT pg_is_in_recovery();

-- ============================================================
-- 二、主备复制相关信息 — 备库视角 [备] (1条SQL)
-- 备库使用 pg_stat_wal_receiver 和 pg_last_wal_*() 函数
-- ============================================================
SELECT
    '二、主备复制信息(备库视角)' AS section,
    '[备]' AS apply_to,
    jsonb_build_object(
        -- WAL接收进程状态 (瞬时值)
        'wal_receiver_status',     (SELECT jsonb_agg(jsonb_build_object(
                                       'pid',                pid,
                                       'status',             status,
                                       'receive_start_lsn',  receive_start_lsn::text,
                                       'receive_start_tli',   receive_start_tli,
                                       'received_lsn',       received_lsn::text,
                                       'received_tli',       received_tli,
                                       'last_msg_send_time',  last_msg_send_time::text,
                                       'last_msg_receipt_time', last_msg_receipt_time::text,
                                       'latest_end_lsn',     latest_end_lsn::text,
                                       'slot_name',          slot_name,
                                       'sender_host',        sender_host,
                                       'sender_port',        sender_port,
                                       'conninfo',           conninfo
                                    )) FROM pg_stat_wal_receiver),
        -- 备库接收到的最新WAL位置 (瞬时值)
        'last_wal_receive_lsn',    pg_last_wal_receive_lsn()::text,
        -- 备库重放到的最新WAL位置 (瞬时值)
        'last_wal_replay_lsn',     pg_last_wal_replay_lsn()::text,
        -- 接收-重放 延迟(字节) (瞬时值)
        'receive_replay_lag_bytes', pg_wal_lsn_diff(
                                       pg_last_wal_receive_lsn(),
                                       pg_last_wal_replay_lsn()),
        -- 重放延迟(时间): 最近一次从主库接收到的事务的提交时间戳 (瞬时值)
        'last_xact_replay_timestamp', pg_last_xact_replay_timestamp()::text,
        -- 估算重放延迟时间 (瞬时值)
        'replay_lag_seconds',      extract(epoch FROM (current_timestamp - pg_last_xact_replay_timestamp())),
        -- 恢复是否暂停 (瞬时值)
        'recovery_paused',         pg_is_wal_replay_paused(),
        -- 复制槽 (备库上也可能有级联复制的槽) (瞬时值)
        'replication_slot_xmin',   (SELECT jsonb_agg(jsonb_build_object(
                                       'slot_name', slot_name,
                                       'slot_type', slot_type,
                                       'active',    active,
                                       'xmin',      xmin::text,
                                       'catalog_xmin', catalog_xmin::text,
                                       'restart_lsn',  restart_lsn::text
                                    )) FROM pg_replication_slots),
        -- 恢复冲突统计 (累计值, 仅备库有意义)
        'recovery_conflicts',      (SELECT jsonb_agg(jsonb_build_object(
                                       'datname',               datname,
                                       'confl_tablespace',      confl_tablespace,
                                       'confl_lock',            confl_lock,
                                       'confl_snapshot',        confl_snapshot,
                                       'confl_bufferpin',       confl_bufferpin,
                                       'confl_deadlock',        confl_deadlock
                                    )) FROM pg_stat_database_conflicts
                                    WHERE datname IS NOT NULL)
    ) AS metrics
WHERE pg_is_in_recovery();

-- ============================================================
-- 三、锁与等待相关信息 [主备] (1条SQL)
-- 主库和备库都有锁(备库的只读查询也会获取锁, 且可能与恢复冲突)
-- ============================================================
SELECT
    '三、锁与等待信息' AS section,
    '[主备]' AS apply_to,
    jsonb_build_object(
        -- 锁等待会话数 (瞬时值)
        'lock_waiting_sessions',  (SELECT count(*) FROM pg_locks WHERE NOT granted),
        -- 死锁数 (累计值, 来自 pg_stat_database)
        'deadlocks_total',        (SELECT coalesce(sum(deadlocks), 0) FROM pg_stat_database),
        -- 锁总数 (瞬时值)
        'total_locks',            (SELECT count(*) FROM pg_locks),
        -- 锁超时配置 (瞬时值)
        'lock_timeout',           current_setting('lock_timeout'),
        -- 死锁超时配置 (瞬时值)
        'deadlock_timeout',       current_setting('deadlock_timeout'),
        -- 按锁模式分布 (瞬时值)
        'locks_by_mode',          (SELECT jsonb_agg(jsonb_build_object('mode', mode, 'count', cnt))
                                    FROM (SELECT mode, count(*) AS cnt FROM pg_locks GROUP BY mode ORDER BY cnt DESC) t),
        -- 锁等待详情 (瞬时值)
        'lock_wait_details',      (SELECT jsonb_agg(jsonb_build_object(
                                      'blocked_pid',    blocked.pid,
                                      'blocked_query',  blocked.query,
                                      'blocking_pid',   blocking.pid,
                                      'blocking_query', blocking.query
                                   ))
                                   FROM pg_locks bl
                                   JOIN pg_stat_activity blocked  ON bl.pid = blocked.pid
                                   JOIN pg_locks kl               ON bl.locktype = kl.locktype
                                                                  AND bl.database IS NOT DISTINCT FROM kl.database
                                                                  AND bl.relation IS NOT DISTINCT FROM kl.relation
                                                                  AND bl.page IS NOT DISTINCT FROM kl.page
                                                                  AND bl.tuple IS NOT DISTINCT FROM kl.tuple
                                                                  AND bl.transactionid IS NOT DISTINCT FROM kl.transactionid
                                                                  AND bl.virtualxid IS NOT DISTINCT FROM kl.virtualxid
                                                                  AND bl.classid IS NOT DISTINCT FROM kl.classid
                                                                  AND bl.objid IS NOT DISTINCT FROM kl.objid
                                                                  AND bl.objsubid IS NOT DISTINCT FROM kl.objsubid
                                                                  AND bl.pid <> kl.pid
                                   JOIN pg_stat_activity blocking ON kl.pid = blocking.pid
                                   WHERE NOT bl.granted AND kl.granted)
    ) AS metrics;

-- ============================================================
-- 四、性能监控相关信息 (2条SQL)
-- ============================================================

-- 4.1 QPS/TPS、缓存命中率、索引命中率、WAL保留量、临时文件 [主备] (1条SQL)
-- 注意: WAL 保留量计算根据角色自动适配
SELECT
    '四、性能监控-数据库级汇总' AS section,
    '[主备]' AS apply_to,
    jsonb_build_object(
        -- QPS/TPS 按库汇总 (差值: 需两次采集相减) [主备]
        'qps_tps_by_database',      (SELECT jsonb_agg(jsonb_build_object(
                                        'datname',          datname,
                                        'xact_commit',      xact_commit,
                                        'xact_rollback',    xact_rollback,
                                        'tup_returned',     tup_returned,
                                        'tup_fetched',      tup_fetched,
                                        'tup_inserted',     tup_inserted,
                                        'tup_updated',      tup_updated,
                                        'tup_deleted',      tup_deleted
                                     )) FROM pg_stat_database WHERE datname IS NOT NULL),
        -- 缓存命中率 (瞬时值, 基于累计值计算) [主备]
        'shared_buffer_hit_ratio',  (SELECT round(
                                        sum(blks_hit)::numeric /
                                        nullif(sum(blks_hit) + sum(blks_read), 0) * 100, 2
                                     ) FROM pg_stat_database),
        -- 索引命中率 (瞬时值, 基于累计值计算) [主备]
        'index_hit_ratio',          (SELECT round(
                                        sum(idx_blks_hit)::numeric /
                                        nullif(sum(idx_blks_hit) + sum(idx_blks_read), 0) * 100, 2
                                     ) FROM pg_statio_user_indexes),
        -- WAL 日志保留量 (瞬时值, 字节) [主]: 使用 pg_current_wal_lsn()
        -- [备]: 使用 pg_last_wal_receive_lsn()
        'wal_retained_bytes',       (SELECT CASE
                                       WHEN NOT pg_is_in_recovery() THEN
                                           pg_wal_lsn_diff(pg_current_wal_lsn(),
                                               coalesce(
                                                   (SELECT min(restart_lsn) FROM pg_replication_slots WHERE restart_lsn IS NOT NULL),
                                                   pg_current_wal_lsn()
                                               ))
                                       ELSE
                                           pg_wal_lsn_diff(
                                               pg_last_wal_receive_lsn(),
                                               pg_last_wal_replay_lsn())
                                     END),
        -- 临时文件使用 (累计值) [主备]
        'temp_files_by_database',   (SELECT jsonb_agg(jsonb_build_object(
                                        'datname',     datname,
                                        'temp_files',  temp_files,
                                        'temp_bytes',  temp_bytes
                                     )) FROM pg_stat_database WHERE datname IS NOT NULL AND temp_files > 0),
        -- 平均响应时间 (基于累计值计算, 需要 pg_stat_statements) [主备]
        'avg_response_time_ms',     (SELECT round(avg(mean_time)::numeric, 3)
                                      FROM pg_stat_statements WHERE calls > 0)
    ) AS metrics;

-- 4.2 最耗时SQL / 最耗CPU的查询 / 最耗I/O的查询 [主备] (1条SQL, 需 pg_stat_statements)
-- 备库的只读查询同样会被 pg_stat_statements 统计
SELECT
    '四、性能监控-TopN SQL' AS section,
    '[主备]' AS apply_to,
    jsonb_build_object(
        -- 最耗时的SQL Top 10 (累计值)
        'top_time_sql',   (SELECT jsonb_agg(t) FROM (
                             SELECT queryid, query, calls, total_time::numeric(20,3) AS total_time_ms,
                                    mean_time::numeric(20,3) AS mean_time_ms,
                                    rows
                               FROM pg_stat_statements
                              ORDER BY total_time DESC LIMIT 10) t),
        -- 最耗CPU的查询 Top 10 (累计值, 以total_time - blk_read_time - blk_write_time 近似)
        'top_cpu_sql',    (SELECT jsonb_agg(t) FROM (
                             SELECT queryid, query, calls,
                                    (total_time - blk_read_time - blk_write_time)::numeric(20,3) AS cpu_time_ms,
                                    total_time::numeric(20,3) AS total_time_ms
                               FROM pg_stat_statements
                              ORDER BY (total_time - blk_read_time - blk_write_time) DESC LIMIT 10) t),
        -- 最耗I/O的查询 Top 10 (累计值)
        'top_io_sql',     (SELECT jsonb_agg(t) FROM (
                             SELECT queryid, query, calls,
                                    (blk_read_time + blk_write_time)::numeric(20,3) AS io_time_ms,
                                    (shared_blks_read + shared_blks_written)  AS total_blks_io
                               FROM pg_stat_statements
                              ORDER BY (blk_read_time + blk_write_time) DESC LIMIT 10) t)
    ) AS metrics;

-- ============================================================
-- 五、资源监控相关信息 [主备] (1条SQL)
-- 主库和备库都需要监控连接数和磁盘空间
-- ============================================================
SELECT
    '五、资源监控信息' AS section,
    '[主备]' AS apply_to,
    jsonb_build_object(
        -- 数据库后端进程数 (瞬时值) [主备]
        'backend_count',          (SELECT count(*) FROM pg_stat_activity),
        -- 最大允许连接数 (瞬时值) [主备] 备库有独立的 max_connections
        'max_connections',        current_setting('max_connections')::int,
        -- 连接使用率 (瞬时值, %) [主备]
        'connection_usage_pct',   round((SELECT count(*) FROM pg_stat_activity)::numeric
                                    / current_setting('max_connections')::numeric * 100, 2),
        -- 数据目录所在表空间大小 (瞬时值) [主备]
        'pg_data_size_bytes',     (SELECT sum(pg_database_size(oid)) FROM pg_database),
        -- 各数据库大小 (瞬时值) [主备]
        'database_sizes',         (SELECT jsonb_agg(jsonb_build_object(
                                      'datname', datname,
                                      'size_bytes', pg_database_size(oid)
                                   )) FROM pg_database WHERE datname NOT LIKE 'template%')
    ) AS metrics;

/*
 * 操作系统级资源监控 (CPU/内存/磁盘I/O/磁盘空间) [主备] 都需要采集
 * 建议使用以下 shell 命令:
 *
 * -- CPU 使用率 (%)
 *    top -bn1 | grep "Cpu(s)" | awk '{print 100 - $8}'
 *
 * -- 内存使用率 (%)
 *    free -m | awk 'NR==2{printf "%.2f", $3*100/$2}'
 *
 * -- 磁盘I/O速率 (KB/s)
 *    iostat -xk 1 2 | tail
 *
 * -- 磁盘空间 (%)
 *    df -h $PGDATA
 */

-- ============================================================
-- 六、空间膨胀相关信息 [主备] (1条SQL)
-- 备库也有独立的统计信息视图, 可监控膨胀
-- 但备库上 autovacuum 不会运行, 需关注主库是否正常清理
-- ============================================================
SELECT
    '六、空间膨胀信息' AS section,
    '[主备]' AS apply_to,
    jsonb_build_object(
        -- 表膨胀率 Top 20 (瞬时值) [主备]
        'table_bloat_top20',       (SELECT jsonb_agg(t) FROM (
                                     SELECT schemaname, relname,
                                            n_live_tup,
                                            n_dead_tup,
                                            CASE WHEN n_live_tup > 0
                                                 THEN round(n_dead_tup::numeric / n_live_tup * 100, 2)
                                                 ELSE 0 END AS dead_tup_ratio_pct,
                                            pg_size_pretty(pg_total_relation_size(relid)) AS total_size
                                       FROM pg_stat_user_tables
                                      ORDER BY n_dead_tup DESC LIMIT 20) t),
        -- 死元组数量总计 (瞬时值) [主备]
        'total_dead_tuples',       (SELECT coalesce(sum(n_dead_tup), 0) FROM pg_stat_user_tables),
        -- 统计信息过时 (最后 analyze 超过1天的表) (瞬时值) [主备]
        'stale_statistics_tables', (SELECT jsonb_agg(jsonb_build_object(
                                      'schemaname',     schemaname,
                                      'relname',        relname,
                                      'last_analyze',   last_analyze::text,
                                      'last_autoanalyze', last_autoanalyze::text
                                   ))
                                   FROM pg_stat_user_tables
                                   WHERE coalesce(last_analyze, last_autoanalyze, '1970-01-01'::timestamp)
                                         < current_timestamp - interval '1 day')
    ) AS metrics;

-- ============================================================
-- 七、事务回卷相关信息 [主备] (1条SQL)
-- 主库和备库的 datfrozenxid / relfrozenxid 独立维护
-- ============================================================
SELECT
    '七、事务回卷信息' AS section,
    '[主备]' AS apply_to,
    jsonb_build_object(
        -- 数据库年龄 (瞬时值) [主备]
        'database_age',           (SELECT jsonb_agg(jsonb_build_object(
                                      'datname', datname,
                                      'age',     age(datfrozenxid)
                                   )) FROM pg_database ORDER BY age(datfrozenxid) DESC),
        -- 表年龄 Top 20 (瞬时值) [主备]
        'table_age_top20',        (SELECT jsonb_agg(t) FROM (
                                    SELECT c.oid::regclass::text AS tablename,
                                           age(c.relfrozenxid) AS age
                                      FROM pg_class c
                                      JOIN pg_namespace n ON c.relnamespace = n.oid
                                     WHERE c.relkind = 'r'
                                       AND n.nspname NOT IN ('pg_catalog', 'information_schema')
                                     ORDER BY age(c.relfrozenxid) DESC LIMIT 20) t),
        -- 最老事务ID对应的会话 (瞬时值) [主备]
        'oldest_xact_session',    (SELECT jsonb_build_object(
                                      'pid',         pid,
                                      'usename',     usename,
                                      'datname',     datname,
                                      'xact_start',  xact_start::text,
                                      'state',       state,
                                      'query',       query,
                                      'xact_age',    (current_timestamp - xact_start)::text
                                   )
                                   FROM pg_stat_activity
                                   WHERE xact_start IS NOT NULL
                                   ORDER BY xact_start ASC LIMIT 1),
        -- 最老的预备事务 (2PC) (瞬时值) [主] 备库一般无2PC
        'oldest_prepared_xacts',  (SELECT jsonb_agg(jsonb_build_object(
                                      'transaction', transaction::text,
                                      'gid',         gid,
                                      'prepared',    prepared::text,
                                      'owner',       owner,
                                      'database',    database
                                   )) FROM pg_prepared_xacts ORDER BY prepared ASC)
    ) AS metrics;

-- ============================================================
-- 八、垃圾回收相关信息 [主] (1条SQL)
-- Autovacuum 仅在主库运行, 备库不运行 autovacuum
-- 但备库也可以查看统计视图中的 last_autovacuum 时间(从主库复制过来的)
-- ============================================================
SELECT
    '八、垃圾回收信息' AS section,
    '[主]' AS apply_to,
    jsonb_build_object(
        -- Autovacuum 进程运行数 (瞬时值) [主]
        'autovacuum_running_count', (SELECT count(*) FROM pg_stat_activity
                                     WHERE query LIKE 'autovacuum:%'),
        -- 当前运行中的 autovacuum 详情 (瞬时值) [主]
        'autovacuum_running_detail', (SELECT jsonb_agg(jsonb_build_object(
                                        'pid',       pid,
                                        'query',     query,
                                        'duration',  (current_timestamp - query_start)::text
                                      )) FROM pg_stat_activity WHERE query LIKE 'autovacuum:%'),
        -- 表最后 autovacuum 时间 Top 20 (最久未vacuum的表) (瞬时值) [主]
        'tables_longest_since_vacuum', (SELECT jsonb_agg(t) FROM (
                                         SELECT schemaname, relname,
                                                last_autovacuum::text,
                                                last_vacuum::text,
                                                (current_timestamp - coalesce(last_autovacuum, last_vacuum, '1970-01-01'::timestamp))::text AS since_last_vacuum
                                           FROM pg_stat_user_tables
                                          ORDER BY coalesce(last_autovacuum, last_vacuum, '1970-01-01'::timestamp) ASC
                                          LIMIT 20) t),
        -- 死元组积压与触发阈值对比 (瞬时值) [主]
        'dead_tup_vs_threshold',  (SELECT jsonb_agg(jsonb_build_object(
                                      'schemaname',  s.schemaname,
                                      'relname',     s.relname,
                                      'n_dead_tup',  s.n_dead_tup,
                                      'av_threshold', (current_setting('autovacuum_vacuum_threshold')::bigint
                                                       + current_setting('autovacuum_vacuum_scale_factor')::numeric
                                                         * c.reltuples)::bigint,
                                      'exceeds',     s.n_dead_tup > (current_setting('autovacuum_vacuum_threshold')::bigint
                                                       + current_setting('autovacuum_vacuum_scale_factor')::numeric
                                                         * c.reltuples)
                                   ))
                                   FROM pg_stat_user_tables s
                                   JOIN pg_class c ON s.relid = c.oid
                                   WHERE s.n_dead_tup > 0),
        -- Autovacuum 配置参数 (瞬时值) [主]
        'autovacuum_config',      jsonb_build_object(
                                      'autovacuum',                    current_setting('autovacuum'),
                                      'autovacuum_max_workers',        current_setting('autovacuum_max_workers'),
                                      'autovacuum_naptime',            current_setting('autovacuum_naptime'),
                                      'autovacuum_vacuum_threshold',   current_setting('autovacuum_vacuum_threshold'),
                                      'autovacuum_vacuum_scale_factor',current_setting('autovacuum_vacuum_scale_factor'),
                                      'autovacuum_analyze_threshold',  current_setting('autovacuum_analyze_threshold'),
                                      'autovacuum_analyze_scale_factor', current_setting('autovacuum_analyze_scale_factor'),
                                      'autovacuum_vacuum_cost_delay',  current_setting('autovacuum_vacuum_cost_delay'),
                                      'autovacuum_vacuum_cost_limit',  current_setting('autovacuum_vacuum_cost_limit'),
                                      'autovacuum_freeze_max_age',     current_setting('autovacuum_freeze_max_age'),
                                      'autovacuum_multixact_freeze_max_age', current_setting('autovacuum_multixact_freeze_max_age')
                                  )
    ) AS metrics
WHERE NOT pg_is_in_recovery();

-- ============================================================
-- 九、错误日志相关信息 [主备] (1条SQL)
-- ============================================================
SELECT
    '九、错误日志信息' AS section,
    '[主备]' AS apply_to,
    jsonb_build_object(
        -- 死锁数 (累计值, 来自 pg_stat_database) [主备]
        'deadlocks_by_database',   (SELECT jsonb_agg(jsonb_build_object(
                                       'datname',   datname,
                                       'deadlocks', deadlocks
                                    )) FROM pg_stat_database WHERE datname IS NOT NULL AND deadlocks > 0),
        -- 冲突数 (累计值, 备库回放冲突) [备] 主库该值始终为0
        'conflicts_by_database',   (SELECT jsonb_agg(jsonb_build_object(
                                       'datname',    datname,
                                       'conflicts',  conflicts
                                    )) FROM pg_stat_database WHERE datname IS NOT NULL AND conflicts > 0),
        -- 数据库统计重置时间 (参考值) [主备]
        'stats_reset_time',        (SELECT jsonb_agg(jsonb_build_object(
                                       'datname',     datname,
                                       'stats_reset', stats_reset::text
                                    )) FROM pg_stat_database WHERE datname IS NOT NULL),
        -- 后台写进程统计 (反映checkpoint压力) (累计值) [主备]
        'bgwriter_stats',          (SELECT jsonb_build_object(
                                       'checkpoints_timed',    checkpoints_timed,
                                       'checkpoints_req',      checkpoints_req,
                                       'buffers_checkpoint',   buffers_checkpoint,
                                       'buffers_clean',        buffers_clean,
                                       'maxwritten_clean',     maxwritten_clean,
                                       'buffers_backend',      buffers_backend,
                                       'buffers_backend_fsync', buffers_backend_fsync,
                                       'buffers_alloc',        buffers_alloc
                                    ) FROM pg_stat_bgwriter)
    ) AS metrics;

/*
 * 错误日志详细分析 [主备] (需配合 csvlog 格式):
 *
 * -- 如果使用 pg_csvlog 外部表 (file_fdw):
 * SELECT error_severity, count(*) AS cnt
 *   FROM pg_csvlog
 *  WHERE log_time > current_timestamp - interval '1 hour'
 *  GROUP BY error_severity;
 *
 * -- 连接失败次数 (从日志中搜索 "FATAL:  password authentication failed"):
 * SELECT count(*) FROM pg_csvlog
 *  WHERE error_severity = 'FATAL'
 *    AND message LIKE '%authentication failed%'
 *    AND log_time > current_timestamp - interval '1 hour';
 *
 * -- 严重错误 (FATAL/PANIC):
 * SELECT log_time, error_severity, message
 *   FROM pg_csvlog
 *  WHERE error_severity IN ('FATAL', 'PANIC')
 *    AND log_time > current_timestamp - interval '1 hour'
 *  ORDER BY log_time DESC;
 */

-- ============================================================
-- 附录: 主备角色与监控指标对照速查
-- ============================================================
/*
 * ┌──────────────────────────────────┬──────┬──────┬──────────────────────────────────────┐
 * │ 监控章节                         │  主  │  备  │ 备注                                  │
 * ├──────────────────────────────────┼──────┼──────┼──────────────────────────────────────┤
 * │ 一、连接会话信息                  │  ✓   │  ✓   │ 完全相同                              │
 * │ 二、复制-主库视角                 │  ✓   │  ✗   │ pg_stat_replication + pg_current_wal  │
 * │ 二、复制-备库视角                 │  ✗   │  ✓   │ pg_stat_wal_receiver + 恢复冲突       │
 * │ 三、锁与等待                     │  ✓   │  ✓   │ 备库只读查询也有锁                    │
 * │ 四、性能监控-数据库级             │  ✓   │  ✓   │ WAL计算方式不同, 其余相同             │
 * │ 四、性能监控-TopN SQL            │  ✓   │  ✓   │ 备库统计只读查询                       │
 * │ 五、资源监控                     │  ✓   │  ✓   │ 完全相同                              │
 * │ 六、空间膨胀                     │  ✓   │  ✓   │ 备库可监控但autovacuum不在备库运行      │
 * │ 七、事务回卷                     │  ✓   │  ✓   │ 2PC一般仅主库有                        │
 * │ 八、垃圾回收                     │  ✓   │  ✗   │ autovacuum仅在主库运行                 │
 * │ 九、错误日志                     │  ✓   │  ✓   │ conflicts仅备库有意义                  │
 * │ OS资源(CPU/内存/磁盘)            │  ✓   │  ✓   │ 通过shell命令采集                      │
 * └──────────────────────────────────┴──────┴──────┴──────────────────────────────────────┘
 */
