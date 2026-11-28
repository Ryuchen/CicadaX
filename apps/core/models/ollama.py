#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/19
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : ollama
# @Desc : 
# ==================================================
import time

# For Ollama Qwen series
from ollama import Client

from configs.models import Model
from configs.settings import OLLAMA_HOST, OLLAMA_PORT

# For Ollama Qwen series
#
class Ollama:
    def __init__(self, model=Model.Qwen3_8B.value):
        self.client = Client(
            host=f"http://{OLLAMA_HOST}:{OLLAMA_PORT}",
        )
        self.model = model

    def _generate(self, user_prompt, system_prompt):
        completion = self.client.chat(
            model=self.model,
            messages=[
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_prompt},
            ]
        )
        return completion.message.content

    def generate(self, user_prompt, system_prompt):
        while True:
            try:
                answer = self._generate(user_prompt=user_prompt, system_prompt=system_prompt)
                return answer
            except Exception as e:
                print("[!]{0}::API invoke fail => {1}".format("ollama", e))
                if "InvalidParameter" in str(e): return ""
                time.sleep(5)