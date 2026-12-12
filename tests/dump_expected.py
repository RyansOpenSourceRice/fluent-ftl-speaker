#!/usr/bin/env python3
"""Canonical dump of upstream fixture JSON for pattern-level comparison.

Usage: dump_expected.py <upstream-json-dir> [--out-dir DIR]

Without --out-dir, prints every fixture's dump to stdout with a
"=== <name>" header (handy for ad-hoc diffs). With --out-dir, writes
one byte-exact file <name>.dump per fixture, which is what the AUnit
pattern suite reads; regenerate after re-pinning the fixtures.

The format must match tests/src/test_patterns.adb exactly.
"""
import glob
import json
import os
import sys


def esc(s):
    return (
        s.replace("\\", "\\\\")
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )


def ind(level):
    return "  " * level


def dump_expr(e, level, out):
    t = e["type"]
    if t == "StringLiteral":
        out.append(f"{ind(level)}expr string {esc(e['value'])}")
    elif t == "NumberLiteral":
        out.append(f"{ind(level)}expr number {esc(e['value'])}")
    elif t == "VariableReference":
        out.append(f"{ind(level)}expr variable {esc(e['id']['name'])}")
    elif t == "MessageReference":
        s = f"{ind(level)}expr message {esc(e['id']['name'])}"
        if e.get("attribute"):
            s += "." + esc(e["attribute"]["name"])
        out.append(s)
    elif t == "TermReference":
        s = f"{ind(level)}expr term {esc(e['id']['name'])}"
        if e.get("attribute"):
            s += "." + esc(e["attribute"]["name"])
        out.append(s)
        if e.get("arguments"):
            dump_args(e["arguments"], level + 1, out)
    elif t == "FunctionReference":
        out.append(f"{ind(level)}expr function {esc(e['id']['name'])}")
        dump_args(e["arguments"], level + 1, out)
    elif t == "Placeable":
        out.append(f"{ind(level)}expr nested")
        dump_expr(e["expression"], level + 1, out)
    elif t == "SelectExpression":
        out.append(f"{ind(level)}expr select")
        out.append(f"{ind(level + 1)}selector")
        dump_expr(e["selector"], level + 2, out)
        for v in e["variants"]:
            star = "*" if v["default"] else ""
            k = v["key"]
            if k["type"] == "NumberLiteral":
                key = "n:" + esc(k["value"])
            else:
                key = "i:" + esc(k["name"])
            out.append(f"{ind(level + 1)}variant {star}{key}")
            dump_pattern(v["value"], level + 2, out)
    else:
        raise ValueError(f"unknown expression type {t}")


def dump_args(a, level, out):
    pos = a.get("positional", [])
    named = a.get("named", [])
    out.append(f"{ind(level)}args {len(pos) + len(named)}")
    for x in pos:
        out.append(f"{ind(level + 1)}arg -")
        dump_expr(x, level + 2, out)
    for x in named:
        out.append(f"{ind(level + 1)}arg {esc(x['name']['name'])}")
        dump_expr(x["value"], level + 2, out)


def dump_pattern(p, level, out):
    for el in p["elements"]:
        if el["type"] == "TextElement":
            out.append(f"{ind(level)}text {esc(el['value'])}")
        else:
            out.append(f"{ind(level)}placeable")
            dump_expr(el["expression"], level + 1, out)


def dump_fixture(name, src_dir):
    """Return the canonical dump for one fixture, without a header."""
    with open(os.path.join(src_dir, name + ".json")) as f:
        d = json.load(f)
    out = []
    for e in d["body"]:
        t = e["type"]
        if t in ("Message", "Term"):
            kind = "message" if t == "Message" else "term"
            out.append(f"entry {kind} {esc(e['id']['name'])}")
            if e.get("value") is None:
                out.append("pattern none")
            else:
                out.append("pattern ok")
                dump_pattern(e["value"], 1, out)
            for a in e.get("attributes", []):
                out.append(f"attribute {esc(a['id']['name'])}")
                out.append("pattern ok")
                dump_pattern(a["value"], 1, out)
        elif t == "Junk":
            out.append("entry junk")
            out.append(f"junk-content {esc(e['content'])}")
        elif t == "Comment":
            out.append("entry comment")
        elif t == "GroupComment":
            out.append("entry group-comment")
        elif t == "ResourceComment":
            out.append("entry resource-comment")
        else:
            raise ValueError(f"unknown entry type {t}")
    return "\n".join(out) + ("\n" if out else "")


def fixture_names(src_dir):
    return sorted(
        os.path.basename(f)[:-5]
        for f in glob.glob(os.path.join(src_dir, "*.json"))
    )


def main():
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        return 1
    src_dir = args[0]
    out_dir = None
    if len(args) == 3 and args[1] == "--out-dir":
        out_dir = args[2]
    elif len(args) != 1:
        print(__doc__)
        return 1

    names = fixture_names(src_dir)
    if out_dir is None:
        for n in names:
            print(f"=== {n}")
            sys.stdout.write(dump_fixture(n, src_dir))
    else:
        os.makedirs(out_dir, exist_ok=True)
        for n in names:
            with open(os.path.join(out_dir, n + ".dump"), "w",
                      encoding="utf-8", newline="\n") as f:
                f.write(dump_fixture(n, src_dir))
        print(f"wrote {len(names)} dumps to {out_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
