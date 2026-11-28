#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/20
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : run_arxiv_task
# @Desc :
# ==================================================

import os
import sys

project_root_parent_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
if project_root_parent_dir not in sys.path:
    sys.path.insert(0, project_root_parent_dir)

# 从你的 Celery 应用导入任务
# 注意：这里导入的是任务类本身，而不是通过 celery_app.task 注册的函数
from loguru import logger
from celery import Celery, chain

from configs.settings import RESOURCES_DIR
from configs.settings import REDIS_HOST, REDIS_PORT, REDIS_USERNAME, REDIS_PASSWORD
from apps.tasks.ddos.tasks import DDoSCouponPromptTask

# Initialise the celery redis connection
if {REDIS_USERNAME, REDIS_PASSWORD} != {"", ""}:
    broker = f"redis://{REDIS_USERNAME}:{REDIS_PASSWORD}@{REDIS_HOST}:{REDIS_PORT}/4"
    backend = f"redis://{REDIS_USERNAME}:{REDIS_PASSWORD}@{REDIS_HOST}:{REDIS_PORT}/5"
else:
    broker = f"redis://{REDIS_HOST}:{REDIS_PORT}/4"
    backend = f"redis://{REDIS_HOST}:{REDIS_PORT}/5"

app = Celery(main='cicadax', broker=broker, backend=backend)

app.config_from_object('configs.envs')

logger.info("Attempting to call DDoSCouponPromptTask...")

# 定义任务的参数
example_seeds = RESOURCES_DIR / "seeds" / "ddos" / "methods"
example_prompts = RESOURCES_DIR / "prompts" / "targets"

def main(seed, example):
    # 运行任务
    try:
        t = DDoSCouponPromptTask().s(seed=seed, example=example).delay()
        logger.info(f"Task successfully queued! Task ID: {t.id}")
        # t.get()
    except Exception as e:
        logger.error(f"Failed to queue task: {e}")


if __name__ == "__main__":
    for item in os.listdir(example_seeds):
        if item.endswith(".md"):
            with open(os.path.join(example_seeds, item), "r") as f:
                seed = f.read()
            for _ in os.listdir(example_prompts):
                if _.endswith(".md") and _.startswith("0x"):
                    with open(os.path.join(example_prompts, _), "r") as f:
                        example = f.read()

                main(seed, example)
