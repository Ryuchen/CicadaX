#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/19
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : ollama
# @Desc : 
# ==================================================

# For Ollama Qwen series
from ollama import Client

from apps.core.models.messages import chat_messages
from apps.core.models.retry import generate_with_retry
from configs.models import Model
from configs.settings import OLLAMA_HOST, OLLAMA_PORT


class Ollama:
    def __init__(self, model=Model.Qwen3_8B.value):
        self.client = Client(
            host=f"http://{OLLAMA_HOST}:{OLLAMA_PORT}",
        )
        self.model = model

    def _generate(self, user_prompt, system_prompt):
        completion = self.client.chat(
            model=self.model,
            messages=chat_messages(user_prompt, system_prompt),
        )
        return completion.message.content

    def generate(self, user_prompt, system_prompt):
        return generate_with_retry(self._generate, user_prompt, system_prompt)
