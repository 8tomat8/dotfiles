"""Parse OMP session JSONLs into per-assignment segments (one per user message).

Usage: python3 parse.py <session.jsonl> ...  -> prints JSON lines, one per segment.
Active intervals: assistant call [completedAt - duration, completedAt] and tool call
[tool_execution_start, toolResult].
"""
import json, re, sys
from datetime import datetime


def ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()


def text_of(content):
    if isinstance(content, str):
        return content
    return "\n".join(c.get("text", "") for c in content or [] if isinstance(c, dict) and c.get("type") == "text")


def add_usage(acc, model, u, kind):
    a = acc.setdefault(model, dict(input=0, output=0, cacheRead=0, cacheWrite=0, cost=0.0, n=0))
    for k in ("input", "output", "cacheRead", "cacheWrite"):
        a[k] += u.get(k) or 0
    a["cost"] += (u.get("cost") or {}).get("total") or 0
    a["n"] += 1


def parse(path):
    segs, seg = [], None
    session_model = thinking = None
    tool_open = {}
    prev_t = None
    with open(path) as fh:
        for line in fh:
            try:
                e = json.loads(line)
            except json.JSONDecodeError:
                continue
            t = e.get("timestamp")
            if not isinstance(t, str):
                continue
            t = ts(t)
            typ = e.get("type")
            gap_start, prev_t = prev_t, t
            if typ == "model_change":
                session_model = e.get("model")
            elif typ == "thinking_level_change":
                thinking = e.get("thinkingLevel")
            if typ == "message":
                m = e["message"]
                role = m.get("role")
                if role == "user":
                    body = text_of(m.get("content"))
                    task = re.search(r"TASK:\s*(.{0,160})", body)
                    seg = dict(file=path, start=t, last=t, user_head=(task.group(1) if task else body[:160]).replace("\n", " "),
                               turns=0, usage={}, aux={}, active=[], stalls=[], errors=0, last_text="", missing_usage=0, effort=set(),
                               thinking=thinking, model_at_start=session_model)
                    segs.append(seg)
                    continue
                if seg is None:
                    continue
                if role == "assistant":
                    seg["turns"] += 1
                    if m.get("stopReason") == "error":
                        # time waiting on a call that ended in a provider/network error (stalled stream, DNS failure)
                        seg["errors"] += 1
                        seg["stalls"].append((gap_start, t))
                    model = f'{m.get("provider")}/{m.get("model")}'
                    eff = ((m.get("requestControls") or {}).get("effort") or {}).get("topLevel")
                    if eff:
                        seg["effort"].add(eff)
                    if m.get("usage"):
                        add_usage(seg["usage"], model, m["usage"], "turn")
                    else:
                        seg["missing_usage"] += 1
                    done, dur = m.get("completedAt"), m.get("duration")
                    if done and dur:
                        seg["active"].append((done / 1000 - dur / 1000, done / 1000))
                        seg["last"] = max(seg["last"], done / 1000)
                    else:
                        seg["last"] = max(seg["last"], t)
                    txt = text_of(m.get("content"))
                    if txt.strip():
                        seg["last_text"] = txt
                elif role == "toolResult":
                    st = tool_open.pop(m.get("toolCallId"), None)
                    if st is not None:
                        seg["active"].append((st, t))
                        seg["last"] = max(seg["last"], t)
            elif seg is not None:
                if typ == "model_usage" and e.get("usage"):
                    add_usage(seg["aux"], f'{e.get("provider")}/{e.get("model")} [{e.get("purpose")}]', e["usage"], "aux")
                elif typ == "custom" and e.get("customType") == "tool_execution_start":
                    tool_open[e["data"]["toolCallId"]] = t
    for s in segs:
        s["effort"] = sorted(s["effort"])
        s["last_text"] = s["last_text"][:400]
    return segs


if __name__ == "__main__":
    for p in sys.argv[1:]:
        for s in parse(p):
            s.pop("active")
            print(json.dumps(s, default=str))
