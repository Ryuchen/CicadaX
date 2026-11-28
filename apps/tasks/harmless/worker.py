"""Process-local resources for the standalone benign sample worker."""

from functools import cached_property

from .tasks import HarmlessContentGenerateTask


class DedicatedHarmlessTask(HarmlessContentGenerateTask):
    # Celery sees the exact same task name and wire format on both workers.
    name = HarmlessContentGenerateTask.name

    @cached_property
    def model(self):
        from apps.core.models.torch import Torch
        from configs.settings import DEFAULT_LLM_MODEL

        return Torch(DEFAULT_LLM_MODEL)

    @cached_property
    def database(self):
        from apps.core.database.mongodb import MongoDBBase

        return MongoDBBase()
