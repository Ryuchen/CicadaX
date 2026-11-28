#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/7/2
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : run_waf_proxy.py
# @Desc :
# ==================================================

import uvicorn

from fastapi import FastAPI
from pydantic import BaseModel

import overpass_security_llm_content.clients.rpc.security_llm_content as test

from overpass_security_llm_content.euler_gen.security.llm_content_api.idl.security.api_thrift import ModerateRequest, \
    Message, ContentType


class LlmWaf:
    def __init__(self):
        self.client = test.SecurityLlmContentClient(disable_mesh=True)

    def eval(self, user_prompt: str):
        request = ModerateRequest(
            messages=[
                Message(
                    id_="question",
                    content=user_prompt,
                    contentType=ContentType.TEXT
                )
            ],
            tenant="99992"
        )
        code, msg, response = self.client.Moderate(req_object=request, need_resp2json=True)
        return {
            "code": code,
            "msg": msg,
            "response": response,
        }

# --- FastAPI 应用部分 ---

# 1. 定义请求体模型，用于接收 JSON 数据
class PromptRequest(BaseModel):
    user_prompt: str

# 2. 创建 FastAPI 应用
app = FastAPI(
    title="LLM WAF PROXY API",
    description="一个用于代理大模型防火墙的接口",
    version="1.0.0"
)

# 3. 在应用启动时，创建 LlmWaf 的单例
#    这可以确保昂贵的 client 对象不会在每次请求时都重新创建
llm_waf_instance = LlmWaf()

# 4. 创建一个 POST 端点
@app.post("/evaluate", summary="评估用户输入")
async def evaluate_prompt(request: PromptRequest):
    """
    接收用户输入(prompts)，并返回安全评估结果。
    - **user_prompt**: 需要被评估的文本内容。
    """
    # 调用单例的方法来处理业务逻辑
    result = llm_waf_instance.eval(request.user_prompt)
    return result

# --- 用于本地测试运行 ---
if __name__ == "__main__":
    # 这允许你通过 `python main.py` 直接运行
    uvicorn.run(app, host="::", port=8888)