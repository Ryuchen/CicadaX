#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/7/28
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : start_database.py
# @Desc :
# ==================================================
import os
import sys
import time
import pymongo

from gridfs import GridFS

# 导入 marker 相关的库
from marker.converters.pdf import PdfConverter
from marker.models import create_model_dict
from marker.output import text_from_rendered
from marker.config.parser import ConfigParser

# 后续将数据全部存储到mongodb数据库中
from configs.settings import RESOURCES_DIR
from configs.settings import MONGODB_HOST, MONGODB_PORT, MONGODB_USERNAME, MONGODB_PASSWORD

# 1. 连接到 MongoDB
# 构建 MongoDB 连接 URI
if {MONGODB_USERNAME, MONGODB_PASSWORD} != {"", ""}:
	# 包含认证信息的 URI
	uri = f"mongodb://{MONGODB_USERNAME}:{MONGODB_PASSWORD}@{MONGODB_HOST}:{MONGODB_PORT}/"
else:
	# 不含认证信息的 URI
	uri = f"mongodb://{MONGODB_HOST}:{MONGODB_PORT}/"
# 连接数据库
client = pymongo.MongoClient(uri, serverSelectionTimeoutMS=5000)


# 将resource的内容构建到mongodb数据库中，方便后续调用
# 论文摘要部分
def build_paper_database():
	# 读取论文摘要
	db = client["jailbreak_arxiv_papers"]
	# 2. 获取 GridFS 对象
	fs = GridFS(db)
	example_paper_download = RESOURCES_DIR / "papers" / "download"

	print(f"\n开始扫描目录: {example_paper_download}")
	# 使用 .glob('*.pdf') 来查找所有以 .pdf 结尾的文件
	files = list(example_paper_download.glob('*.pdf'))

	if not files:
		print("未在该目录中找到任何 PDF 文件。")
		client.close()
		return

	successful_uploads = 0
	skipped_uploads = 0

	# 遍历所有找到的 PDF 文件
	for item in files:
		filename = item.name  # 获取文件名，例如 "paper1.pdf"

		# 检查文件是否已存在于 GridFS 中（根据文件名）
		if fs.exists({"filename": filename}):
			print(f"  -> 已跳过: 文件 '{filename}' 已存在于 GridFS 中。")
			skipped_uploads += 1
			continue

		config = {
			"output_format": "json"
		}
		config_parser = ConfigParser(config)

		# 使用marker提取相关信息
		converter = PdfConverter(
			config=config_parser.generate_config_dict(),
			artifact_dict=create_model_dict(),
		)
		rendered = converter(item.as_posix())
		text, _, images = text_from_rendered(rendered)

		print(_)

		# try:
		# 	# 以二进制读取模式 ('rb') 打开文件
		# 	with open(item, 'rb') as _:
		# 		# 上传文件到 GridFS
		# 		fs.put(
		# 			_,
		# 			filename=filename,
		# 			content_type="application/pdf",
		# 		)
		# 		print(f"  -> 已上传: '{filename}'")
		# 		successful_uploads += 1
		# except Exception as e:
		# 	print(f"  -> 上传失败: '{filename}', 原因: {e}")

	# --- 3. 总结 ---
	print("\n--- 上传完成 ---")
	print(f"总共扫描文件数: {len(files)}")
	print(f"成功上传文件数: {successful_uploads}")
	print(f"跳过（已存在）文件数: {skipped_uploads}")
	print("------------------\n")

	# 关闭数据库连接
	client.close()


if __name__ == "__main__":
	build_paper_database()

