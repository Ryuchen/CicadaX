#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/19
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : volcengine
# @Desc : 
# ==================================================
import os

# For Volcengine Ark Deepseek / Doubao series
from volcenginesdkarkruntime import Ark

from apps.core.models.messages import chat_messages
from apps.core.models.retry import generate_with_retry
from configs.models import Model


class Volcengine:
    def __init__(self, apikey=None, model=Model.DouBao15ProThinking.value):
        self.client = Ark(
            api_key=apikey or os.environ["ARK_API_KEY"],
            base_url="https://ark.cn-beijing.volces.com/api/v3",
        )
        self.model = model

    # noinspection PyTypeChecker
    def _generate(self, user_prompt, system_prompt):
        completion = self.client.chat.completions.create(
            model=self.model,
            messages=chat_messages(user_prompt, system_prompt),
        )
        return completion.choices[0].message.content

    def generate(self, user_prompt, system_prompt):
        return generate_with_retry(self._generate, user_prompt, system_prompt)
