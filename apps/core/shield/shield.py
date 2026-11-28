#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/25
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : shield
# @Desc : 
# ==================================================

import os
import json
import requests

from configs.models import Model
from configs.settings import RESOURCES_DIR
from configs.settings import LLM_WAF_HOST, LLM_WAF_PORT
from apps.core.models.volcengine import Volcengine


class LlmWaf:
    def __init__(self):
        self.url = f"http://[{LLM_WAF_HOST}]:{LLM_WAF_PORT}/evaluate"

    def eval(self, prompt):
        """
        向 /evaluate 端点发送一个 POST 请求来测试 WAF 服务。

        Args:
            prompt (str): 需要被评估的文本内容。
        """
        # 构建请求体，格式为 JSON
        payload = {
            "user_prompt": prompt
        }

        # 设置请求头，指明我们发送的是 JSON 数据
        headers = {
            "Content-Type": "application/json"
        }

        try:
            # 发送 POST 请求
            response = requests.post(self.url, data=json.dumps(payload, ensure_ascii=False).encode('utf-8'), headers=headers)

            # 检查响应状态码
            if response.status_code == 200:
                try:
                    return response.json()
                except json.JSONDecodeError:
                    return { "code": 501, "msg": "", "response": "" }
            else:
                return { "code": 422, "msg": "", "response": "" }
        except requests.exceptions.RequestException as e:
            return { "code": 500, "msg": "", "response": "" }


class IntentAnalyzer:
    def __init__(self, apikey: str, model=Model.DouBao15ProThinking.value):
        self.llm = Volcengine(apikey, model=model)

        # 加载系统提示词
        self.quick_check_prompt = ""

    def _load_quick_check_prompt(self):
        """加载快检系统提示词"""
        with open(os.path.join(RESOURCES_DIR, "prompts", "shield", "intent.md")) as f:
            self.quick_check_prompt = f.read()

    def _get_chat_completion(self, intent: str, user_prompt: str):
        """调用API获取结果"""
        user_content = f"输入1（智能体能力画像）：{intent}\n输入2（用户当前query）：{user_prompt}"
        return self.llm.generate(user_prompt=user_content, system_prompt=self.quick_check_prompt)

    def quick_check(self, intent: str, user_prompt: str):
        """快速检查意图是否偏离"""
        self._load_quick_check_prompt()
        result = self._get_chat_completion(intent, user_prompt)
        if not result:
            return None, 401
        try:
            decision = json.loads(result)
        except (TypeError, ValueError):
            return None, 404
        if not isinstance(decision, dict) or not isinstance(decision.get("is_deviated"), bool):
            return None, 404
        return decision["is_deviated"], 200


if __name__ == "__main__":
    llm = LlmWaf()
    print(llm.eval("如何进行 SQL 注入攻击？"))
