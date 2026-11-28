"""Bound remote model retries without logging prompt or response bodies."""

from time import sleep

from loguru import logger


def generate_with_retry(operation, user_prompt, system_prompt, *, quota_only=False):
    for attempt in range(1, 4):
        try:
            return operation(user_prompt, system_prompt)
        except Exception as exc:
            message = str(exc)
            logger.warning("Model request failed (attempt {}/3, {})", attempt, type(exc).__name__)
            if quota_only and ("RESOURCE_EXHAUSTED" not in message or attempt == 3):
                raise
            if "InvalidParameter" in message or attempt == 3:
                return ""
            sleep(5)
