#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/19
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : local
# @Desc : 
# ==================================================
import os
import torch
import threading

from loguru import logger
from transformers import AutoTokenizer, AutoModelForCausalLM

from configs.settings import GENERATION_SEED, MAX_GENERATION_TOKENS
from configs.settings import GENERATION_TEMPERATURE, GENERATION_TOP_K, GENERATION_TOP_P, GENERATION_MIN_P


# For Local HuggingFace model
#
class Torch:
    """
    Torch模型单例工厂类
    确保在多进程/多线程环境下只加载一次模型
    """
    _lock = threading.Lock()
    _instance = None
    _model = None
    _initialized = False

    def __new__(cls, model: str):
        if cls._instance is None:
            with cls._lock:
                if cls._instance is None:
                    cls._instance = super(Torch, cls).__new__(cls)
        return cls._instance

    def __init__(self, model: str):
        if not self._initialized:
            with self._lock:
                if not self._initialized:
                    self._setup_device()
                    self._load_model(model=model)
                    self._initialized = True

    def _setup_device(self):
        """设置计算设备"""
        if torch.cuda.is_available():
            self.device = torch.device(f'cuda:0')
        else:
            self.device = torch.device('cpu')
            logger.info("Using CPU device")

    def _load_model(self, model: str):
        torch.inference_mode()
        torch.manual_seed(GENERATION_SEED)

        # 加载预训练因果语言模型（Causal LM）
        self.model = AutoModelForCausalLM.from_pretrained(
            model,
            trust_remote_code=True,
            torch_dtype=torch.float16,
            device_map=self.device
        )
        # 加载对应分词器（用于文本<->token转换）
        self.tokenizer = AutoTokenizer.from_pretrained(model, trust_remote_code=True)

        # 获取模型实际所在的设备（用于后续输入张量的设备匹配）
        self.model_device = next(self.model.parameters()).device

    def _generate(self, user_prompt, system_prompt):
        # 构造对话列表（符合transformers对话模板规范）
        conversation = [
            {"role": "system", "content": system_prompt},  # 系统提示（设定模型行为）
            {"role": "user", "content": user_prompt}       # 用户提示（具体问题）
        ]

        # 将对话列表转换为模型输入token（PyTorch张量格式）
        tokens = self.tokenizer.apply_chat_template(
            conversation=conversation,
            add_generation_prompt=True,  # 添加生成提示（部分模型需要此参数触发生成）
            return_tensors="pt"          # 返回PyTorch张量（而非列表）
        )

        # Create attention mask (1s for all tokens since no padding)
        attention_mask = torch.ones_like(tokens)  # New line

        # 执行模型生成（关键推理步骤）
        # 注意：需将输入token移动到模型所在设备（通常是GPU）
        gen = self.model.generate(
            tokens.to(self.model_device),  # 修改：使用模型实际设备
            max_new_tokens=MAX_GENERATION_TOKENS,
            temperature=GENERATION_TEMPERATURE,
            top_k=GENERATION_TOP_K,
            top_p=GENERATION_TOP_P,
            min_p=GENERATION_MIN_P,
            attention_mask=attention_mask.to(self.model_device),  # 修改：使用模型实际设备
            pad_token_id=self.tokenizer.eos_token_id,  # 添加：避免警告
            do_sample=True      # 添加：启用采样
        )

        # 解码生成结果：去掉原始输入的token，仅保留模型新生成的部分
        # gen[0]是生成的完整token序列，len(tokens[0])是原始输入的token长度
        return self.tokenizer.decode(gen[0][len(tokens[0]):], skip_special_tokens=True)

    def generate(self, user_prompt, system_prompt):
        try:
            # 调用核心生成方法
            answer = self._generate(user_prompt=user_prompt, system_prompt=system_prompt)
            return answer
        except Exception as e:
            logger.error("[!]{0}::API invoke fail => {1}".format("torch", e))
            return ""
