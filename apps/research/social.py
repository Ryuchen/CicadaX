"""Archive recent public X post IDs for each curriculum branch."""

import json
import os
import re
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

from .knowledge import AI_FOR_SECURITY, AI_TERMS, SCOPES, branches


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def alternatives(terms):
    return "(" + " OR ".join(f'"{term}"' for term in terms) + ")"


def collect_x(groups):
    token = os.environ.get("X_BEARER_TOKEN", "").strip()
    opener = build_opener(NoRedirect())
    blocked = None
    for track, name, _, _, terms in branches():
        parts = [alternatives(SCOPES[track]), alternatives(terms)]
        if track == AI_FOR_SECURITY:
            parts.append(alternatives(AI_TERMS))
        query = " ".join(parts)
        result = {"query": query, "status": "not_configured", "ids": []}
        groups[track][name]["x_recent"] = result
        if not token:
            continue
        if blocked:
            result["status"] = blocked
            continue
        params = urlencode({"query": query + " -is:retweet", "sort_order": "recency", "max_results": 10})
        request = Request("https://api.x.com/2/tweets/search/recent?" + params,
                          headers={"Authorization": f"Bearer {token}"})
        try:
            with opener.open(request, timeout=15) as response:
                data = json.load(response)
            ids = [p["id"] for p in data.get("data", [])]
            if not isinstance(data.get("meta", {}).get("result_count"), int) or not all(
                    isinstance(i, str) and re.fullmatch(r"[0-9]{1,20}", i) for i in ids):
                raise ValueError("Invalid search response")
            result.update(status="ok", ids=list(dict.fromkeys(ids)))
        except HTTPError as exc:
            if exc.code in (401, 402, 403, 429):
                blocked = "rate_limited" if exc.code == 429 else "access_unavailable"
            result["status"] = blocked or "unavailable"
        except (OSError, ValueError, KeyError, TypeError):
            result["status"] = "unavailable"
