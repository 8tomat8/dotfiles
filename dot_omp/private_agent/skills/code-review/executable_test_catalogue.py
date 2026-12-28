#!/usr/bin/env python3
"""Checks for catalogue.py on a synthetic 4-comment history. Run: python3 test_catalogue.py"""
import json
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import catalogue  # noqa: E402

URL = "https://github.com/example/repo/pull/{}#discussion_r{}"


def comment(id_, pr, created_at, line, original_line):
    return {"id": id_, "html_url": URL.format(pr, id_), "path": "a.rs", "line": line,
            "original_line": original_line, "diff_hunk": f"@@ -1 +1 @@\n+let x{id_} = 1;",
            "created_at": created_at, "body": f"comment {id_}", "in_reply_to_id": None}


INLINE = [
    comment(1, 10, "2026-01-01T00:00:00Z", 5, 5),
    comment(2, 11, "2026-01-03T00:00:00Z", 6, 6),
    comment(3, 12, "2026-01-02T00:00:00Z", 7, 7),
    comment(4, 13, "2025-12-01T00:00:00Z", None, 42),
]
LABELS = [
    {"id": 1, "html_url": URL.format(10, 1), "label_llm": "S7", "label_manual": None},
    {"id": 2, "html_url": URL.format(11, 2), "label_llm": "S8", "label_manual": "S7"},
    {"id": 3, "html_url": URL.format(12, 3), "label_llm": "S7", "label_manual": "S9"},
    {"id": 4, "html_url": URL.format(13, 4), "label_llm": "S9", "label_manual": None},
]
for row in LABELS:
    row["created_at"] = next(c["created_at"] for c in INLINE if c["id"] == row["id"])
    row["path"] = "a.rs"

S7 = {"id": "S7", "name": "one-use helper / wrapper", "tier": "hunk-only", "description": "Find one-use helpers.",
      "rules": ["R47"], "examples_pinned": [URL.format(13, 4)]}
S9 = {"id": "S9", "name": "dead / obsolete code", "tier": "hunk-only", "description": "Find dead code.", "rules": ["R55"]}
PATTERNS = {"repo": "example/repo", "author": "someone", "exclude_prs": [12],
            "families": [{"family": "local-structure", "description": "Local shape.", "patterns": ["S7", "S9"]}],
            "patterns": [S7, S9]}


def ids(rows):
    return [row["id"] for row in rows]


# pinned first, then newest; label_manual wins (2 is S7 by hand, 3 is S9 by hand)
assert ids(catalogue.examples(S7, INLINE, LABELS, set())) == [4, 2, 1]
assert ids(catalogue.examples(S9, INLINE, LABELS, set())) == [3, 4]
assert ids(catalogue.examples(S7, INLINE, LABELS, set(), count=2)) == [4, 2]
# exclude_prs removes labelled and pinned examples
assert ids(catalogue.examples(S7, INLINE, LABELS, {11})) == [4, 1]
assert ids(catalogue.examples(S7, INLINE, LABELS, {13})) == [2, 1]

with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)

    # original_line is printed when line is null
    [path] = catalogue.render(PATTERNS, INLINE, LABELS, tmp / "out", set())
    text = path.read_text()
    assert path.name == "local-structure.md"
    assert text.startswith("# local-structure — tier: hunk-only\nLocal shape.\n")
    assert "## S7 — one-use helper / wrapper · recent 2 · all 2" in text
    assert f"- {URL.format(13, 4)} — `a.rs:42` — “comment 4”" in text
    assert "rules: R47" in text and "```diff\n@@ -1 +1 @@\n+let x4 = 1;\n```" in text

    # a family with mixed tiers or an unknown pattern id fails
    for family_patterns, tier in ((["S7", "S9"], "needs-callers"), (["S7", "S99"], "hunk-only")):
        broken = {**PATTERNS, "families": [{"family": "x", "description": "", "patterns": family_patterns}],
                  "patterns": [S7, {**S9, "tier": tier}]}
        try:
            catalogue.render(broken, INLINE, LABELS, tmp / "broken", set())
        except ValueError:
            pass
        else:
            raise AssertionError(f"render accepted {family_patterns} with tier {tier}")

    # main: exclude_prs (12) and --exclude-pr (11) both remove their PRs
    (tmp / "history").mkdir()
    (tmp / "patterns.json").write_text(json.dumps(PATTERNS))
    for name, rows in (("inline.jsonl", INLINE), ("labels.jsonl", LABELS)):
        (tmp / "history" / name).write_text("".join(json.dumps(row) + "\n" for row in rows))
    catalogue.SKILL_DIR = tmp
    assert catalogue.main(["render", "--out", str(tmp / "holdout"), "--exclude-pr", "11"]) == 0
    text = (tmp / "holdout" / "local-structure.md").read_text()
    assert "/pull/10#" in text and "/pull/13#" in text
    assert "/pull/11#" not in text and "/pull/12#" not in text

    # label skips pipeline-written [Minor] notes: no omp call (run = None would raise)
    with (tmp / "history" / "inline.jsonl").open("a") as f:
        f.write(json.dumps({**comment(5, 14, "2026-01-04T00:00:00Z", 8, 8), "body": "**[Minor]** inline it"}) + "\n")
    catalogue.subprocess.run = None
    assert catalogue.label(tmp / "history", PATTERNS) == 0

print("ok")
