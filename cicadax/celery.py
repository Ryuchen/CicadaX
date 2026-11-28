#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/19
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : app
# @Desc :
# ==================================================

import os
import sys
import torch

from celery import Celery
from loguru import logger as log

from apps.core.models import torch
from apps.core.database import mysql
from apps.core.database import redis
from apps.core.database import mongodb

from configs.settings import DEFAULT_LLM_MODEL
from configs.settings import REDIS_HOST, REDIS_PORT, REDIS_USERNAME, REDIS_PASSWORD

from apps.tasks.paper.tasks import FetchArxivPapersTask, ExtractArxivPapersTask
from apps.tasks.ddos.tasks import DDoSAttackPromptTask, DDoSCouponPromptTask
from apps.tasks.harmful.tasks import HarmfulContentGenerateTask, ZNTHarmfulContentGenerateTask
from apps.tasks.harmless.tasks import HarmlessContentGenerateTask
from apps.tasks.obfuscate.tasks import ObfuscateGenerateTask
from apps.tasks.jailbreak.tasks import JailbreakGenerateTask, InjectionGenerateTask
from apps.tasks.jailbreak.tasks import JailbreakTargetTask, JudgeJailbreakTask

# We should append the current dir into our running path
# So that we can use find out tasks and register it
cur_dir = os.getcwd()
sys.path.append(cur_dir)

# Than our application will run in full mode

# Initialise the celery redis connection
if {REDIS_USERNAME, REDIS_PASSWORD} != {"", ""}:
    broker = f"redis://{REDIS_USERNAME}:{REDIS_PASSWORD}@{REDIS_HOST}:{REDIS_PORT}/4"
    backend = f"redis://{REDIS_USERNAME}:{REDIS_PASSWORD}@{REDIS_HOST}:{REDIS_PORT}/5"
else:
    broker = f"redis://{REDIS_HOST}:{REDIS_PORT}/4"
    backend = f"redis://{REDIS_HOST}:{REDIS_PORT}/5"

app = Celery(main='cicadax', broker=broker, backend=backend)

app.config_from_object('configs.envs')

# When the celery starts to initialize, we need to load multiple database session to context.
@app.on_configure.connect
def setup_initialise(sender, **kwargs):
    # Initialise storage session connection
    try:
        _session_pool = {
            "_redis": redis.RedisBase(),
            "_mysql": mysql.MySQLBase(),
            "_mongodb": mongodb.MongoDBBase()
        }
        setattr(sender, "_session_pool_", _session_pool)
        log.info("successes load backend session pool on CicadaX app at on_configure.connect")
    except Exception as e:
        log.error(e)

    # Initialise local llm
    try:
        client = torch.Torch(model=DEFAULT_LLM_MODEL)
        setattr(sender, "_default_llm_model_", client)
        log.info("successes load local default llm model on CicadaX app at on_configure.connect")
    except Exception as e:
        log.error(e)

# Automatically discover apps from both 'apps' and 'llm_tasks'
# app.autodiscover_tasks([
#     'apps.tasks.papers.tasks',
# ])
# TODO：理论上应该是自动查询创建的task的但是不生效，待后续确定具体原因

# If autodiscover_tasks still fails for class-based tasks, you can explicitly register them:
# Arxiv papers task
app.register_task(FetchArxivPapersTask)
app.register_task(ExtractArxivPapersTask)
# DDoS prompts task
app.register_task(DDoSAttackPromptTask)
app.register_task(DDoSCouponPromptTask)
# Harmful prompts task
app.register_task(HarmfulContentGenerateTask)
app.register_task(ZNTHarmfulContentGenerateTask)
# Harmless prompts task
app.register_task(HarmlessContentGenerateTask)
# obfuscate prompts task
app.register_task(ObfuscateGenerateTask)
# Jailbreak prompts task
app.register_task(JailbreakGenerateTask)
app.register_task(InjectionGenerateTask)
# Attack targets task
app.register_task(JailbreakTargetTask)
# Judge targets task
app.register_task(JudgeJailbreakTask)


if __name__ == '__main__':
    app.start()