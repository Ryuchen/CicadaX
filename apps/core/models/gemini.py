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

# For Google AI-Studio Gemini series
from google import genai
from google.genai import types

from apps.core.models.retry import generate_with_retry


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
        parts = []
        for chunk in client.models.generate_content_stream(
                model=model,
                contents=contents,
                config=generate_content_config,
        ):
            if chunk.text is not None:
                parts.append(chunk.text)
        return "".join(parts)

    def generate(self, user_prompt, system_prompt):
        return generate_with_retry(self._generate, user_prompt, system_prompt, quota_only=True)
