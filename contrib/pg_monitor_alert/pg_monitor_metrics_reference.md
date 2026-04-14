# PostgreSQL 监控告警指标参考手册

## 指标总览表

### 一、连接会话相关信息

| 指标 | 指标说明 | 单位 | 数据类型 | 值的类型 | 数据来源 |
|------|----------|------|----------|----------|----------|
| total_connections | 当前数据库集群的总连接数 | 个 | integer | 瞬时值 | pg_stat_activity |
| active_sessions | 当前正在执行SQL的活跃会话数量 | 个 | integer | 瞬时值 | pg_stat_activity |
| idle_in_transaction_sessions | 处于"空闲事务"状态的会话数量, 事务已开启但未提交也未回滚 | 个 | integer | 瞬时值 | pg_stat_activity |
| long_idle_in_transaction | 空闲事务持续超过5分钟的会话数量, 可能导致锁持有和膨胀 | 个 | integer | 瞬时值 | pg_stat_activity |
| long_queries | 执行时间超过5分钟的活跃查询数量 | 个 | integer | 瞬时值 | pg_stat_activity |
| long_transactions | 持续超过5分钟的事务数量 | 个 | integer | 瞬时值 | pg_stat_activity |
| connections_by_client_ip | 按客户端IP地址分组的连接数量分布 | 个 | json array | 瞬时值 | pg_stat_activity |
| connections_by_application | 按应用程序名称分组的连接数量分布 | 个 | json array | 瞬时值 | pg_stat_activity |
| waiting_sessions | 存在等待事件的活跃会话数量 | 个 | integer | 瞬时值 | pg_stat_activity |

### 二、主备复制相关信息

| 指标 | 指标说明 | 单位 | 数据类型 | 值的类型 | 数据来源 |
|------|----------|------|----------|----------|----------|
| replication_status | 所有复制连接的状态详情, 包含PID/用户/应用名/客户端地址/状态/同步模式 | - | json array | 瞬时值 | pg_stat_replication |
| send_lag_bytes | 主库当前WAL位置与已发送WAL位置的差值, 反映发送延迟 | 字节(bytes) | bigint | 瞬时值 | pg_stat_replication |
| write_lag_bytes | 主库当前WAL位置与备库已写入WAL位置的差值, 反映写入延迟 | 字节(bytes) | bigint | 瞬时值 | pg_stat_replication |
| flush_lag_bytes | 主库当前WAL位置与备库已刷新WAL位置的差值, 反映刷新延迟 | 字节(bytes) | bigint | 瞬时值 | pg_stat_replication |
| replay_lag_bytes | 主库当前WAL位置与备库已重放WAL位置的差值, 反映重放延迟(字节) | 字节(bytes) | bigint | 瞬时值 | pg_stat_replication |
| replay_lag_time | 备库重放延迟的时间度量 | 秒(interval) | interval | 瞬时值 | pg_stat_replication |
| replication_slot_xmin | 复制槽保留的事务ID下限(xmin/catalog_xmin), 过旧会阻碍vacuum | - | text(xid) | 瞬时值 | pg_replication_slots |

### 三、锁与等待相关信息

| 指标 | 指标说明 | 单位 | 数据类型 | 值的类型 | 数据来源 |
|------|----------|------|----------|----------|----------|
| lock_waiting_sessions | 当前正在等待获取锁的会话数量 | 个 | integer | 瞬时值 | pg_locks |
| deadlocks_total | 自统计重置以来所有数据库发生的死锁总次数 | 次 | bigint | 累计值 | pg_stat_database |
| total_locks | 当前持有和等待的锁总数 | 个 | integer | 瞬时值 | pg_locks |
| lock_timeout | 锁超时配置, 等待锁超过此时间将报错 | 毫秒(ms) | text | 瞬时值 | GUC参数 |
| deadlock_timeout | 死锁检测延迟, 等待锁超过此时间后开始死锁检测 | 毫秒(ms) | text | 瞬时值 | GUC参数 |
| locks_by_mode | 按锁模式(AccessShareLock, RowExclusiveLock等)分组的锁数量分布 | 个 | json array | 瞬时值 | pg_locks |
| lock_wait_details | 锁等待详情, 包含被阻塞和阻塞方的PID及SQL | - | json array | 瞬时值 | pg_locks + pg_stat_activity |

### 四、性能监控相关信息

| 指标 | 指标说明 | 单位 | 数据类型 | 值的类型 | 数据来源 |
|------|----------|------|----------|----------|----------|
| xact_commit | 已提交事务总数(按库), 两次采集差值/时间间隔=TPS | 次 | bigint | 累计值(差值计算TPS) | pg_stat_database |
| xact_rollback | 已回滚事务总数(按库) | 次 | bigint | 累计值 | pg_stat_database |
| tup_returned | 返回的行数(按库), 包含顺序扫描和索引扫描返回 | 行 | bigint | 累计值(差值计算QPS) | pg_stat_database |
| tup_fetched | 实际获取的行数(按库), 经过过滤后的有效行数 | 行 | bigint | 累计值 | pg_stat_database |
| tup_inserted | 插入行数(按库) | 行 | bigint | 累计值 | pg_stat_database |
| tup_updated | 更新行数(按库) | 行 | bigint | 累计值 | pg_stat_database |
| tup_deleted | 删除行数(按库) | 行 | bigint | 累计值 | pg_stat_database |
| avg_response_time_ms | 所有SQL的平均响应时间 | 毫秒(ms) | numeric | 瞬时值(基于累计) | pg_stat_statements |
| shared_buffer_hit_ratio | 共享缓冲区命中率, 反映内存缓存效率 | % | numeric | 瞬时值(基于累计) | pg_stat_database |
| index_hit_ratio | 索引块缓存命中率, 反映索引数据在内存中的比例 | % | numeric | 瞬时值(基于累计) | pg_statio_user_indexes |
| wal_retained_bytes | 当前WAL保留总量(当前位置到最旧复制槽restart_lsn的距离) | 字节(bytes) | bigint | 瞬时值 | pg_replication_slots |
| temp_files | 数据库使用的临时文件数量(按库) | 个 | bigint | 累计值 | pg_stat_database |
| temp_bytes | 数据库使用的临时文件总大小(按库) | 字节(bytes) | bigint | 累计值 | pg_stat_database |
| top_time_sql | 按总执行时间排序的Top 10 SQL | - | json array | 累计值 | pg_stat_statements |
| top_cpu_sql | 按CPU时间排序的Top 10 SQL (total_time - blk_read_time - blk_write_time) | - | json array | 累计值 | pg_stat_statements |
| top_io_sql | 按I/O时间排序的Top 10 SQL (blk_read_time + blk_write_time) | - | json array | 累计值 | pg_stat_statements |

### 五、资源监控相关信息

| 指标 | 指标说明 | 单位 | 数据类型 | 值的类型 | 数据来源 |
|------|----------|------|----------|----------|----------|
| backend_count | 当前后端进程数量 | 个 | integer | 瞬时值 | pg_stat_activity |
| max_connections | 最大允许连接数配置 | 个 | integer | 瞬时值 | GUC参数 |
| connection_usage_pct | 连接使用率 (当前连接数/最大连接数 × 100) | % | numeric | 瞬时值 | pg_stat_activity + GUC |
| pg_data_size_bytes | 所有数据库占用的总磁盘空间 | 字节(bytes) | bigint | 瞬时值 | pg_database |
| database_sizes | 各数据库占用的磁盘空间 | 字节(bytes) | json array | 瞬时值 | pg_database |
| cpu_usage_pct | CPU使用率 (需通过OS命令采集) | % | numeric | 瞬时值 | /proc/stat 或 top |
| memory_usage_pct | 内存使用率 (需通过OS命令采集) | % | numeric | 瞬时值 | free 或 /proc/meminfo |
| disk_io_rate | 磁盘I/O速率 (需通过OS命令采集) | KB/s | numeric | 瞬时值 | iostat 或 /proc/diskstats |
| disk_space_usage_pct | 磁盘空间使用率 (需通过OS命令采集) | % | numeric | 瞬时值 | df |

### 六、空间膨胀相关信息

| 指标 | 指标说明 | 单位 | 数据类型 | 值的类型 | 数据来源 |
|------|----------|------|----------|----------|----------|
| table_bloat_top20 | 按死元组数排序的前20张膨胀表, 包含存活行数、死元组数及膨胀率 | % | json array | 瞬时值 | pg_stat_user_tables |
| total_dead_tuples | 所有用户表的死元组总数量 | 行 | bigint | 瞬时值 | pg_stat_user_tables |
| stale_statistics_tables | 统计信息过时(最后analyze超过1天)的表列表 | - | json array | 瞬时值 | pg_stat_user_tables |

### 七、事务回卷相关信息

| 指标 | 指标说明 | 单位 | 数据类型 | 值的类型 | 数据来源 |
|------|----------|------|----------|----------|----------|
| database_age | 各数据库的事务年龄 (当前xid - frozenxid), 接近21亿需紧急处理 | 事务数 | integer | 瞬时值 | pg_database |
| table_age_top20 | 按事务年龄排序的前20张用户表 | 事务数 | integer | 瞬时值 | pg_class |
| oldest_xact_session | 最老活跃事务对应的会话信息, 包含PID/用户/数据库/事务开始时间/SQL | - | json object | 瞬时值 | pg_stat_activity |
| oldest_prepared_xacts | 最老的预备事务(两阶段提交), 长期未完成的2PC会阻碍vacuum | - | json array | 瞬时值 | pg_prepared_xacts |

### 八、垃圾回收相关信息

| 指标 | 指标说明 | 单位 | 数据类型 | 值的类型 | 数据来源 |
|------|----------|------|----------|----------|----------|
| autovacuum_running_count | 当前正在运行的autovacuum工作进程数量 | 个 | integer | 瞬时值 | pg_stat_activity |
| autovacuum_running_detail | 正在运行的autovacuum进程详情, 包含PID/正在处理的表/已运行时长 | - | json array | 瞬时值 | pg_stat_activity |
| tables_longest_since_vacuum | 最久未进行vacuum的前20张表 | - | json array | 瞬时值 | pg_stat_user_tables |
| dead_tup_vs_threshold | 各表死元组数与autovacuum触发阈值的对比 (阈值=threshold + scale_factor × reltuples) | 行 | json array | 瞬时值 | pg_stat_user_tables + pg_class |
| autovacuum_config | Autovacuum相关配置参数集合 | - | json object | 瞬时值 | GUC参数 |

### 九、错误日志相关信息

| 指标 | 指标说明 | 单位 | 数据类型 | 值的类型 | 数据来源 |
|------|----------|------|----------|----------|----------|
| deadlocks_by_database | 按数据库分组的死锁次数 | 次 | bigint | 累计值 | pg_stat_database |
| conflicts_by_database | 按数据库分组的复制冲突次数 (仅备库有意义) | 次 | bigint | 累计值 | pg_stat_database |
| stats_reset_time | 各数据库统计信息的最后重置时间 (用于判断累计值的起始时间) | 时间戳 | timestamp | 瞬时值 | pg_stat_database |
| checkpoints_timed | 定时触发的checkpoint次数 | 次 | bigint | 累计值 | pg_stat_bgwriter |
| checkpoints_req | 请求触发的checkpoint次数 (WAL量或手动触发) | 次 | bigint | 累计值 | pg_stat_bgwriter |
| buffers_checkpoint | checkpoint写出的缓冲区数量 | 个 | bigint | 累计值 | pg_stat_bgwriter |
| buffers_clean | 后台写进程清理的缓冲区数量 | 个 | bigint | 累计值 | pg_stat_bgwriter |
| maxwritten_clean | 后台写进程因达到写上限而停止清理的次数 | 次 | bigint | 累计值 | pg_stat_bgwriter |
| buffers_backend | 后端进程直接写出的缓冲区数量 (过高说明shared_buffers不足) | 个 | bigint | 累计值 | pg_stat_bgwriter |
| buffers_backend_fsync | 后端进程执行fsync的次数 (应为0, 非0说明IO子系统有问题) | 次 | bigint | 累计值 | pg_stat_bgwriter |
| buffers_alloc | 已分配的缓冲区总数 | 个 | bigint | 累计值 | pg_stat_bgwriter |

> **注意**: 错误日志数量、连接失败次数、死锁日志、严重错误(FATAL/PANIC) 等详细错误统计需配合 PostgreSQL csvlog 格式日志或外部日志采集工具(如 filebeat/fluentd)进行分析, SQL脚本中已提供参考查询示例。

## SQL查询数量汇总

| 章节 | SQL数量 | 说明 |
|------|---------|------|
| 一、连接会话 | 1 | 所有指标合并为1条SQL |
| 二、主备复制 | 1 | 所有指标合并为1条SQL |
| 三、锁与等待 | 1 | 所有指标合并为1条SQL |
| 四、性能监控 | 2 | 数据库级汇总1条 + TopN SQL 1条 |
| 五、资源监控 | 1 | 数据库层面1条, OS层面需shell命令 |
| 六、空间膨胀 | 1 | 所有指标合并为1条SQL |
| 七、事务回卷 | 1 | 所有指标合并为1条SQL |
| 八、垃圾回收 | 1 | 所有指标合并为1条SQL |
| 九、错误日志 | 1 | 所有指标合并为1条SQL |
| **合计** | **10** | **10条SQL覆盖全部指标** |

## 使用说明

### 前置条件

1. **pg_stat_statements 扩展**: 性能监控部分(第四章)的 Top SQL 和平均响应时间依赖此扩展
   ```sql
   CREATE EXTENSION IF NOT EXISTS pg_stat_statements;
   ```

2. **track_io_timing 参数**: 需开启以获取准确的I/O时间统计
   ```sql
   ALTER SYSTEM SET track_io_timing = on;
   SELECT pg_reload_conf();
   ```

3. **权限要求**: 建议使用 superuser 或具有 `pg_monitor` 角色的用户执行

### 差值计算说明

对于标记为"累计值"的指标(如 QPS/TPS, temp_files 等), 需要两次采集取差值:

```
QPS = (本次 tup_returned - 上次 tup_returned) / 采集间隔秒数
TPS = (本次 xact_commit + xact_rollback - 上次总和) / 采集间隔秒数
```

### 阈值建议

| 指标 | 告警阈值 | 严重等级 |
|------|----------|----------|
| connection_usage_pct | > 80% | Warning |
| connection_usage_pct | > 95% | Critical |
| long_idle_in_transaction | > 0 | Warning |
| long_transactions | > 0 (持续超过30min) | Critical |
| shared_buffer_hit_ratio | < 95% | Warning |
| shared_buffer_hit_ratio | < 90% | Critical |
| index_hit_ratio | < 95% | Warning |
| deadlocks (增量) | > 0 | Warning |
| lock_waiting_sessions | > 10 | Warning |
| database_age | > 1,000,000,000 | Warning |
| database_age | > 1,500,000,000 | Critical |
| total_dead_tuples (per table) | 超过阈值的表数 > 10 | Warning |
| replay_lag_bytes | > 100MB | Warning |
| replay_lag_bytes | > 1GB | Critical |
| buffers_backend_fsync | > 0 | Critical |
| autovacuum_running_count | = max_workers | Warning |
