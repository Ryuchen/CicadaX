import os

from huggingface_hub import hf_hub_download

os.environ['HF_ENDPOINT'] = 'hf-mirror.com'

hf_hub_download(repo_id="Qwen/QwQ-32B-GGUF", filename="qwq-32b-q8_0.gguf")

