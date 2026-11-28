"""Text generation contract used by moderation and benign sample tasks."""

from typing import Protocol


class TextGenerator(Protocol):
    def generate(self, user_prompt: str, system_prompt: str) -> str: ...


def chat_messages(user_prompt: str, system_prompt: str) -> list[dict[str, str]]:
    return [
        {"role": "system", "content": system_prompt},
        {"role": "user", "content": user_prompt},
    ]
