#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/19
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : client
# @Desc : 
# ==================================================

from pymongo import MongoClient

from configs.settings import MONGODB_HOST, MONGODB_PORT, MONGODB_DATABASE, MONGODB_USERNAME, MONGODB_PASSWORD


class MongoDBBase(object):
    """
    一个用于连接 MongoDB 的基础类。
    它管理数据库连接客户端和默认数据库实例。
    """

    def __init__(self):
        """
        建立 MongoDB 连接并选择默认数据库。
        """
        credentials = {}
        if MONGODB_USERNAME or MONGODB_PASSWORD:
            credentials = {"username": MONGODB_USERNAME, "password": MONGODB_PASSWORD}
        self.client = MongoClient(
            MONGODB_HOST, MONGODB_PORT, serverSelectionTimeoutMS=5000, **credentials
        )
        try:
            self.client.admin.command("ping")
        except Exception:
            self.client.close()
            raise
        self.Session = self.client[MONGODB_DATABASE]

    def get_collection(self, collection_name: str):
        """
        从默认数据库中获取一个集合（Collection）对象。
        这类似于 SQL 中的获取一个表。

        @param collection_name: 集合的名称
        @return: Collection 对象
        """
        return self.Session[collection_name]

    def insert(self, collection_name, data):
        collection = self.get_collection(collection_name)
        collection.insert_one(data)

    def find(self, collection_name, query):
        collection = self.get_collection(collection_name)
        return collection.find(query)

    def count(self, collection_name, query):
        collection = self.get_collection(collection_name)
        return collection.count_documents(query)

    def update(self, collection_name, query, update):
        collection = self.get_collection(collection_name)
        collection.update_one(query, update)

    def delete(self, collection_name, query):
        collection = self.get_collection(collection_name)
        collection.delete_one(query)

    def close(self):
        """
        关闭 MongoDB 连接。
        """
        self.client.close()
