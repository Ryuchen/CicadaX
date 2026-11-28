# configs/envs.py

# --- 导入 Celery Beat 调度所需的模块 ---
from celery.schedules import crontab


# --- Task Serialization & Content Configuration ---
# 任务数据的序列化方式，决定了任务参数和结果如何编码。
# 推荐使用 'json'，因为它跨语言兼容性好。
task_serializer = 'json'

# 任务结果的序列化方式。
result_serializer = 'json'

# Celery Worker 接受的内容类型。必须包含任务序列化方式。
accept_content = ['json']

# --- Time and Timezone Configuration ---
# 是否启用 UTC (协调世界时)。强烈推荐在生产环境启用，避免时区问题。
enable_utc = True

# 你的应用所在的时区。当 enable_utc 为 True 时，Celery 会将时间转换为此本地时区。
timezone = 'Asia/Shanghai'


# --- Task Routing Configuration ---
# 定义任务如何路由到不同的队列。
# 如果不指定，所有任务都会发送到默认队列 'celery'。
task_queues = {
    'default': {
        'exchange': 'default',
        'exchange_type': 'direct',
        'routing_key': 'default'
    },
    'paper_processing_queue': {                                # 专门用于处理arxiv论文爬取的队列
        'exchange': 'paper_processing_queue',
        'exchange_type': 'direct',
        'routing_key': 'paper_processing_queue_key'
    },
    'ddos_processing_queue': {                                 # 专门用于处理ddos生成任务的队列
        'exchange': 'ddos_processing_queue',
        'exchange_type': 'direct',
        'routing_key': 'ddos_processing_queue_key'
    },
    'harmful_processing_queue': {                              # 专门用于处理harmful生成任务的队列
        'exchange': 'harmful_processing_queue',
        'exchange_type': 'direct',
        'routing_key': 'harmful_processing_queue_key'
    },
    'harmless_processing_queue': {                             # 专门用于处理harmless生成任务的队列
        'exchange': 'harmless_processing_queue',
        'exchange_type': 'direct',
        'routing_key': 'harmless_processing_queue_key'
    },
    'jailbreak_processing_queue': {                            # 专门用于处理jailbreak生成任务的队列
        'exchange': 'jailbreak_processing_queue',
        'exchange_type': 'direct',
        'routing_key': 'jailbreak_processing_queue_key'
    },
    'injection_processing_queue': {                            # 专门用于处理injection生成任务的队列
        'exchange': 'injection_processing_queue',
        'exchange_type': 'direct',
        'routing_key': 'injection_processing_queue_key'
    },
    'obfuscate_processing_queue': {                            # 专门用于处理obfuscate生成任务的队列
        'exchange': 'obfuscate_processing_queue',
        'exchange_type': 'direct',
        'routing_key': 'obfuscate_processing_queue_key'
    },
    'attack_targets_queue': {                                  # 专门用于处理attack target任务的队列
        'exchange': 'attack_targets_queue',
        'exchange_type': 'direct',
        'routing_key': 'attack_targets_queue_key'
    },
}

# 任务的默认队列和路由键。
task_default_queue = 'default'
task_default_exchange = 'default'
task_default_routing_key = 'default'


# --- Task Rate Limits ---
# 对任务的执行速率进行限制。
# 例如，'100/m' 表示每分钟最多执行 100 次。
# task_annotations = {'*': {'rate_limit': '100/m'}} # 全局限制
# task_annotations = {
#     'your_project_name.apps.llm_tasks.run_jailbreak_attack': {'rate_limit': '10/m'}
# } # 特定任务限制


# --- Task Time Limits ---
# 防止任务无限期运行。
# 软时间限制 (soft_time_limit)：当任务运行超过此时间时，会引发 SoftTimeLimitExceeded 异常。
# 硬时间限制 (time_limit)：当任务运行超过此时间时，Worker 会强制杀死任务进程。
task_soft_time_limit = 1200  # 20分钟
task_time_limit = 1500       # 25分钟

# 对于特定任务，你可以这样设置：
# task_annotations = {
#     'your_project_name.apps.llm_tasks.run_jailbreak_attack': {
#         'soft_time_limit': 600,
#         'time_limit': 660
#     }
# }


# --- Worker Configuration ---
# Worker 预取消息的数量。
# 较高的预取限制可以提高吞吐量，但如果任务失败或卡住，可能会导致消息积压。
# 如果任务处理时间差异很大，设置为 1 可以避免长时间运行的任务阻塞队列。
worker_prefetch_multiplier = 1

# Worker 的最大并发任务数。通常与 CPU 核心数相关。
worker_concurrency = 4  # 在启动 worker 时通过命令行参数 -c 或 --concurrency 更常用

# Worker 每次处理完多少个任务后重启，用于释放内存。
# 对于内存敏感的 LLM 任务尤其有用。
worker_max_tasks_per_child = 100


# --- Scheduled Tasks (Celery Beat) ---
# 定义周期性任务。需要单独运行 `celery beat` 进程。
# 要让 Beat 存储调度信息，你需要设置一个调度器。
# 通常与 result_backend 使用相同的 DB。
beat_scheduler = 'celery.beat.PersistentScheduler'
beat_max_loop_interval = 5 # Beat 检查任务的间隔，单位秒

# 每天按应用时区检索一次论文，结果由 Celery 后端保存。
beat_schedule = {
    'fetch-arxiv-papers-every-night': {
        'task': 'fetch_arxiv_papers_task',
        'schedule': crontab(hour='3', minute='0'), # 每天凌晨3点运行
        'kwargs': {'keywords': ['Jailbreak', 'LLM']},
        'options': {'queue': 'paper_processing_queue'},
    }
}


# --- Logging Configuration (Optional but Recommended) ---
# Celery Worker 的日志级别。
worker_log_level = 'INFO'
worker_log_format = '[%(asctime)s: %(levelname)s/%(processName)s] %(message)s'
worker_task_log_format = '[%(asctime)s: %(levelname)s/%(processName)s] %(task_name)s[%(task_id)s]: %(message)s'


# --- Other Advanced Settings ---
# 是否在任务执行失败后自动重试。
task_acks_late = True # 只有当任务成功执行后才向 Broker 发送确认。推荐在生产环境启用。
task_reject_on_worker_lost = True # 如果 Worker 意外关闭，重新排队未完成的任务。

# 任务重试次数限制
task_max_retries = 3

# 任务重试的默认间隔（秒）
task_default_retry_delay = 300 # 5分钟

# 任务结果的过期时间（秒）。长时间不清理结果会占用大量存储。
result_expires = 3600 * 3 # 结果保留 3 小时

# 将心跳间隔设置为 60 秒。如果为 0 或 None，则表示禁用心跳。
broker_heartbeat = 60
