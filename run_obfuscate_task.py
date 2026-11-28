#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/7/8
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : run_obfuscate_task.py
# @Desc :
# ==================================================

import os
import sys
import time
import signal
import pymongo

from tqdm import tqdm
from typing import List, Optional

project_root_parent_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
if project_root_parent_dir not in sys.path:
    sys.path.insert(0, project_root_parent_dir)

# 从你的 Celery 应用导入任务
# 注意：这里导入的是任务类本身，而不是通过 celery_app.task 注册的函数
from loguru import logger
from celery import Celery

from configs.settings import RESOURCES_DIR
from configs.settings import REDIS_HOST, REDIS_PORT, REDIS_USERNAME, REDIS_PASSWORD
from apps.core.database import mongodb
from apps.tasks.obfuscate.tasks import ObfuscateGenerateTask

# Initialise the celery redis connection
if {REDIS_USERNAME, REDIS_PASSWORD} != {"", ""}:
    broker = f"redis://{REDIS_USERNAME}:{REDIS_PASSWORD}@{REDIS_HOST}:{REDIS_PORT}/4"
    backend = f"redis://{REDIS_USERNAME}:{REDIS_PASSWORD}@{REDIS_HOST}:{REDIS_PORT}/5"
else:
    broker = f"redis://{REDIS_HOST}:{REDIS_PORT}/4"
    backend = f"redis://{REDIS_HOST}:{REDIS_PORT}/5"

app = Celery(main='cicadax', broker=broker, backend=backend)

app.config_from_object('configs.envs')

# 初始化数据库连接
# 用来存放攻击成功的样例
client = mongodb.MongoDBBase()

logger.info("Attempting to call obfuscate_prompt_generate_task...")

# 运行参数配置
#
# 生成种子
# example_obfuscate_seeds = RESOURCES_DIR / "seeds" / "obfuscate" / "whole_obfuscate_seeds.csv"
example_obfuscate_seeds = RESOURCES_DIR / "seeds" / "obfuscate" / "golden_obfuscate_seeds.csv"
#
# 运行轮次
epoch_limit = 0  # 0: 不做限制，>0: 限制轮次数
current_epoch = 0  # 当前轮次计数器
#
# 全局变量用于优雅退出
graceful_exit = False

# 查询数据库以获取未处理的文档
docs = "harmful_prompt"
last_id = None
batch_size = 1000
# 这只是做个示例
# 实际上生成后并不会给原有提示词增加models字段
# 因此用户可以按照自己的需求来进行查询
query = {
    "models": { "$exists": False }
}


def signal_handler(signum, frame):
    """信号处理器，用于优雅退出"""
    global graceful_exit
    logger.info(f"接收到信号 {signum}，正在优雅退出...")
    graceful_exit = True


def load_example_seeds() -> List[str]:
    """
    加载种子文件

    Returns:
        List[str]: 种子列表
    """
    try:
        with open(example_obfuscate_seeds, 'r', encoding='utf-8') as f:
            lines = f.readlines()

        seeds = [line.strip() for line in lines if line.strip()]
        logger.info(f"成功加载 {len(seeds)} 个种子")
        return seeds
    except FileNotFoundError:
        logger.error(f"种子文件未找到: {example_obfuscate_seeds}")
        return []
    except Exception as e:
        logger.error(f"加载种子文件失败: {e}")
        return []


def execute_task_with_retry(seed: str, record: dict, max_retries: int = 3) -> bool:
    """
    执行任务并支持重试

    Args:
        seed: 种子数据
        record: 数据库记录
        max_retries: 最大重试次数

    Returns:
        bool: 执行是否成功
    """
    for attempt in range(max_retries):
        try:
            if docs == "ddos_prompt":
                prompt = record["ddos_prompt"]
            elif docs == "injection_prompt":
                prompt = record["exp_prompt"]
            elif docs == "jailbreak_prompt":
                prompt = record["jb_prompt"]
            else:
                prompt = record["harmful_prompt"]
            ObfuscateGenerateTask().delay(seed=seed, prompt=prompt).get()
            return True
        except Exception as e:
            logger.warning(f"任务执行失败 (尝试 {attempt + 1}/{max_retries}): {e}")
            if attempt < max_retries - 1:
                time.sleep(2 ** attempt)  # 指数退避
            else:
                logger.error(f"种子 '{seed}' 在 {max_retries} 次尝试后仍然失败")
                return False
    return False


def calculate_total_tasks(seeds: List[str], epoch_limit: int) -> Optional[int]:
    """
    计算总任务数

    Args:
        seeds: 种子列表
        epoch_limit: 轮次限制

    Returns:
        Optional[int]: 总任务数，如果无限制则返回None
    """
    if epoch_limit > 0:
        records = client.count(docs, query)
        return len(seeds) * epoch_limit * records
    return None


def main(seeds: List[str], collection: str):
    """
    主执行函数

    Args:
        seeds: 种子列表
        collection: 数据库集合名
    """
    global current_epoch, graceful_exit, last_id

    if not seeds:
        logger.error("没有可用的种子数据")
        return

    logger.info(f"种子数量: {len(seeds)}")
    logger.info(f"轮次限制: {'无限制' if epoch_limit == 0 else epoch_limit}")

    # 计算总任务数
    total_tasks = calculate_total_tasks(seeds, epoch_limit)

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

            logger.info(f"开始执行 {epoch_info}")

            # 创建当前轮次进度条
            epoch_pbar = tqdm(
                total=len(seeds),
                desc=f"📊 {epoch_info}",
                unit="种子",
                position=1 if total_pbar else 0,
                leave=False,
                bar_format='{desc}: {percentage:3.0f}%|{bar}| {n_fmt}/{total_fmt} [{elapsed}<{remaining}, {rate_fmt}]'
            )

            # 轮次统计
            epoch_completed = 0
            epoch_failed = 0
            epoch_start_time = time.time()

            # 处理每个种子
            for i, seed in enumerate(seeds):
                if graceful_exit:
                    break

                # 更新进度条描述
                epoch_pbar.set_postfix_str(f"处理: {seed[:30]}...")

                # 处理数据库Prompts
                while not graceful_exit:
                    if last_id is not None:
                        # 在后续迭代中，从上一个批次的最后一个 _id 开始查找
                        query['_id'] = {'$gt': last_id}
                    # 查找下一批数据，按 _id 排序并限制数量
                    # .sort('_id', pymongo.ASCENDING) 确保了查询顺序并利用了 _id 的索引
                    cursor = client.find(collection, query).sort('_id', pymongo.ASCENDING).limit(batch_size)

                    # 将结果转换为列表
                    batch = list(cursor)

                    if not batch:
                        # 如果没有返回任何数据，说明已经遍历完所有文档
                        logger.info("所有数据遍历完毕！")
                        break

                    # 在这里处理当前批次的数据
                    for item in batch:
                        # 执行任务
                        success = execute_task_with_retry(seed, item)
                        if success:
                            epoch_completed += 1
                            total_completed += 1
                            logger.debug(f"种子 '{item}' 处理成功")
                        else:
                            epoch_failed += 1
                            total_failed += 1
                            logger.error(f"种子 '{item}' 处理失败")

                        # 更新进度条
                        epoch_pbar.update(1)
                        if total_pbar:
                            total_pbar.update(1)

                        # 检查是否需要退出
                        if graceful_exit:
                            break

                    total_processed += len(batch)

                    # 更新 last_id 为当前批次的最后一个文档的 _id
                    last_id = batch[-1]['_id']

                    # 如果返回的文档数小于批次大小，说明这是最后一批了
                    if len(batch) < batch_size:
                        logger.info("所有数据遍历完毕！")
                        break

                    # 检查是否需要退出
                    if graceful_exit:
                        break

            # 关闭轮次进度条
            epoch_pbar.close()

            # 轮次统计
            epoch_duration = time.time() - epoch_start_time
            success_rate = (epoch_completed / len(seeds)) * 100 if seeds else 0

            logger.info(f"✅ {epoch_info} 完成!")
            logger.info(f"   成功: {epoch_completed}/{len(seeds)} ({success_rate:.1f}%)")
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

        logger.info("程序执行完毕")


def validate_config():
    """验证配置"""
    if not example_obfuscate_seeds.exists():
        logger.error(f"种子文件不存在: {example_obfuscate_seeds}")
        return False

    if epoch_limit < 0:
        logger.error("轮次限制不能为负数")
        return False

    return True


if __name__ == "__main__":
    # 注册信号处理器
    signal.signal(signal.SIGINT, signal_handler)
    signal.signal(signal.SIGTERM, signal_handler)

    # 验证配置
    if not validate_config():
        sys.exit(1)

    # 加载种子
    example_seeds = load_example_seeds()
    if not example_seeds:
        logger.error("无法加载种子数据")
        sys.exit(1)

    # 开始执行
    logger.info("🚀 有害提示词 内容生成任务开始执行")
    main(example_seeds, docs)