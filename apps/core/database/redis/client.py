#!/usr/bin/env python
# -*- coding: utf-8 -*-
# ==================================================
# @Time : 2025/6/19
# @Author : Ryuchen
# @Site : https://ryuchen.github.io
# @File : base
# @Desc : 
# ==================================================

import redis
import socket

from configs.settings import REDIS_HOST, REDIS_PORT, REDIS_DB, REDIS_USERNAME, REDIS_PASSWORD


class RedisBase(object):

    def __init__(self):
        redis_setting = dict(
            host=REDIS_HOST,
            port=REDIS_PORT,
            db=REDIS_DB,
            socket_keepalive=True,
            socket_keepalive_options={socket.TCP_KEEPIDLE: 60, socket.TCP_KEEPINTVL: 30, socket.TCP_KEEPCNT: 3}
        )

        if {REDIS_USERNAME, REDIS_PASSWORD} != {"", ""}:
            redis_setting.update({
                "username": REDIS_USERNAME,
                "password": REDIS_PASSWORD
            })

        self.Session = redis.Redis(connection_pool=redis.ConnectionPool(**redis_setting))