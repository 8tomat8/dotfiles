#!/usr/bin/env python3
"""Pattern catalogue for /code-review: fetch review history, label it, render patterns/<family>.md.

catalogue.py fetch | label [--model M] | render [--out DIR] [--exclude-pr N]... | all
"""
import argparse
import json
import re
import subprocess
import sys
from collections import Counter
from datetime import datetime, timedelta
from pathlib import Path

SKILL_DIR = Path(__file__).resolve().parent
INLINE_FIELDS = ("body", "commit_id", "created_at", "diff_hunk", "html_url", "id", "in_reply_to_id", "line",
                 "original_commit_id", "original_line", "path", "pull_request_review_id", "pull_request_url")
# Clusters a label may take that no scout searches for (plan § 5.2 "Not scouted").
NOT_SCOUTED = {"C": "correctness/behaviour", "O": "codified rule (theme/view)", "Q": "praise/question/misc"}
RECENT = timedelta(weeks=6)


def _jsonl(path: Path) -> list[dict]:
    if not path.exists():
        return []
    return [json.loads(line) for line in path.read_text().splitlines() if line.strip()]


def _append(path: Path, rows: list[dict], **dumps) -> None:
    with path.open("a") as f:
        f.writelines(json.dumps(row, **dumps) + "\n" for row in rows)


def pr_number(html_url: str) -> int:
    return int(re.search(r"/pull/(\d+)", html_url)[1])


def fetch(history_dir: Path, repo: str, author: str) -> int:
    """gh api --paginate GET repos/<repo>/pulls/comments?sort=created&direction=asc&since=<newest created_at>;
    keep rows whose user.login == author; append the 13 inline.jsonl fields; return the number added."""
    path = history_dir / "inline.jsonl"
    inline = _jsonl(path)
    known_ids = {comment["id"] for comment in inline}
    query = f"repos/{repo}/pulls/comments?sort=created&direction=asc&per_page=100"
    if inline:
        query += "&since=" + max(comment["created_at"] for comment in inline)
    out = subprocess.run(["gh", "api", "--paginate", query, "--jq", ".[]"],
                         check=True, capture_output=True, text=True).stdout
    added = []
    for line in out.splitlines():
        comment = json.loads(line)
        # `since` filters on updated_at, so already cached comments come back too.
        if comment["user"]["login"] == author and comment["id"] not in known_ids:
            added.append({field: comment.get(field) for field in INLINE_FIELDS})
            known_ids.add(comment["id"])
    _append(path, added, sort_keys=True, separators=(",", ":"))
    return len(added)


def label(history_dir: Path, patterns: dict, model: str = "@tiny", batch_size: int = 20) -> int:
    """Label top-level comments missing from labels.jsonl: per batch one
    `omp -p --no-session --no-tools --model <model>` call with the pattern ids, names and descriptions,
    and per comment its path, the last 8 diff_hunk lines and the body. Append
    {id, html_url, created_at, path, label_llm, label_manual: null}. Never touches label_manual. Skips `**[Minor]**` notes:
    the pipeline wrote them, so they are not the author's own review points. Return the number labelled."""
    labels_path = history_dir / "labels.jsonl"
    labelled_ids = {row["id"] for row in _jsonl(labels_path)}
    pending = [comment for comment in _jsonl(history_dir / "inline.jsonl")
               if comment["in_reply_to_id"] is None and comment["id"] not in labelled_ids
               and not comment["body"].startswith("**[Minor]**")]
    names = {pattern["id"]: f"{pattern['name']}. {pattern['description']}" for pattern in patterns["patterns"]}
    names |= NOT_SCOUTED
    header = ("Label each code review comment below with exactly one id from this list. Answer with one line per "
              "comment, `<comment id> <label id>`, and nothing else.\n\n"
              + "\n".join(f"{id_}: {text}" for id_, text in names.items()))
    count = 0
    for start in range(0, len(pending), batch_size):
        batch = {comment["id"]: comment for comment in pending[start:start + batch_size]}
        prompt = header + "".join(
            f"\n\n--- comment {comment['id']} · {comment['path']}\n```diff\n"
            + "\n".join((comment["diff_hunk"] or "").splitlines()[-8:]) + f"\n```\n{comment['body']}"
            for comment in batch.values())
        answer = subprocess.run(["omp", "-p", "--no-session", "--no-tools", "--model", model, prompt],
                                check=True, capture_output=True, text=True, cwd=history_dir).stdout
        rows = []
        for match in re.finditer(r"^\W*(\d+)\W+([A-Z]\d*)\W*$", answer, re.M):
            comment = batch.pop(int(match[1]), None)
            if comment and match[2] in names:
                rows.append({"id": comment["id"], "html_url": comment["html_url"], "created_at": comment["created_at"],
                             "path": comment["path"], "label_llm": match[2], "label_manual": None})
        _append(labels_path, rows)
        count += len(rows)
    return count


def examples(pattern: dict, inline: list[dict], labels: list[dict], exclude_prs: set[int], count: int = 4) -> list[dict]:
    """Pinned html_urls first, then newest first; label_manual wins over label_llm.
    exclude_prs removes pinned examples too (the hold-out catalogue depends on it)."""
    by_url = {comment["html_url"]: comment for comment in inline}
    pinned_urls = [url for url in pattern.get("examples_pinned", []) if pr_number(url) not in exclude_prs]
    missing = [url for url in pinned_urls if url not in by_url]
    if missing:
        raise ValueError(f"{pattern['id']}: pinned examples not in inline.jsonl: {missing}")
    labelled = [by_url[row["html_url"]] for row in labels
                if (row["label_manual"] or row["label_llm"]) == pattern["id"]
                and pr_number(row["html_url"]) not in exclude_prs and row["html_url"] not in pinned_urls]
    newest = sorted((comment for comment in labelled if comment["diff_hunk"]),
                    key=lambda comment: comment["created_at"], reverse=True)
    return ([by_url[url] for url in pinned_urls] + newest)[:count]


def _quote(body: str) -> str:
    text = " ".join(body.split())
    return text if len(text) <= 240 else text[:239] + "…"


def render(patterns: dict, inline: list[dict], labels: list[dict], out_dir: Path, exclude_prs: set[int]) -> list[Path]:
    """Write <out_dir>/<family>.md per family (§5.2). Fail when a family mixes tiers or names an unknown pattern id."""
    by_id = {pattern["id"]: pattern for pattern in patterns["patterns"]}
    kept = [row for row in labels if pr_number(row["html_url"]) not in exclude_prs]
    recent_since = max(datetime.fromisoformat(row["created_at"]) for row in kept) - RECENT if kept else None
    all_counts = Counter(row["label_manual"] or row["label_llm"] for row in kept)
    recent_counts = Counter(row["label_manual"] or row["label_llm"] for row in kept
                            if datetime.fromisoformat(row["created_at"]) >= recent_since)
    out_dir.mkdir(parents=True, exist_ok=True)
    paths = []
    for family in patterns["families"]:
        unknown = [id_ for id_ in family["patterns"] if id_ not in by_id]
        if unknown:
            raise ValueError(f"{family['family']}: unknown pattern ids {unknown}")
        tiers = {by_id[id_]["tier"] for id_ in family["patterns"]}
        if len(tiers) != 1:
            raise ValueError(f"{family['family']}: patterns must share one tier, got {sorted(tiers)}")
        lines = [f"# {family['family']} — tier: {tiers.pop()}", family["description"]]
        for id_ in family["patterns"]:
            pattern = by_id[id_]
            lines += ["", f"## {id_} — {pattern['name']} · recent {recent_counts[id_]} · all {all_counts[id_]}",
                      pattern["description"], "rules: " + ", ".join(pattern["rules"])]
            for comment in examples(pattern, inline, labels, exclude_prs):
                lines.append(f"- {comment['html_url']} — `{comment['path']}:{comment['original_line']}` — “{_quote(comment['body'])}”")
                if comment["diff_hunk"]:
                    diff = comment["diff_hunk"].splitlines()[-12:]
                    fence = "````" if any("```" in line for line in diff) else "```"
                    lines += [fence + "diff", *diff, fence]
        path = out_dir / f"{family['family']}.md"
        path.write_text("\n".join(lines) + "\n")
        paths.append(path)
    return paths


def main(argv: list[str]) -> int:
    """catalogue.py fetch | label [--model M] | render [--out DIR] [--exclude-pr N]... | all"""
    parser = argparse.ArgumentParser(prog="catalogue.py", description=__doc__.splitlines()[0])
    parser.set_defaults(model="@tiny", out=None, exclude_pr=[])
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("fetch")
    commands.add_parser("label").add_argument("--model", default="@tiny")
    render_parser = commands.add_parser("render")
    render_parser.add_argument("--out", type=Path)
    render_parser.add_argument("--exclude-pr", type=int, action="append", default=[])
    commands.add_parser("all")
    args = parser.parse_args(argv)

    patterns = json.loads((SKILL_DIR / "patterns.json").read_text())
    history_dir = SKILL_DIR / "history"
    if args.command in ("fetch", "all"):
        print(f"fetched={fetch(history_dir, patterns['repo'], patterns['author'])}")
    if args.command in ("label", "all"):
        print(f"labelled={label(history_dir, patterns, args.model)}")
    if args.command in ("render", "all"):
        paths = render(patterns, _jsonl(history_dir / "inline.jsonl"), _jsonl(history_dir / "labels.jsonl"),
                       args.out or SKILL_DIR / "patterns", set(patterns["exclude_prs"]) | set(args.exclude_pr))
        print("rendered=" + " ".join(map(str, paths)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
