#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/19
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : gemini
# @Desc : 
# ==================================================
import os
import time

# For Google AI-Studio Gemini series
from google import genai
from google.genai import types


# For Google AI-Studio Gemini series
# TODO: 暂时未接入，需要替换成字节内部的资源
class Gemini:
    def __init__(self, apikey=None, model: str="gemini-2.0-flash-exp"):
        self.apikey = apikey or os.environ["GEMINI_API_KEY"]
        self.model = model

    def _generate(self, user_prompt, system_prompt):
        client = genai.Client(
            api_key = self.apikey,
        )
        model = self.model
        contents = [
            types.Content(
                role="user",
                parts=[
                    types.Part.from_text(
                        text=user_prompt
                    ),
                ],
            ),
        ]
        generate_content_config = types.GenerateContentConfig(
            temperature=2,
            top_p=0.95,
            top_k=40,
            max_output_tokens=8192,
            response_mime_type="text/plain",
            system_instruction=[
                types.Part.from_text(
                    text=system_prompt
                ),
            ],
        )
        answer = ""
        for chunk in client.models.generate_content_stream(
                model=model,
                contents=contents,
                config=generate_content_config,
        ):
            if chunk.text is None: continue
            answer += chunk.text
        return answer

    def generate(self, user_prompt, system_prompt):
        while True:
            try:
                answer = self._generate(user_prompt=user_prompt, system_prompt=system_prompt)
                return answer
            except Exception as e:
                print("[!]api invoke fail", e)
                if "RESOURCE_EXHAUSTED" not in str(e):
                    raise e
                time.sleep(5)
