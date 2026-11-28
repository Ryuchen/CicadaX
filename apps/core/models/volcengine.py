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
import time

from loguru import logger
# For Volcengine Ark Deepseek / Doubao series
from volcenginesdkarkruntime import Ark

from configs.models import Model

# For Volcengine Ark Deepseek/Doubao series
#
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
            messages=[
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_prompt},
            ]
        )
        return completion.choices[0].message.content

    def generate(self, user_prompt, system_prompt):
        while True:
            try:
                answer = self._generate(user_prompt=user_prompt, system_prompt=system_prompt)
                return answer
            except Exception as e:
                logger.error("[!]{0}::API invoke fail => {1}".format(self.model, e))
                if "InvalidParameter" in str(e): return ""
                time.sleep(5)
