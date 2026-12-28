"""Self-check of bench.py on synthetic fixtures. Run: python3 test_bench.py"""
import json
import os
import tempfile
from datetime import datetime, timezone
from pathlib import Path

import bench

HEAD = "abc1234def"

REVIEW_MD = """# Code review r1-p1 — /tmp/checkout · fixed point x → HEAD
- reviewers: fable (assessor, W2), astra (critic, W3)

## Findings

### F1: Old-format finding
- reviewer: fable
- file: a.rs:115-124
- category: bug
- rule: none
- evidence: research-fable-1.md#Q2; a.rs:115
- body: old body
- fix: old fix
- priority: P1
- critic: astra@W4 — agree
- reply: fable@W5 — accept
- status: agreed

### F2: New-format finding
- reviewer: fable
- file: b.rs:120
- category: design
- rule: none
- evidence: candidates.jsonl:3
- body: new body
- fix: new fix
- priority: P2
- critic: astra@W3 — agree-with-change: narrowed the fix
- revised: astra@W3 — fix
- bar: HIGH DESIGN
- status: dropped (duplicate-of F1)

## Rejected

| candidate | pattern | path:line | precedent | simpler design considered | ruled out at |
|---|---|---|---|---|---|
| candidates.jsonl:4 | S7 | c.rs:9 | https://x | inline it | c.rs:12 |

## Verdict
- verdict: merge
"""


def comment(**fields):
    row = dict(id=1, body="b", path="a.rs", line=None, original_line=120, original_commit_id=HEAD + "0" * 30,
               in_reply_to_id=None, html_url="https://github.com/o/r/pull/7#discussion_r1",
               pull_request_url="https://api.github.com/repos/o/r/pulls/7", created_at="2026-01-01T00:00:00Z")
    row.update(fields)
    return row


def test_located():
    c = comment()
    assert bench.located(c, "a.rs", 115, 124)
    assert not bench.located(c, "b.rs", 120, 120)
    assert not bench.located(c, "a.rs", 140, 150)
    assert bench.located(comment(original_line=1), "a.rs", 400, 410), "a line-1 comment matches by path"
    assert bench.located(comment(original_line=None), "a.rs", 400, 410), "a null-line comment matches by path"
    assert bench.located(c, "a.rs", None, None), "a candidate without a line matches by path"


def test_expected():
    comments = [comment(id=1), comment(id=2), comment(id=3, in_reply_to_id=1),
                comment(id=4, original_commit_id="ffff" * 10), comment(id=5, pull_request_url="https://api.github.com/repos/o/r/pulls/8"),
                comment(id=6)]
    labels = [dict(id=1, label_llm="S7", label_manual=None), dict(id=2, label_llm="S1", label_manual="Q"),
              dict(id=6, label_llm="Q", label_manual="C")]
    with tempfile.TemporaryDirectory() as d:
        Path(d, "inline.jsonl").write_text("".join(json.dumps(r) + "\n" for r in comments))
        Path(d, "labels.jsonl").write_text("".join(json.dumps(r) + "\n" for r in labels))
        rows = bench.expected(Path(d), 7, HEAD)
    assert [(r["id"], r["label"]) for r in rows] == [(1, "S7"), (6, "C")], rows


def test_findings_and_candidates():
    with tempfile.TemporaryDirectory() as d:
        Path(d, "review.md").write_text(REVIEW_MD)
        f1, f2 = bench.findings(Path(d, "review.md"))
        assert bench.candidates(Path(d)) == []
        Path(d, "candidates.jsonl").write_text(json.dumps(dict(pattern="S7", path="a.rs", line=118, reason="r", source="grep")) + "\n")
        assert bench.candidates(Path(d))[0]["line"] == 118
    assert (f1["n"], f1["title"], f1["path"], f1["line_start"], f1["line_end"], f1["priority"], f1["status"]) == \
        (1, "Old-format finding", "a.rs", 115, 124, "P1", "agreed"), f1
    assert (f2["n"], f2["path"], f2["line_start"], f2["line_end"], f2["priority"], f2["status"], f2["evidence"]) == \
        (2, "b.rs", 120, 120, "P2", "dropped", "candidates.jsonl:3"), f2


def test_cost_is_scoped_to_one_review():
    """The coordinator session and its scout sessions span every review of a crew run: only this review's
    scouts (ScP<phase>) and the coordinator events between its start.txt and end.txt count."""
    t0 = 1_800_000_000

    def event(t, role, cost=0.0, text=""):
        message = dict(role=role, content=[dict(type="text", text=text)])
        if role == "assistant":
            message.update(provider="p", model="m", usage=dict(input=1, output=1, cost=dict(total=cost)))
        return json.dumps(dict(type="message", timestamp=datetime.fromtimestamp(t, timezone.utc).isoformat(), message=message)) + "\n"

    with tempfile.TemporaryDirectory() as d:
        run_dir, coord = Path(d, "run"), Path(d, "coord.jsonl")
        Path(run_dir, "r1-p1").mkdir(parents=True)
        Path(d, "coord").mkdir()
        Path(run_dir, "crew.env").write_text(f"RUN=r1\nCOORD_SESSION_PATH={coord}\n")
        for name, t in (("start.txt", t0), ("end.txt", t0 + 600)):
            Path(run_dir, "r1-p1", name).write_text("")
            os.utime(Path(run_dir, "r1-p1", name), (t, t))
        # One user message opens the coordinator's segment before this review; turns before start and after end are a neighbour's.
        coord.write_text(event(t0 - 100, "user", text="review p1") + event(t0 - 50, "assistant", 5.0)
                         + event(t0 + 100, "assistant", 1.0) + event(t0 + 700, "assistant", 7.0))
        for scout, cost in (("ScP1LocalStructure1", 0.25), ("ScP2LocalStructure1", 10.0), ("ScP12LocalStructure1", 20.0)):
            Path(d, "coord", f"{scout}.jsonl").write_text(event(t0 + 5, "user", text="x") + event(t0 + 50, "assistant", cost))
        fable = Path(d, "fable-1.jsonl")
        fable.write_text(event(t0 + 10, "user", text="TASK: Code review r1-p1, wave W2 (assess).") + event(t0 + 200, "assistant", 3.0))
        Path(run_dir, "r1-p1-fable-1.report.md").write_text(f"- session: {fable}\n")
        c = bench.cost(run_dir, "r1-p1")
    costs = {wave: sum(u["cost"] for u in w["usage"].values()) for wave, w in c["waves"].items()}
    assert costs == {"W1": 0.25, "W2": 3.0, "coordinator": 1.0}, costs
    assert c["wall"] == 200 and not c["missing"], c


if __name__ == "__main__":
    test_located()
    test_expected()
    test_findings_and_candidates()
    test_cost_is_scoped_to_one_review()
    print("ok")
