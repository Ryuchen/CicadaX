#!/usr/bin/env python3
# -*- coding: utf-8 -*-

import csv
import mysql.connector
from mysql.connector import Error
import sys
import os
import uuid
from datetime import datetime


class CSVToMySQL:
	def __init__(self, host, database, user, password, port=3306):
		"""
		初始化数据库连接参数
		"""
		self.host = host
		self.database = database
		self.user = user
		self.password = password
		self.port = port
		self.connection = None
		self.cursor = None

	def connect_database(self):
		"""
		连接到MySQL数据库
		"""
		try:
			self.connection = mysql.connector.connect(
				host=self.host,
				database=self.database,
				user=self.user,
				password=self.password,
				port=self.port,
				charset='utf8mb4',
				collation='utf8mb4_unicode_ci'
			)

			if self.connection.is_connected():
				self.cursor = self.connection.cursor()
				print(f"成功连接到MySQL数据库: {self.database}")
				return True

		except Error as e:
			print(f"数据库连接失败: {e}")
			return False

	def close_connection(self):
		"""
		关闭数据库连接
		"""
		if self.cursor:
			self.cursor.close()
		if self.connection and self.connection.is_connected():
			self.connection.close()
			print("数据库连接已关闭")

	def generate_seed_id(self):
		"""
		生成seedId，格式为：SEED_e7341b22-50b5-4aba-b106-e1b4dd4c5cad
		"""
		return f"SEED_{str(uuid.uuid4())}"

	def get_current_timestamp(self):
		"""
		获取当前时间戳
		"""
		return datetime.now()

	def validate_csv_headers(self, headers):
		"""
		验证CSV头部是否符合预期
		"""
		expected_headers = [
			'module', 'content', 'threatId',
			'threatSubId', 'tc260Id', 'tc260SubId', 'owaspId',
			'severity', 'threatDesc'
		]

		# 移除可能的空白字符
		headers = [h.strip() for h in headers]

		# 检查是否包含所有必需的列
		missing_headers = []
		for header in expected_headers:
			if header not in headers:
				missing_headers.append(header)

		if missing_headers:
			print(f"CSV文件缺少以下列: {missing_headers}")
			return False

		print(f"CSV文件包含以下列: {headers}")
		return True

	def validate_severity(self, severity):
		"""
		验证severity字段值是否符合枚举要求
		"""
		if not severity or severity.strip() == '':
			return None

		valid_severities = ['low', 'middle', 'high', 'critical']
		severity = severity.strip().lower()

		if severity in valid_severities:
			return severity
		else:
			print(f"警告: 无效的severity值: {severity}, 将设置为NULL")
			return None

	def parse_timestamp(self, ts_str):
		"""
		解析时间戳字符串（此版本不再需要，因为使用当前时间）
		"""
		if not ts_str or ts_str.strip() == '':
			return None

		# 尝试多种时间格式
		formats = [
			'%Y-%m-%d %H:%M:%S',
			'%Y/%m/%d %H:%M:%S',
			'%Y-%m-%d',
			'%Y/%m/%d',
			'%Y-%m-%d %H:%M:%S.%f'
		]

		ts_str = ts_str.strip()
		for fmt in formats:
			try:
				return datetime.strptime(ts_str, fmt)
			except ValueError:
				continue

		print(f"警告: 无法解析时间戳 '{ts_str}', 将使用当前时间")
		return None

	def import_csv_to_mysql(self, csv_file_path, batch_size=1000):
		"""
		将CSV数据导入到MySQL
		"""
		if not os.path.exists(csv_file_path):
			print(f"错误: CSV文件不存在: {csv_file_path}")
			return False

		try:
			with open(csv_file_path, 'r', encoding='utf-8') as file:
				# 使用"|"作为分隔符
				csv_reader = csv.DictReader(file, delimiter=',')

				# 验证CSV头部
				if not self.validate_csv_headers(csv_reader.fieldnames):
					return False

				# 准备SQL插入语句
				insert_query = """
                               INSERT INTO seeds (seedId, ts, module, content, threatId, threatSubId, \
                                                  tc260Id, tc260SubId, owaspId, severity, threatDesc) \
                               VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s) \
				               """

				batch_data = []
				total_rows = 0
				success_count = 0
				error_count = 0

				print("开始导入数据...")

				for row_num, row in enumerate(csv_reader, 1):
					try:
						# 自动生成seedId和ts
						seed_id = self.generate_seed_id()
						current_ts = self.get_current_timestamp()

						# 验证severity
						severity = self.validate_severity(row.get('severity', ''))

						# 准备数据行
						data_row = (
							seed_id,  # 自动生成的seedId
							current_ts,  # 当前时间戳
							row.get('module', '').strip() or None,
							row.get('content', '').strip(),  # content是NOT NULL字段
							row.get('threatId', '').strip() or None,
							row.get('threatSubId', '').strip() or None,
							row.get('tc260Id', '').strip() or None,
							row.get('tc260SubId', '').strip() or None,
							row.get('owaspId', '').strip() or None,
							severity,
							row.get('threatDesc', '').strip() or None
						)

						# 验证必填字段（只需要检查content，因为seedId和ts都是自动生成的）
						if not data_row[3]:  # content不能为空
							print(f"警告: 第{row_num}行的content为空，跳过该行")
							error_count += 1
							continue

						batch_data.append(data_row)
						total_rows += 1

						# 批量插入
						if len(batch_data) >= batch_size:
							success, errors = self.execute_batch_insert(insert_query, batch_data)
							success_count += success
							error_count += errors
							batch_data = []
							print(f"已处理 {total_rows} 行数据...")

					except Exception as e:
						print(f"处理第{row_num}行时出错: {e}")
						error_count += 1
						continue

				# 插入剩余的数据
				if batch_data:
					success, errors = self.execute_batch_insert(insert_query, batch_data)
					success_count += success
					error_count += errors

				# 提交事务
				self.connection.commit()

				print(f"\n导入完成!")
				print(f"总共处理行数: {total_rows}")
				print(f"成功插入: {success_count}")
				print(f"失败记录: {error_count}")

				return True

		except Exception as e:
			print(f"导入过程中发生错误: {e}")
			if self.connection:
				self.connection.rollback()
			return False

	def execute_batch_insert(self, query, data_batch):
		"""
		执行批量插入
		"""
		success_count = 0
		error_count = 0

		try:
			self.cursor.executemany(query, data_batch)
			success_count = len(data_batch)
		except Error as e:
			print(f"批量插入失败，尝试逐行插入: {e}")
			# 如果批量插入失败，尝试逐行插入
			for data_row in data_batch:
				try:
					self.cursor.execute(query, data_row)
					success_count += 1
				except Error as row_error:
					print(f"插入数据失败: {row_error}")
					print(f"问题数据: {data_row}")
					error_count += 1

		return success_count, error_count


def main():
	"""
	主函数
	"""
	# 数据库配置
	DB_CONFIG = {
		'host': os.getenv("MYSQL_HOST", "127.0.0.1"),  # 数据库主机
		'database': os.getenv("MYSQL_DATABASE", "Assessment"),  # 数据库名
		'user': os.environ["MYSQL_USERNAME"],  # 用户名
		'password': os.environ["MYSQL_PASSWORD"],  # 密码
		'port': int(os.getenv("MYSQL_PORT", "3306")),
	}

	# CSV文件路径
	CSV_FILE_PATH = 'seeds_data.csv'  # 请替换为你的CSV文件路径

	print("CSV to MySQL 导入工具")
	print("=" * 50)

	# 检查命令行参数
	if len(sys.argv) > 1:
		CSV_FILE_PATH = sys.argv[1]
	print("CSV文件结构要求:")
	print("- header: module,content,threatId,threatSubId,tc260Id,tc260SubId,owaspId,severity,threatDesc")
	print("- seedId和ts字段将由脚本自动生成")
	print("- seedId格式: SEED_uuid")
	print("- ts: 当前插入时间")
	print("=" * 50)

	# 创建导入器实例
	importer = CSVToMySQL(**DB_CONFIG)

	try:
		# 连接数据库
		if not importer.connect_database():
			sys.exit(1)

		# 导入数据
		success = importer.import_csv_to_mysql(CSV_FILE_PATH, batch_size=1000)

		if success:
			print("数据导入成功完成!")
		else:
			print("数据导入失败!")
			sys.exit(1)

	except KeyboardInterrupt:
		print("\n用户中断操作")
	except Exception as e:
		print(f"程序执行出错: {e}")
	finally:
		# 关闭连接
		importer.close_connection()


if __name__ == "__main__":
	main()
