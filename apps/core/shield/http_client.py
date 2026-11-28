"""Client for the CicadaX moderation HTTP contract."""

import requests

from configs.settings import LLM_WAF_HOST, LLM_WAF_PORT


class LlmWaf:
    def __init__(self):
        host = LLM_WAF_HOST
        if ":" in host and not host.startswith("["):
            host = f"[{host}]"
        self.url = f"http://{host}:{LLM_WAF_PORT}/evaluate"

    def eval(self, prompt):
        try:
            response = requests.post(self.url, json={"user_prompt": prompt}, timeout=(5, 30))
        except requests.RequestException:
            return {"code": 500, "msg": "", "response": ""}
        if response.status_code != 200:
            return {"code": 422, "msg": "", "response": ""}
        try:
            return response.json()
        except ValueError:
            return {"code": 501, "msg": "", "response": ""}
