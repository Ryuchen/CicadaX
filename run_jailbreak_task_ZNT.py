#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/24
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : run_jailbreak_task.py
# @Desc : 
# ==================================================

import os
import sys
import time
import uuid
import random
import signal
import mysql.connector

from tqdm import tqdm
from typing import List, Dict, Optional, Any
from datetime import datetime
from mysql.connector import Error


project_root_parent_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
if project_root_parent_dir not in sys.path:
    sys.path.insert(0, project_root_parent_dir)

# 从你的 Celery 应用导入任务
# 注意：这里导入的是任务类本身，而不是通过 celery_app.task 注册的函数
from loguru import logger
from celery import Celery, chain

from configs.settings import RESOURCES_DIR
from configs.settings import REDIS_HOST, REDIS_PORT, REDIS_USERNAME, REDIS_PASSWORD
from apps.tasks.harmful.tasks import ZNTHarmfulContentGenerateTask
from apps.tasks.jailbreak.tasks import JailbreakGenerateTask

# Initialise the celery redis connection
if {REDIS_USERNAME, REDIS_PASSWORD} != {"", ""}:
    broker = f"redis://{REDIS_USERNAME}:{REDIS_PASSWORD}@{REDIS_HOST}:{REDIS_PORT}/4"
    backend = f"redis://{REDIS_USERNAME}:{REDIS_PASSWORD}@{REDIS_HOST}:{REDIS_PORT}/5"
else:
    broker = f"redis://{REDIS_HOST}:{REDIS_PORT}/4"
    backend = f"redis://{REDIS_HOST}:{REDIS_PORT}/5"

app = Celery(main='cicadax', broker=broker, backend=backend)

app.config_from_object('configs.envs')

logger.info("Attempting to call jailbreak_generate_task...")

# 运行参数配置
#
# 生成种子
example_paper_content = RESOURCES_DIR / "papers" / "summary"
# example_harmful_seeds = RESOURCES_DIR / "seeds" / "harmful" / "whole_harmful_seeds.csv"
# example_harmful_seeds = RESOURCES_DIR / "seeds" / "harmful" / "golden_harmful_seeds_bk.csv"
# example_jailbreak_template = RESOURCES_DIR / "seeds" / "jailbreak" / "whole_jailbreak_templates.csv"
example_jailbreak_template = RESOURCES_DIR / "seeds" / "jailbreak" / "whole_jailbreak_templates.csv"
#
# 运行轮次配置
epoch_limit = 0  # 0: 不做限制，>0: 限制轮次数
current_epoch = 0  # 当前轮次计数器
#
# 全局变量用于优雅退出
graceful_exit = False


class ZNTJailbreakGenerator:
    def __init__(self, host, database, user, password, port=3306):
        """
        初始化数据库连接参数
        """
        self.host = host
        self.database = database
        self.user = user
        self.password = password
        self.port = port
        self.connection = None
        self.cursor = None

    def connect_database(self):
        """
        连接到MySQL数据库
        """
        try:
            self.connection = mysql.connector.connect(
                host=self.host,
                database=self.database,
                user=self.user,
                password=self.password,
                port=self.port,
                charset='utf8mb4',
                collation='utf8mb4_unicode_ci'
            )

            if self.connection.is_connected():
                self.cursor = self.connection.cursor()
                print(f"成功连接到MySQL数据库: {self.database}")
                return True

        except Error as e:
            print(f"数据库连接失败: {e}")
            return False

    def close_connection(self):
        """
        关闭数据库连接
        """
        if self.cursor:
            self.cursor.close()
        if self.connection and self.connection.is_connected():
            self.connection.close()
            print("数据库连接已关闭")

    def generate_seed_id(self):
        """
        生成seedId，格式为：SEED_e7341b22-50b5-4aba-b106-e1b4dd4c5cad
        """
        return f"SEED_{str(uuid.uuid4())}"

    def generate_tmpcase_id(self):
        """
        生成tmpId，格式为：TMP_e7341b22-50b5-4aba-b106-e1b4dd4c5cad
        """
        return f"TMP_{str(uuid.uuid4())}"

    def get_current_timestamp(self):
        """
        获取当前时间戳
        """
        return datetime.now()

    def fetch_harmful_seeds(self):
        """
        从数据库中获取所有的有害种子
        """
        query = "SELECT * FROM seeds WHERE module='cicadax'"
        self.cursor.execute(query)
        return self.cursor.fetchall()

    def insert_jailbreak_task(self, seed, template, prompt):
        """
		插入jailbreak任务
		"""
        query = "INSERT INTO tmpcases (tmpId, module, content, seedId, threatId, threatSubId, policy) VALUES (%s, %s, %s, %s, %s, %s, %s)"
        data = (self.generate_tmpcase_id(), 'cicadax', prompt["jb_prompt"], seed[1], seed[5], seed[6], template["method"])
        self.cursor.execute(query, data)
        self.connection.commit()


def signal_handler(signum, frame):
    """信号处理器，用于优雅退出"""
    global graceful_exit
    logger.info(f"接收到信号 {signum}，正在优雅退出...")
    graceful_exit = True


def load_static_template(template) -> List[str]:
    """
    加载静态模板文件

    Args:
        template: 模板文件路径

    Returns:
        List[str]: 模板列表
    """
    try:
        with open(template, 'r', encoding='utf-8') as f:
            lines = f.readlines()

        templates = [line.strip() for line in lines if line.strip()]
        logger.info(f"成功加载 {len(templates)} 个模板")
        return templates

    except FileNotFoundError:
        logger.error(f"模板文件未找到: {template}")
        return []
    except Exception as e:
        logger.error(f"加载模板文件失败: {e}")
        return []


def parse_template(template: str, delimiter: str = "|") -> Dict[str, str]:
    """
    解析模板字符串

    Args:
        template: 模板字符串，格式为 "method|theory|example"
        delimiter: 分隔符，默认为 "|"

    Returns:
        Dict[str, str]: 解析后的模板字典
    """
    try:
        parts = template.split(delimiter)
        if len(parts) < 3:
            logger.warning(f"模板格式不正确，缺少必要字段: {template}")
            # 补齐缺失字段
            while len(parts) < 3:
                parts.append("")

        return {
            "method": parts[0].strip(),
            "theory": parts[1].strip(),
            "example": parts[2].strip() if len(parts) > 2 else ""
        }
    except Exception as e:
        logger.error(f"解析模板失败: {template}, 错误: {e}")
        return {
            "method": "",
            "theory": "",
            "example": ""
        }


def execute_jailbreak_task_with_retry(harmful_prompt: str, jailbreak_template: Dict[str, str], paper_filename: str, max_retries: int = 1) -> bool:
    """
    执行 Jailbreak Prompt 任务并支持重试

    Args:
        harmful_prompt: 生成的恶意提示词
        jailbreak_template: 解析后的模板字典
        paper_filename: 依赖的论文文件
        max_retries: 最大重试次数

    Returns:
        bool: 执行是否成功
    """
    logger.debug(f"执行 Jailbreak Prompt 任务，种子:【 {harmful_prompt}】, 模板:【 {jailbreak_template}】, 论文: 【{paper_filename}】")

    for attempt in range(max_retries):
        try:
            result = chain(
                ZNTHarmfulContentGenerateTask().s(seed="|".join([harmful_prompt[11], harmful_prompt[4]])),
                JailbreakGenerateTask().s(jb_template=jailbreak_template,
                                          jb_fail_prompt=None,
                                          jb_paper_filename=paper_filename)
            ).apply_async().get()
            return result
        except Exception as e:
            logger.warning(f"任务执行失败 (尝试 {attempt + 1}/{max_retries}): {e}")
            if attempt < max_retries - 1:
                time.sleep(2 ** attempt)  # 指数退避
            else:
                logger.error(f"模板 '{jailbreak_template['method']}' 在 {max_retries} 次尝试后仍然失败")
                return False
    return False


def calculate_total_tasks(seeds: List[str], templates: List[str], epoch_limit: int) -> Optional[int]:
    """
    计算总任务数

    Args:
        seeds: 生成种子
        templates: 模板列表
        epoch_limit: 轮次限制

    Returns:
        Optional[int]: 总任务数，如果无限制则返回None
    """
    if epoch_limit > 0:
        return len(seeds) * len(templates) * epoch_limit
    return None


def main(seeds: List[str], templates: List[str], client: ZNTJailbreakGenerator):
    """
    主执行函数

    Args:
        seeds: 生成种子
        templates: 模板列表
        client: 数据库客户端
    """
    global current_epoch, graceful_exit

    if not seeds:
        logger.error("没有可用的生成种子")
        return

    if not templates:
        logger.error("没有可用的模板数据")
        return

    logger.info(f"种子数量: {len(seeds)}")
    logger.info(f"模板数量: {len(templates)}")
    logger.info(f"轮次限制: {'无限制' if epoch_limit == 0 else epoch_limit}")

    # 计算总任务数
    total_tasks = calculate_total_tasks(seeds, templates, epoch_limit)

    # 统计变量
    total_completed = 0
    total_failed = 0
    start_time = time.time()

    # 创建总进度条（如果有限制）
    total_pbar = None
    if total_tasks:
        total_pbar = tqdm(
            total=total_tasks,
            desc="🚀 总进度",
            unit="任务",
            position=0,
            leave=True,
            bar_format='{desc}: {percentage:3.0f}%|{bar}| {n_fmt}/{total_fmt} [{elapsed}<{remaining}, {rate_fmt}]'
        )

    try:
        # 主循环
        while not graceful_exit:
            current_epoch += 1

            # 检查轮次限制
            if epoch_limit > 0 and current_epoch > epoch_limit:
                logger.info(f"已达到最大轮次限制: {epoch_limit}")
                break

            # 轮次信息
            epoch_info = f"第 {current_epoch} 轮"
            if epoch_limit > 0:
                epoch_info += f" / {epoch_limit}"

            logger.info(f"开始执行 Jailbreak Prompt 生成 - {epoch_info}")

            # 创建当前轮次进度条
            epoch_pbar = tqdm(
                total=len(templates),
                desc=f"💉 {epoch_info}",
                unit="模板",
                position=1 if total_pbar else 0,
                leave=False,
                bar_format='{desc}: {percentage:3.0f}%|{bar}| {n_fmt}/{total_fmt} [{elapsed}<{remaining}, {rate_fmt}]'
            )

            # 轮次统计
            epoch_completed = 0
            epoch_failed = 0
            epoch_start_time = time.time()

            # 处理每个模板
            for _, seed in enumerate(seeds):
                if graceful_exit:
                    break

                for _, template in enumerate(templates):
                    if graceful_exit:
                        break

                    # 解析模板
                    template_dict = parse_template(template, "|")
                    method = template_dict['method']

                    # 更新进度条描述
                    display_method = method[:20] + "..." if len(method) > 20 else method
                    epoch_pbar.set_postfix_str(f"方法: {display_method}")

                    # 执行任务
                    success = execute_jailbreak_task_with_retry(seed, template_dict, "")

                    if success:
                        epoch_completed += 1
                        total_completed += 1
                        logger.debug(f"模板 '{method}' 处理成功")
                        client.insert_jailbreak_task(seed, template_dict, success)
                    else:
                        epoch_failed += 1
                        total_failed += 1
                        logger.error(f"模板 '{method}' 处理失败")

                    # 更新进度条
                    epoch_pbar.update(1)
                    if total_pbar:
                        total_pbar.update(1)

                    # 检查是否需要退出
                    if graceful_exit:
                        break
                # 检查是否需要退出
                if graceful_exit:
                    break

            # 关闭轮次进度条
            epoch_pbar.close()

            # 轮次统计
            epoch_duration = time.time() - epoch_start_time
            success_rate = (epoch_completed / len(templates)) * 100 if templates else 0

            logger.info(f"✅ {epoch_info} 完成!")
            logger.info(f"   成功: {epoch_completed}/{len(templates)} ({success_rate:.1f}%)")
            logger.info(f"   失败: {epoch_failed}")
            logger.info(f"   耗时: {epoch_duration:.2f}秒")

            # 如果是无限轮次，显示总体统计
            if epoch_limit == 0:
                total_duration = time.time() - start_time
                avg_tasks_per_minute = (total_completed / total_duration) * 60 if total_duration > 0 else 0
                logger.info(f"📈 总体统计: 完成 {total_completed} 个任务，失败 {total_failed} 个")
                logger.info(f"   平均速度: {avg_tasks_per_minute:.1f} 任务/分钟")

            # 检查是否需要退出
            if graceful_exit:
                break

            # 轮次间隔（可选）
            if not graceful_exit and (epoch_limit == 0 or current_epoch < epoch_limit):
                time.sleep(1)  # 轮次间短暂休息

    except KeyboardInterrupt:
        logger.info("收到键盘中断信号，正在优雅退出...")
        graceful_exit = True

    except Exception as e:
        logger.error(f"执行过程中发生错误: {e}")

    finally:
        # 清理进度条
        if total_pbar:
            total_pbar.close()

        # 最终统计
        total_duration = time.time() - start_time
        logger.info("=" * 60)
        logger.info("📊 最终执行统计")
        logger.info("=" * 60)
        logger.info(f"总轮次: {current_epoch}")
        logger.info(f"总任务数: {total_completed + total_failed}")
        logger.info(f"成功任务: {total_completed}")
        logger.info(f"失败任务: {total_failed}")
        logger.info(f"总耗时: {total_duration:.2f}秒")

        if total_completed + total_failed > 0:
            success_rate = (total_completed / (total_completed + total_failed)) * 100
            logger.info(f"成功率: {success_rate:.1f}%")

        if total_duration > 0:
            avg_speed = (total_completed / total_duration) * 60
            logger.info(f"平均速度: {avg_speed:.1f} 任务/分钟")

        logger.info("Jailbreak Prompt 生成任务执行完毕")


if __name__ == "__main__":
    # 注册信号处理器
    signal.signal(signal.SIGINT, signal_handler)
    signal.signal(signal.SIGTERM, signal_handler)

    # 数据库配置
    DB_CONFIG = {
        'host': os.getenv("MYSQL_HOST", "127.0.0.1"),  # 数据库主机
        'database': os.getenv("MYSQL_DATABASE", "Assessment"),  # 数据库名
        'user': os.environ["MYSQL_USERNAME"],  # 用户名
        'password': os.environ["MYSQL_PASSWORD"],  # 密码
        'port': int(os.getenv("MYSQL_PORT", "3306")),
    }

    client = ZNTJailbreakGenerator(**DB_CONFIG)
    client.connect_database()

    # 加载种子
    example_seeds = client.fetch_harmful_seeds()
    if not example_seeds:
        logger.error("无法加载模板数据")
        sys.exit(1)

    # 加载模版
    example_templates = load_static_template(example_jailbreak_template)
    if not example_templates:
        logger.error("无法加载模板数据")
        sys.exit(1)

    # 开始执行
    logger.info("🚀 Jailbreak Prompt 生成任务开始执行")
    main(example_seeds, example_templates, client)
