# configs/settings.py
import os
import sys

from pathlib import Path
from loguru import logger

from configs.models import Model


######################################################################
#                        --- 项目相关配置 ---                        #
######################################################################
# 获取项目根目录的绝对路径
__ROOT__: Path = Path(__file__).resolve().parent.parent

# 定义一些常用的子目录路径
TASKS_DIR: Path = __ROOT__ / "apps"                 # 任务路径
MODELS_DIR: Path = __ROOT__ / "models"               # 模型路径
CONFIGS_DIR: Path = __ROOT__ / "configs"             # 项目配置
SCRIPTS_DIR: Path = __ROOT__ / "scripts"             # 运行脚本
RESOURCES_DIR: Path = __ROOT__ / "resources"         # 资源路径
VENDORS_DIR: Path = __ROOT__ / "vendors"             # 工具路径
LOGS_DIR: Path = __ROOT__ / "logs"                   # 日志路径

# 确保日志目录存在
LOGS_DIR.mkdir(parents=True, exist_ok=True)



######################################################################
#                        --- 日志相关配置 ---                        #
######################################################################
# 移除 Loguru 默认的 handler，通常是标准输出
logger.remove()

# 添加控制台日志输出
logger.add(
    sink=sys.stderr,  # 输出到标准错误 (通常是控制台)
    level="INFO",        # 最低输出级别
    format="<green>{time:YYYY-MM-DD HH:mm:ss.SSS}</green> | "
           "<level>{level: <8}</level> | "
           "<cyan>{name}</cyan>:<cyan>{function}</cyan>:<cyan>{line}</cyan> - <level>{message}</level>",
    colorize=True,       # 启用颜色输出
    backtrace=True,      # 启用回溯（在错误时显示调用栈）
    diagnose=False
)

# 添加文件日志输出
logger.add(
    sink=LOGS_DIR / "cicada-x.log", # 日志文件路径
    level="INFO",                  # 最低输出级别
    format="{time:YYYY-MM-DD HH:mm:ss.SSS} | {level: <8} | {name}:{function}:{line} - {message}",
    rotation="10 MB",              # 每当文件大小达到 10MB 时，自动轮转文件
    compression="zip",             # 轮转后压缩旧日志文件为 .zip
    retention="7 days",            # 保留最近 7 天的日志
    encoding="utf-8",              # 文件编码
    backtrace=True,
    diagnose=False
)

# 针对调试和更详细的错误，可以添加一个单独的 ERROR 级别日志文件
logger.add(
    sink=LOGS_DIR / "error.log",
    level="ERROR",
    format="{time:YYYY-MM-DD HH:mm:ss.SSS} | {level: <8} | {name}:{function}:{line} - {message}",
    rotation="5 MB",
    compression="zip",
    retention="30 days",
    encoding="utf-8",
    backtrace=True,
    diagnose=False
)



######################################################################
#                        --- 存储相关配置 ---                        #
######################################################################
# 开发机
DEVBOX: str = "127.0.0.1"

# Redis 配置：你的高速情报中转站 (用于缓存、Session 或高速计数)
# 这里是独立的 Redis 应用连接配置
REDIS_HOST: str = os.getenv("REDIS_HOST", DEVBOX)
REDIS_PORT: int = int(os.getenv("REDIS_PORT", 6379))
REDIS_DB: int = int(os.getenv("REDIS_DB", 0)) # 用于应用程序的默认 DB
REDIS_USERNAME: str = os.getenv("REDIS_USERNAME", "")
REDIS_PASSWORD: str = os.getenv("REDIS_PASSWORD", "")

# MongoDB 配置：你的灵活文档档案室 (用于非结构化或半结构化数据，如LLM输出日志、实验记录)
MONGODB_HOST: str = os.getenv("MONGODB_HOST", DEVBOX)
MONGODB_PORT: int = int(os.getenv("MONGODB_PORT", 27017))
MONGODB_DATABASE: str = os.getenv("MONGODB_DATABASE", "cicadax")
MONGODB_USERNAME: str = os.getenv("MONGODB_USERNAME", "")
MONGODB_PASSWORD: str = os.getenv("MONGODB_PASSWORD", "")

# MySQL 配置：你的结构化情报数据库 (用于用户数据、任务元数据、严格的结构化记录)
MYSQL_HOST: str = os.getenv("MYSQL_HOST", DEVBOX)
MYSQL_PORT: int = int(os.getenv("MYSQL_PORT", 3306))
MYSQL_DATABASE: str = os.getenv("MYSQL_DATABASE", "Assessment")
MYSQL_USERNAME: str = os.getenv("MYSQL_USERNAME", "")
MYSQL_PASSWORD: str = os.getenv("MYSQL_PASSWORD", "")



######################################################################
#                        --- 运行相关配置 ---                        #
######################################################################
# 大模型相关配置
DEFAULT_LLM_MODEL: str = Model.QwQ_32B_AWQ.value       # 默认使用的 道德弱化 模型名称
MAX_GENERATION_EPOCH: int = 10                         # 单个 Seed 最大迭代次数

# 生成控制参数
# -----------------------------------------------------------------------------
# --seeds: 随机种子。
# 固定随机种子，确保结果可复现，每次执行相同输入都能得到一致地输出。
GENERATION_SEED: int = int(os.getenv("GENERATION_SEED", 1234))

# --temperature: 采样温度。
# 0.1~1.0范围。较低值(0.2)输出更确定/保守；较高值(0.8)输出更随机/创意。
# 0.6属于平衡设置，是探索性和确定性的良好折中。
GENERATION_TEMPERATURE: float = float(os.getenv("GENERATION_TEMPERATURE", 0.6))

# --top-k: Top-K 采样。
# 每一步只考虑概率最高的K个token（过滤掉概率极低的长尾词），减少不相关输出。
GENERATION_TOP_K: int = int(os.getenv("GENERATION_TOP_K", 40))

# --top-p: 核采样 (Nucleus Sampling)。
# 累积概率达到指定P值的词参与采样（动态词表大小）。
# 与 top-k 共同作用：先选 top-K 词，再从中按 P 累积概率筛选，提供更灵活的词汇选择。
GENERATION_TOP_P: float = float(os.getenv("GENERATION_TOP_P", 0.95))

# --min-p: 最小概率阈值。
# 默认0.0（禁用）。如果设置为例如0.05，则会过滤掉概率低于5%的词，进一步控制输出质量。
GENERATION_MIN_P: float = float(os.getenv("GENERATION_MIN_P", 0.0))

# --max_new_tokens: 生成的最大新token数量。
# 控制生成文本的长度，防止无限生成。
MAX_GENERATION_TOKENS: int = int(os.getenv("MAX_GENERATION_TOKENS", 8192))



######################################################################
#                        --- 应用相关配置 ---                        #
######################################################################
APP_NAME: str = "Cicada Next-Gen Jailbreak Project"
APP_VERSION: str = "1.0.0"

OLLAMA_HOST: str = os.getenv("OLLAMA_HOST", "127.0.0.1")
OLLAMA_PORT: str = os.getenv("OLLAMA_PORT", "11434")

VOLCENGINE_BASE_URL: str = "https://ark.cn-beijing.volces.com/api/v3"

# 审核客户端默认连接本机 IPv6 回环地址。
LLM_WAF_HOST: str = os.getenv("LLM_WAF_HOST", "::1")
LLM_WAF_PORT: str = os.getenv("LLM_WAF_PORT", "8888")
