#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2019-04-09 20:13
# @Author : ryuchen
# @Site :
# @File : client.py
# @Desc :
# ==================================================

import threading

from contextlib import contextmanager
from sqlalchemy import create_engine
from sqlalchemy.engine import URL
from sqlalchemy.orm import sessionmaker, scoped_session
from sqlalchemy.exc import SQLAlchemyError

from configs.settings import MYSQL_HOST, MYSQL_PORT, MYSQL_DATABASE, MYSQL_USERNAME, MYSQL_PASSWORD

from .tables.base import Base
from .tables import *


class MySQLBase(object):
    _instance_lock = threading.Lock()

    def __new__(cls, *args, **kwargs):
        if not hasattr(MySQLBase, "_instance"):
            with MySQLBase._instance_lock:
                if not hasattr(MySQLBase, "_instance"):
                    MySQLBase._instance = object.__new__(cls)
        return MySQLBase._instance

    def __init__(self):
        dsn = URL.create(
            "mysql+mysqlconnector",
            username=MYSQL_USERNAME,
            password=MYSQL_PASSWORD,
            host=MYSQL_HOST,
            port=MYSQL_PORT,
            database=MYSQL_DATABASE,
            query={"charset": "utf8"},
        )

        if not all([MYSQL_USERNAME, MYSQL_PASSWORD]):
            raise Exception("You must set up properly MySQL username && password!")

        self.engine = create_engine(dsn, pool_recycle=3600, pool_pre_ping=True, hide_parameters=True)
        self.engine.echo = False
        self.create_tables()
        self.Session = scoped_session(sessionmaker(bind=self.engine))

    def create_tables(self):
        """Create tables."""
        try:
            Base.metadata.create_all(self.engine)
        except SQLAlchemyError as e:
            raise Exception(f"Unable to create database: {e}")

    @contextmanager
    def session_scope(self):
        """Provide a transactional scope around a series of operations."""
        session = self.Session()
        try:
            yield session
            session.commit()
        except Exception:
            session.rollback()
            raise
        finally:
            session.close()
