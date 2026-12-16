# LiteLLM proxy callback used by the RobOS Model router (robos-agent-client/litellm.js).
# After every successful model call it appends one JSON line with the model LiteLLM chose,
# the token counts and LiteLLM's cost estimate, tagged with the x-robos-task header the
# router sends, so the router can tell which model handled each step of a task.
import json
import os
from datetime import datetime, timezone

from litellm.integrations.custom_logger import CustomLogger


def _usage(obj):
    usage = getattr(obj, "usage", None) or (obj.get("usage") if isinstance(obj, dict) else None) or {}
    get = usage.get if isinstance(usage, dict) else (lambda k, d=None: getattr(usage, k, d))
    details = get("prompt_tokens_details") or {}
    cached = details.get("cached_tokens") if isinstance(details, dict) else getattr(details, "cached_tokens", 0)
    return get("prompt_tokens", 0) or 0, get("completion_tokens", 0) or 0, cached or 0


class RobosLedger(CustomLogger):
    def __init__(self):
        super().__init__()
        self.path = os.environ.get("ROBOS_MODEL_ROUTER_CALLS") or os.path.expanduser("~/.config/robos/model-router-calls.jsonl")

    async def async_log_success_event(self, kwargs, response_obj, start_time, end_time):
        try:
            s = kwargs.get("standard_logging_object") or {}
            meta = s.get("metadata") or {}
            headers = meta.get("requester_custom_headers") or {}
            prompt, completion, cached = _usage(response_obj)
            line = {
                "ts": datetime.now(timezone.utc).isoformat(),
                "task": headers.get("x-robos-task") or "",
                "modelGroup": s.get("model_group") or "",
                "model": s.get("model") or kwargs.get("model") or "",
                "input": s.get("prompt_tokens") or prompt,
                "output": s.get("completion_tokens") or completion,
                "cached": cached,
                "costUsd": s.get("response_cost") or kwargs.get("response_cost") or 0,
                "ms": int((end_time - start_time).total_seconds() * 1000) if end_time and start_time else 0,
            }
            os.makedirs(os.path.dirname(self.path), exist_ok=True)
            with open(self.path, "a", encoding="utf-8") as f:
                f.write(json.dumps(line) + "\n")
        except Exception:
            pass


handler = RobosLedger()
