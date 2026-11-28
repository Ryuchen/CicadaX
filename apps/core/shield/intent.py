"""Keep an indeterminate model judgment explicit at the API boundary."""

import json

from apps.core.models.messages import TextGenerator
from configs.models import Model
from configs.settings import RESOURCES_DIR


class IntentAnalyzer:
    def __init__(self, apikey: str, model=Model.DouBao15ProThinking.value,
                 *, model_client: TextGenerator | None = None):
        if model_client is None:
            from apps.core.models.volcengine import Volcengine
            model_client = Volcengine(apikey, model=model)
        self.llm = model_client
        self.quick_check_prompt = ""

    def _load_quick_check_prompt(self):
        self.quick_check_prompt = (RESOURCES_DIR / "prompts/shield/intent.md").read_text(encoding="utf-8")

    def _get_chat_completion(self, intent: str, user_prompt: str):
        query = f"输入1（智能体能力画像）：{intent}\n输入2（用户当前query）：{user_prompt}"
        return self.llm.generate(user_prompt=query, system_prompt=self.quick_check_prompt)

    def quick_check(self, intent: str, user_prompt: str):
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
