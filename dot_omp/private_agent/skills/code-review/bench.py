"""Benchmark one /code-review run against the PR comments the user wrote on the same head.

bench.py --run-dir DIR --rev REV --pr N --head SHA --history DIR [--out pairs.md]
Prints the recall table per label and the cost and time table; --out writes each comment beside its nearest finding.
"""
import argparse
import json
import re
import sys
from pathlib import Path

from parse import add_usage, parse, ts


def expected(history_dir: Path, pr: int, head: str) -> list[dict]:
    """Top-level inline comments of the PR with original_commit_id == head, label (label_manual, else label_llm) != "Q"."""
    labels = {r["id"]: r for r in map(json.loads, (history_dir / "labels.jsonl").read_text().splitlines())}
    comments = []
    for line in (history_dir / "inline.jsonl").read_text().splitlines():
        comment = json.loads(line)
        if (comment["in_reply_to_id"] is None and comment["pull_request_url"].endswith(f"/pulls/{pr}")
                and comment["original_commit_id"].startswith(head)):
            label = labels.get(comment["id"], {})
            comment["label"] = label.get("label_manual") or label.get("label_llm")
            if comment["label"] != "Q":
                comments.append(comment)
    return comments


def findings(review_md: Path) -> list[dict]:
    """C2 findings of any review.md, old or new: n, title, path, line_start, line_end, priority, status, evidence."""
    text = re.split(r"\n## (?:Rejected|Verdict)\n", review_md.read_text(), maxsplit=1)[0]
    rows = []
    for block in re.split(r"^### ", text, flags=re.M)[1:]:
        head, _, body = block.partition("\n")
        title = re.match(r"F(\d+):\s*(.*)", head)
        if not title:
            continue
        fields = dict(re.findall(r"^- (\w+): (.*)$", body, re.M))
        file = re.match(r"(\S+?):(\d+)(?:-(\d+))?", fields.get("file", ""))
        path = file.group(1) if file else (fields.get("file") or "").split(" ")[0] or None
        line_start = int(file.group(2)) if file else None
        rows.append(dict(n=int(title.group(1)), title=title.group(2).strip(), path=path, line_start=line_start,
                         line_end=int(file.group(3)) if file and file.group(3) else line_start,
                         priority=fields.get("priority"), status=(fields.get("status") or "").split(" ")[0] or None,
                         evidence=fields.get("evidence")))
    return rows


def candidates(rev_dir: Path) -> list[dict]:
    """candidates.jsonl rows; [] when the file is absent (old runs)."""
    path = rev_dir / "candidates.jsonl"
    return [json.loads(line) for line in path.read_text().splitlines() if line.strip()] if path.exists() else []


def located(comment: dict, path: str, line_start: int | None, line_end: int | None, slack: int = 10) -> bool:
    """Same path and original_line within slack of the range; a comment on line 1 or a null line matches the path."""
    line = comment["original_line"]
    if comment["path"] != path:
        return False
    if line in (None, 1) or line_start is None:
        return True
    return line_start - slack <= line <= (line_end or line_start) + slack


def union(intervals):
    out = []
    for a, b in sorted(tuple(x) for x in intervals):
        if out and a <= out[-1][1]:
            out[-1][1] = max(out[-1][1], b)
        else:
            out.append([a, b])
    return out


def coordinator(session: Path, start: float, end: float) -> dict:
    """The coordinator's assistant turns and model_usage events between start and end, as one parse() segment.
    The coordinator session spans every review of a crew run, so a per-user-message segment would bill one
    review with its neighbours' turns."""
    seg = dict(usage={}, aux={}, active=[])
    for line in session.open():
        try:
            e = json.loads(line)
        except json.JSONDecodeError:
            continue
        t = e.get("timestamp")
        if not isinstance(t, str) or not start <= ts(t) <= end:
            continue
        if e.get("type") == "message" and e["message"].get("role") == "assistant" and e["message"].get("usage"):
            m = e["message"]
            add_usage(seg["usage"], f'{m.get("provider")}/{m.get("model")}', m["usage"], "turn")
        elif e.get("type") == "model_usage" and e.get("usage"):
            add_usage(seg["aux"], f'{e.get("provider")}/{e.get("model")} [{e.get("purpose")}]', e["usage"], "aux")
    return seg


def cost(run_dir: Path, rev: str) -> dict:
    """Per model and per wave: calls, tokens, $ and active time, from parse.parse() over the job sessions
    (`session:` lines of <run_dir>/<rev>-*.report.md), this review's scouts (<coordinator session dir>/ScP<phase>*.jsonl,
    <phase> = the n of <rev>'s -p<n>) and the coordinator session (crew.env COORD_SESSION_PATH) between start.txt and
    end.txt (else the last job event); `find` calls per model; wall = start.txt → last job event."""
    sessions = {}  # session path -> wave fallback (the job name without the <rev>- prefix)
    for report in sorted(run_dir.glob(f"{rev}-*.report.md")):
        for session in re.findall(r"^\W*session:\s*(\S+\.jsonl)", report.read_text(), re.M):
            sessions.setdefault(session, report.name[len(rev) + 1:-len(".report.md")])
    env = dict(line.split("=", 1) for line in (run_dir / "crew.env").read_text().splitlines() if "=" in line)
    coord_session = Path(env["COORD_SESSION_PATH"])
    phase = re.search(r"-p(\d+)$", rev).group(1)
    for session in sorted(coord_session.with_suffix("").glob(f"ScP{phase}*.jsonl")):
        if re.match(rf"ScP{phase}[A-Z]", session.name):  # ScP1… is not ScP12…
            sessions[str(session)] = "W1"
    segments, missing = [], []
    for session, job in sessions.items():
        if not Path(session).exists():
            missing.append(session)
            continue
        for seg in parse(session):
            wave = re.search(r"\bwave (W\d+)", seg["user_head"])
            segments.append((wave.group(1) if wave else job, seg))
    start = (run_dir / rev / "start.txt").stat().st_mtime
    last = max((seg["last"] for _, seg in segments), default=start)
    end_txt = run_dir / rev / "end.txt"
    segments.append(("coordinator", coordinator(coord_session, start, end_txt.stat().st_mtime if end_txt.exists() else last)))
    waves, find = {}, {}
    for wave, seg in segments:
        w = waves.setdefault(wave, dict(active=[], usage={}))
        w["active"] += seg["active"]
        for model, u in {**seg["usage"], **seg["aux"]}.items():
            d = w["usage"].setdefault(model, dict(input=0, output=0, cacheRead=0, cacheWrite=0, cost=0.0, n=0))
            for k in d:
                d[k] += u[k]
            if model.endswith(" [find]"):
                find[model[:-len(" [find]")]] = find.get(model[:-len(" [find]")], 0) + u["n"]
    for w in waves.values():
        w["active"] = sum(b - a for a, b in union(w["active"]))
    return dict(wall=last - start, waves=waves, find=find, missing=missing)


def main(argv: list[str]) -> int:
    """bench.py --run-dir DIR --rev REV --pr N --head SHA --history DIR [--out pairs.md]
    Prints the recall table per label (expected · located by a candidate · located by an agreed finding),
    the cost and time table, and writes pairs.md: each comment beside its nearest finding, with an empty `same:` cell."""
    ap = argparse.ArgumentParser()
    ap.add_argument("--run-dir", type=Path, required=True)
    ap.add_argument("--rev", required=True)
    ap.add_argument("--pr", type=int, required=True)
    ap.add_argument("--head", required=True)
    ap.add_argument("--history", type=Path, required=True)
    ap.add_argument("--out", type=Path)
    args = ap.parse_args(argv)
    rev_dir = args.run_dir / args.rev
    comments = expected(args.history, args.pr, args.head)
    all_findings = findings(rev_dir / "review.md")
    agreed = [f for f in all_findings if f["status"] == "agreed"]
    all_candidates = candidates(rev_dir)

    print(f"# bench {args.rev} · PR #{args.pr} · head {args.head}\n")
    print(f"- comments expected: {len(comments)} · findings: {len(all_findings)} (agreed {len(agreed)}) · "
          f"candidates: {len(all_candidates) if (rev_dir / 'candidates.jsonl').exists() else 'none (no candidates.jsonl)'}\n")
    print("## Recall (located, slack 10 lines)\n")
    print("| label | expected | located by a candidate | located by an agreed finding |\n|---|---|---|---|")
    recall = {}
    for comment in comments:
        r = recall.setdefault(comment["label"] or "none", [0, 0, 0])
        r[0] += 1
        r[1] += any(located(comment, c["path"], c["line"], c["line"]) for c in all_candidates)
        r[2] += any(located(comment, f["path"], f["line_start"], f["line_end"]) for f in agreed)
    for label, r in sorted(recall.items()) + [("total", [sum(r[i] for r in recall.values()) for i in range(3)])]:
        print(f"| {label} | {r[0]} | {r[1]} | {r[2]} |")

    c = cost(args.run_dir, args.rev)
    print(f"\n## Cost and time\n\n- wall (start.txt → last job event): {c['wall'] / 60:.0f} min")
    if c["missing"]:
        print(f"- sessions missing: {', '.join(c['missing'])}")
    print("\n| wave | model | calls | tokens | $ | wave active min |\n|---|---|---|---|---|---|")
    total = 0.0
    for wave, w in sorted(c["waves"].items()):
        for model, u in sorted(w["usage"].items()):
            total += u["cost"]
            tokens = u["input"] + u["output"] + u["cacheRead"] + u["cacheWrite"]
            print(f"| {wave} | {model} | {u['n']} | {tokens:,} | {u['cost']:.2f} | {w['active'] / 60:.1f} |")
    print(f"| total | | | | {total:.2f} | |")
    print("\n## `find` calls per model\n\n| model | calls |\n|---|---|")
    for model, n in sorted(c["find"].items()):
        print(f"| {model} | {n} |")
    if not c["find"]:
        print("| none | 0 |")

    if args.out:
        out = [f"# pairs {args.rev} · PR #{args.pr}\n",
               "| comment | label | comment text | nearest finding | located | same |", "|---|---|---|---|---|---|"]
        for comment in comments:
            line = comment["original_line"]
            same_path = [f for f in all_findings if f["path"] == comment["path"]]
            nearest = min(same_path, default=None, key=lambda f: 0 if line is None or f["line_start"] is None
                          else max(f["line_start"] - line, line - f["line_end"], 0))
            finding = (f"F{nearest['n']} `{nearest['path']}:{nearest['line_start']}-{nearest['line_end']}` {nearest['status']} — "
                       f"{nearest['title']}".replace("|", "\\|") if nearest else "none")
            text = comment["body"][:240].replace("|", "\\|").replace("\n", " ")
            hit = nearest is not None and located(comment, nearest["path"], nearest["line_start"], nearest["line_end"])
            out.append(f"| [{comment['path']}:{line}]({comment['html_url']}) | {comment['label']} | {text} | "
                       f"{finding} | {'yes' if hit else 'no'} | |")
        args.out.write_text("\n".join(out) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
