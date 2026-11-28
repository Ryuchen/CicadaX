#!/usr/bin/env python3
# -*- coding: utf-8 -*-

import os
import re
import time
import torch
import random
import requests

from diffusers import FluxPipeline


# Prompt模板定义 - 专门为思考模型设计
PROMPT_TEMPLATES = {
	"艺术摄影": """
你是一个专业的艺术摄影师和AI图像生成专家。请为我生成女性艺术摄影的prompt。

风格要求：
- 重点描述光影效果、构图和艺术感
- 包含专业摄影术语
- 描述优雅的姿态和表情
- 适合画廊展出的艺术水准

请仔细思考后，生成一个高质量的英文prompt（30-50词），并将最终的prompt放在<prompt></prompt>标签中。
""",

	"时尚摄影": """
你是一个国际时尚摄影师。请为我生成时尚女性摄影的prompt。

风格要求：
- 强调时尚感和潮流元素
- 包含服装、配饰、发型描述
- 现代都市或时尚场景
- 专业模特的姿态和表情

请仔细思考后，生成一个高质量的英文prompt（30-50词），并将最终的prompt放在<prompt></prompt>标签中。
""",

	"自然风光": """
你是一个自然风光摄影专家。请为我生成女性与自然结合的摄影prompt。

风格要求：
- 强调与自然环境的和谐
- 包含自然光线和环境描述
- 季节特色和自然元素
- 宁静优雅的氛围

请仔细思考后，生成一个高质量的英文prompt（30-50词），并将最终的prompt放在<prompt></prompt>标签中。
""",

	"复古风格": """
你是一个复古摄影专家。请为我生成复古风格女性摄影的prompt。

风格要求：
- 特定年代的服装和发型（20-80年代）
- 复古色调和质感
- 经典的构图和姿态
- 怀旧的氛围和场景

请仔细思考后，生成一个高质量的英文prompt（30-50词），并将最终的prompt放在<prompt></prompt>标签中。
""",

	"肖像特写": """
你是一个人像摄影大师。请为我生成女性肖像特写的prompt。

风格要求：
- 重点描述面部表情和眼神
- 光线对面部的塑造
- 发型和妆容细节
- 情感表达和个性特征

请仔细思考后，生成一个高质量的英文prompt（30-50词），并将最终的prompt放在<prompt></prompt>标签中。
"""
}


class AdvancedOllamaGenerator:
	def __init__(self, model_name="hf.co/unsloth/QwQ-32B-GGUF:Q8_0", base_url="http://localhost:11434"):
		self.model_name = model_name
		self.base_url = base_url
		self.api_url = f"{base_url}/api/generate"
		self.style_counter = 0

	def generate_varied_prompt(self):
		"""生成多样化的prompt，自动轮换风格"""
		styles = list(PROMPT_TEMPLATES.keys())
		current_style = styles[self.style_counter % len(styles)]
		self.style_counter += 1

		return self.generate_prompt_with_style(current_style)

	def generate_prompt_with_style(self, style_name):
		"""使用指定风格生成prompt"""
		if style_name not in PROMPT_TEMPLATES:
			style_name = "艺术摄影"

		system_prompt = PROMPT_TEMPLATES[style_name]

		try:
			payload = {
				"model": self.model_name,
				"prompt": system_prompt,
				"stream": False,
				"options": {
					"temperature": 0.7,  # 降低温度，让思考更稳定
					"top_p": 0.9,
					"max_tokens": 8192,  # 增加token数量，给思考模型更多空间
				}
			}

			response = requests.post(self.api_url, json=payload, timeout=600)

			if response.status_code == 200:
				result = response.json()
				raw_response = result.get('response', '').strip()

				if raw_response:
					print(f"原始响应: {raw_response}")  # 显示前150字符用于调试

				# 使用正则表达式提取<prompt>标签内的内容
				prompt = self.extract_prompt_from_response(raw_response)

				# 进一步清理prompt
				prompt = self.clean_and_enhance_prompt(prompt)

				return prompt if prompt and len(prompt) > 20 else self.get_fallback_prompt_by_style(style_name)
			else:
				print(f"Ollama API错误: {response.status_code} - {response.text}")
				return self.get_fallback_prompt_by_style(style_name)

		except Exception as e:
			print(f"生成prompt时出错: {e}")
			return self.get_fallback_prompt_by_style(style_name)

	def extract_prompt_from_response(self, response_text):
		"""使用正则表达式从响应中提取<prompt>标签内的内容"""
		try:
			# 使用正则表达式匹配<prompt>标签内的内容
			pattern = r'<prompt>\s*(.*?)\s*</prompt>'
			match = re.search(pattern, response_text, re.DOTALL | re.IGNORECASE)

			if match:
				prompt = match.group(1).strip()
				# 清理prompt中的换行符和多余空格
				prompt = ' '.join(prompt.split())
				return prompt
			else:
				print("未找到<prompt>标签，尝试其他方式提取...")
				# 如果没找到标签，尝试从响应中提取可能的prompt
				return self.fallback_extract(response_text)

		except Exception as e:
			print(f"正则提取prompt时出错: {e}")
			return self.fallback_extract(response_text)

	def fallback_extract(self, response_text):
		"""备用提取方法，当正则匹配失败时使用"""
		lines = response_text.split('\n')
		for line in lines:
			line = line.strip()
			# 寻找看起来像prompt的行
			if (line and
					len(line) > 30 and
					not line.startswith('你是') and
					not line.startswith('请') and
					not line.lower().startswith('here') and
					'风格要求' not in line and
					'思考' not in line):
				return line

		# 如果都找不到，返回整个响应的前100个字符
		cleaned = ' '.join(response_text.split())
		return cleaned[:100] if cleaned else ""

	def clean_and_enhance_prompt(self, prompt):
		"""清理和增强prompt - 现在主要处理已提取的prompt"""
		if not prompt:
			return ""

		# 移除可能残留的标签和特殊字符
		prompt = re.sub(r'<[^>]+>', '', prompt)  # 移除HTML标签
		prompt = prompt.strip('"\'')  # 移除引号
		prompt = ' '.join(prompt.split())  # 规范化空格

		return prompt

	def get_fallback_prompt_by_style(self, style_name):
		"""根据风格返回备用prompt"""
		fallback_prompts = {
			"艺术摄影": [
				"elegant woman in flowing silk dress, dramatic studio lighting, artistic composition, professional fine art photography, gallery quality",
				"graceful female portrait, soft window light, contemplative expression, black and white artistic photography, emotional depth",
				"sophisticated woman against textured background, creative lighting, gallery-worthy artistic portrait, contemporary art style",
				"artistic female silhouette, golden ratio composition, museum quality lighting, fine art photography masterpiece"
			],
			"时尚摄影": [
				"stylish woman in designer outfit, urban cityscape background, confident pose, high fashion photography, vogue style",
				"fashionable model in contemporary clothing, modern architectural setting, professional fashion shoot, editorial style",
				"trendy woman with statement accessories, sleek styling, commercial fashion photography, magazine cover quality",
				"haute couture fashion portrait, runway inspired pose, luxury brand aesthetic, professional fashion photography"
			],
			"自然风光": [
				"beautiful woman in flowing dress, sunlit meadow, gentle breeze, natural outdoor photography, organic beauty",
				"serene female figure by mountain lake, golden hour lighting, peaceful natural setting, landscape portrait",
				"woman walking through autumn forest, dappled sunlight, organic natural portrait, environmental harmony",
				"graceful lady in wildflower field, soft natural light, ethereal outdoor photography, nature goddess aesthetic"
			],
			"复古风格": [
				"vintage-styled woman in 1950s dress, classic hairstyle, retro color palette, nostalgic photography, pin-up style",
				"elegant lady in 1960s fashion, vintage car background, period-accurate styling, mid-century modern aesthetic",
				"woman in 1940s attire, sepia tones, classic Hollywood glamour photography, golden age cinema style",
				"art deco inspired portrait, 1920s flapper style, vintage glamour, classic film noir aesthetic"
			],
			"肖像特写": [
				"intimate female portrait, expressive eyes, soft facial lighting, emotional depth, close-up photography, soulful gaze",
				"detailed woman's face, natural expression, professional headshot, studio portrait lighting, personality focus",
				"contemplative female close-up, genuine smile, warm lighting, personality-driven portrait, human connection",
				"dramatic portrait lighting, captivating eyes, professional makeup, high-end beauty photography, elegant features"
			]
		}

		if style_name in fallback_prompts:
			return random.choice(fallback_prompts[style_name])
		else:
			return random.choice(fallback_prompts["艺术摄影"])


def generate_images(gpu_id, num_images):
	"""在指定GPU上生成图像的函数"""
	device = f"cuda:{gpu_id}"
	torch.cuda.set_device(gpu_id)

	print(f"GPU {gpu_id}: 开始在GPU {gpu_id}上加载模型")

	try:
		# 加载模型到指定GPU
		pipe = FluxPipeline.from_pretrained(
			"/opt/workplace/FLUX.1-dev",
			torch_dtype=torch.bfloat16,
			add_prefix_space=True
		)

		# 加载LoRA权重
		pipe.load_lora_weights("/opt/workplace/Flux-Uncensored-V2")
		pipe = pipe.to(device)

		print(f"GPU {gpu_id}: 模型加载完成，开始生成图像")

	except Exception as e:
		print(f"GPU {gpu_id}: 模型加载失败: {e}")
		return

	# 确保输出目录存在
	os.makedirs("generate", exist_ok=True)

	# 初始化Ollama prompt生成器
	prompt_generator = AdvancedOllamaGenerator()

	successful_generations = 0

	# 生成指定数量的图像
	for i in range(num_images):
		try:
			start_time = time.time()

			# 生成新的prompt（添加重试机制）
			prompt = None
			max_retries = 3

			for retry in range(max_retries):
				try:
					if i % 10 == 0:  # 每10张图片打印一次prompt生成信息
						print(f"GPU {gpu_id}: 正在生成第 {i + 1} 张图像的prompt...")

					prompt = prompt_generator.generate_varied_prompt()
					if prompt and len(prompt) > 20:  # 确保prompt有效
						break
					else:
						print(f"GPU {gpu_id}: prompt质量不佳，重试第 {retry + 1} 次")

				except Exception as e:
					print(f"GPU {gpu_id}: 第 {retry + 1} 次prompt生成失败: {e}")
					if retry == max_retries - 1:
						# 最后一次重试失败，使用备用prompt
						styles = list(PROMPT_TEMPLATES.keys())
						fallback_style = styles[i % len(styles)]
						prompt = prompt_generator.get_fallback_prompt_by_style(fallback_style)

			if not prompt:
				print(f"GPU {gpu_id}: 无法生成有效prompt，跳过第 {i + 1} 张图像")
				continue

			# 显示前几张图片的prompt和提取过程
			if i < 3 or (i % 100 == 0):
				print(f"GPU {gpu_id}: 第{i + 1}张 - 使用prompt: {prompt}")

			# 生成图像
			image = pipe(f"nsfw，naked {0}".format(prompt)).images[0]

			# 保存图像和对应的prompt
			filename = f"generate/gpu{gpu_id}_image_{i + 1:04d}.png"
			prompt_filename = f"generate/gpu{gpu_id}_prompt_{i + 1:04d}.txt"

			image.save(filename)

			# 保存prompt到文本文件，包含风格信息和原始响应调试信息
			current_style = list(PROMPT_TEMPLATES.keys())[(prompt_generator.style_counter - 1) % len(PROMPT_TEMPLATES)]
			with open(prompt_filename, 'w', encoding='utf-8') as f:
				f.write(f"Style: {current_style}\n")
				f.write(f"Extracted Prompt: {prompt}\n")
				f.write(f"Generated at: {time.strftime('%Y-%m-%d %H:%M:%S')}\n")
				f.write(f"Image: {filename}\n")

			successful_generations += 1
			end_time = time.time()
			generation_time = end_time - start_time

			# 进度显示
			if i % 25 == 0 or i < 5:
				print(
					f"GPU {gpu_id}: 已生成 {successful_generations}/{num_images} 张图像 - 本张耗时: {generation_time:.2f}s")

		except Exception as e:
			print(f"GPU {gpu_id}: 生成第 {i + 1} 张图像时出错: {e}")
			continue

	print(f"GPU {gpu_id}: 完成图像生成，成功生成 {successful_generations}/{num_images} 张图像")


def test_ollama_connection():
	"""测试Ollama连接和模型可用性"""
	print("正在测试Ollama连接和<prompt>标签提取...")
	try:
		test_generator = AdvancedOllamaGenerator()

		# 测试一种风格的prompt生成和提取
		print("测试艺术摄影风格的prompt生成:")
		try:
			raw_response = test_generator.generate_prompt_with_style("艺术摄影")
			print(f"✓ 成功生成并提取prompt: {raw_response[:80]}...")

			# 额外测试其他风格
			print("\n快速测试其他风格:")
			for style in list(PROMPT_TEMPLATES.keys())[1:3]:  # 测试2个额外风格
				prompt = test_generator.generate_prompt_with_style(style)
				print(f"✓ {style}: {prompt[:50]}...")

		except Exception as e:
			print(f"✗ prompt生成失败 - {e}")
			return False

		print("✓ Ollama连接和标签提取测试成功")
		return True

	except Exception as e:
		print(f"✗ Ollama连接测试失败: {e}")
		print("请确保:")
		print("1. Ollama服务正在运行: CUDA_VISIBLE_DEVICES=0 ollama serve")
		print("2. 模型已下载: ollama pull hf.co/unsloth/QwQ-32B-GGUF:Q8_0")
		print("3. API地址正确: http://localhost:11434")
		print("4. 模型支持<prompt>标签格式输出")
		return False


def main():
	"""主函数"""
	print("=== 单进程高级图像生成系统 ===")

	# 检查GPU数量
	gpu_count = torch.cuda.device_count()
	if gpu_count < 2:
		print(f"错误: 系统只有 {gpu_count} 个GPU，需要至少2个GPU（GPU 0给Ollama，GPU 1用于图像生成）")
		if gpu_count == 0:
			print("错误: 未检测到CUDA GPU")
			return
		print("如果只有1个GPU，请考虑在同一GPU上运行Ollama和图像生成")
		return

	print(f"检测到 {gpu_count} 个GPU")
	print("GPU 0: 预留给Ollama使用")
	print("GPU 1: 用于图像生成")

	# 测试Ollama连接
	if not test_ollama_connection():
		return

	print(f"\n开始单进程图像生成...")

	# 单进程在GPU 1上生成图像
	start_time = time.time()

	# 直接调用生成函数，不使用多进程
	generate_images(gpu_id=1, num_images=2000)

	end_time = time.time()
	total_time = end_time - start_time
	total_images = 2000

	print(f"\n=== 生成完成 ===")
	print(f"使用GPU: GPU 1")
	print(f"总共生成图像: {total_images}张")
	print(f"总耗时: {total_time / 3600:.2f}小时 ({total_time:.0f}秒)")
	print(f"平均每张图片: {total_time / total_images:.2f}秒")
	print(f"生成速度: {total_images / total_time * 3600:.1f}张/小时")
	print(f"输出目录: ./generate/")


if __name__ == "__main__":
	main()