#!/usr/bin/env python3
"""Canonical dump of upstream fixture JSON for diffing vs test_m1b output.

Usage: dump_expected.py <upstream-json-dir>
Prints the expected canonical form to stdout. Must match the format
emitted by tests/src/test_m1b.adb exactly.
"""
import json
import glob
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


def main():
    src_dir = sys.argv[1]
    names = sorted(
        os.path.basename(f)[:-5]
        for f in glob.glob(os.path.join(src_dir, "*.json"))
    )
    for n in names:
        print(f"=== {n}")
        with open(os.path.join(src_dir, n + ".json")) as f:
            d = json.load(f)
        for e in d["body"]:
            t = e["type"]
            if t in ("Message", "Term"):
                kind = "message" if t == "Message" else "term"
                print(f"entry {kind} {esc(e['id']['name'])}")
                if e.get("value") is None:
                    print("pattern none")
                else:
                    print("pattern ok")
                    dump_pattern(e["value"], 1, out := [])
                    for line in out:
                        print(line)
                for a in e.get("attributes", []):
                    print(f"attribute {esc(a['id']['name'])}")
                    print("pattern ok")
                    dump_pattern(a["value"], 1, out := [])
                    for line in out:
                        print(line)
            elif t == "Junk":
                print("entry junk")
                print(f"junk-content {esc(e['content'])}")
            elif t == "Comment":
                print("entry comment")
            elif t == "GroupComment":
                print("entry group-comment")
            elif t == "ResourceComment":
                print("entry resource-comment")
            else:
                raise ValueError(f"unknown entry type {t}")


if __name__ == "__main__":
    main()
