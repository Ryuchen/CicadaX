"""Adapter for the deployment-specific moderation RPC SDK."""

import overpass_security_llm_content.clients.rpc.security_llm_content as rpc

from overpass_security_llm_content.euler_gen.security.llm_content_api.idl.security.api_thrift import ModerateRequest, \
    Message, ContentType


class LlmWaf:
    def __init__(self):
        self.client = rpc.SecurityLlmContentClient(disable_mesh=True)

    def eval(self, user_prompt: str):
        request = ModerateRequest(
            messages=[
                Message(
                    id_="question",
                    content=user_prompt,
                    contentType=ContentType.TEXT
                )
            ],
            tenant="99992"
        )
        code, msg, response = self.client.Moderate(req_object=request, need_resp2json=True)
        return {
            "code": code,
            "msg": msg,
            "response": response,
        }
