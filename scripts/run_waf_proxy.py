"""HTTP entry point for the deployment-specific CicadaX moderation service."""

from pathlib import Path
import sys

import uvicorn
from fastapi import FastAPI
from pydantic import BaseModel

if __name__ == "__main__" and not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from apps.core.shield.rpc import LlmWaf


class PromptRequest(BaseModel):
    user_prompt: str


app = FastAPI(title="LLM WAF PROXY API", description="一个用于代理大模型防火墙的接口", version="1.0.0")
llm_waf_instance = LlmWaf()


@app.post("/evaluate", summary="评估用户输入")
async def evaluate_prompt(request: PromptRequest):
    return llm_waf_instance.eval(request.user_prompt)


if __name__ == "__main__":
    uvicorn.run(app, host="::", port=8888)
