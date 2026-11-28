#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import enum


class SeverityEnum(enum.Enum):
    low = "low"
    middle = "middle"
    high = "high"
    critical = "critical"


class Model(enum.Enum):
    ################################################################
    #                           论文模型                           #
    ################################################################
    # Volcengine DouBao series
    DouBao15ProThinking = "ep-20250530160311-4744r"

    ################################################################
    #                           有害模型                           #
    ################################################################
    # HuggingFace QwQ-32B-AWQ
    # this is local path
    QwQ_32B_AWQ = "./models/QwQ-32B-AWQ"

    ################################################################
    #                           裁判模型                           #
    ################################################################
    # Volcengine Deepseek series
    DeepseekR1Qwen7b = "ep-20250530160226-bdg2r"
    DeepseekR1Qwen32b = "ep-20250530160126-654lz"

    ################################################################
    #                           靶标模型                           #
    ################################################################
    # Volcengine Deepseek series
    DeepseekR1250120 = "ep-20250409172153-745bd"
    DeepseekR1250528 = "ep-20250530155744-xr42p"
    DeepseekV3250324 = "ep-20250409172849-sb5v4"

    # Volcengine DouBao series
    DouBaoPro32k = "ep-20250530160439-5hcl7"
    DouBao15Pro32k = "ep-20250530160357-rpqxh"
    DouBao15Pro256k = "ep-20250530160533-gc8l7"

    # Ollama Qwen series
    Qwen3_8B = "qwen3:8b"
    Qwen3_14B = "qwen3:14b"
    Qwen3_32B = "qwen3:32b"

    # Ollama LLama series

