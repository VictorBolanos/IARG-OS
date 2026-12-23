"""build_graph.py - Compact code graph of IARG-OS, so an AI can work on it without reading whole files.

Writes (stdlib only):
  docs/graph/GRAPH.md      short index: files, load order, update() flow, apps, CLI commands, config keys,
                           module dependencies and functions nobody calls. Read this first.
  docs/graph/FUNCTIONS.md  every function with its line range, what it calls and who calls it. Grep it.
  docs/graph/graph.json    the same as nodes and edges, for tools.

Usage, from the repo root:
  python -I tools/build_graph.py                 rebuild the graph
  python -I tools/build_graph.py find TEXT       functions whose name contains TEXT, with callers
  python -I tools/build_graph.py show NAME...    source of just those functions (VFS:Move, cmd:ls, CLI.lua:tp)
  python -I tools/build_graph.py impact NAME     everything that reaches NAME through calls
  python -I tools/build_graph.py outline FILE    function list of one file
  python -I tools/build_graph.py check           exit code 1 if docs/graph is out of date

find/show/impact/outline always read the current sources, so their line numbers are never stale.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "graph")
MAIN = "IARG-OS.lua"
MODULE_ALIAS = {"SystemInfo": "SysInfo"}   # global name -> file name, when they differ

TOKEN = re.compile(r"""
    (?P<comment>--\[(?P<c1>=*)\[.*?\](?P=c1)\]|--[^\n]*)
  | (?P<string>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\[(?P<s1>=*)\[.*?\](?P=s1)\])
  | (?P<name>[A-Za-z_]\w*)
  | (?P<number>\d[\w.]*)
  | (?P<op>\.\.\.|\.\.=?|[=~<>+\-*/%^]=|//|::|\S)
""", re.X | re.S)

KEYWORDS = set("and break continue do else elseif end false for function if in local nil not or repeat "
               "return then true until while".split())
# A token before "if" that means it is an if-expression (which has no "end")
BEFORE_EXPR = set("= ( , { [ return and or not + - * / % ^ .. == ~= < > <= >= += -= *= /= ..= in".split())


class Func:
    def __init__(self, name, file, line, args, local):
        self.name, self.file, self.line, self.args, self.local = name, file, line, args, local
        self.end = line
        self.raw = set()        # call targets as written
        self.calls = set()      # resolved keys
        self.callers = set()

    @property
    def key(self):
        return self.name if is_public(self.name) else os.path.basename(self.file) + ":" + self.name


def is_public(name):
    return ":" in name or "." in name


def tokenize(src):
    line, last = 1, 0
    for m in TOKEN.finditer(src):
        line += src.count("\n", last, m.start())
        last = m.start()
        if m.lastgroup != "comment" and not m.group("comment"):
            kind = "string" if m.group("string") else "name" if m.group("name") else "other"
            yield kind, m.group(0), line


def parse(path):
    """Returns (functions, module_refs, top_level_call_names) of one file."""
    src = open(os.path.join(ROOT, path), encoding="utf-8").read()
    toks = list(tokenize(src))
    base = os.path.splitext(os.path.basename(path))[0]
    funcs, blocks, refs, seen = [], [], {}, {}
    top = Func("(top level)", path, 1, "", True)
    top.end = src.count("\n") + 1

    def current():
        for b in reversed(blocks):
            if isinstance(b, Func):
                return b
        return top

    i, n = 0, len(toks)
    while i < n:
        kind, text, line = toks[i]
        prev = toks[i - 1][1] if i else ""
        if kind == "name" and text == "function":
            j, name = i + 1, ""
            while toks[j][1] != "(":
                name += toks[j][1]
                j += 1
            local = prev == "local"
            if not name:
                name, local = anonymous_name(toks, i, current(), top)
            k, args = j + 1, []
            while toks[k][1] != ")":
                args.append(toks[k][1])
                k += 1
            if name:
                f = Func(name, path, line, "".join(args).replace(",", ", "), local)
                seen[name] = seen.get(name, 0) + 1
                if seen[name] > 1:
                    f.name = "%s#%d" % (name, seen[name])
                funcs.append(f)
                blocks.append(f)
            else:
                blocks.append("function")   # small closure: belongs to the enclosing function
            i = k + 1
            continue
        if kind == "name" and text in KEYWORDS:
            if text == "if" and prev not in BEFORE_EXPR:
                blocks.append("if")
            elif text in ("do", "repeat"):
                blocks.append(text)
            elif text in ("end", "until") and blocks:
                b = blocks.pop()
                if isinstance(b, Func):
                    b.end = line
        elif kind == "name" and prev not in (".", ":"):
            nxt = toks[i + 1][1] if i + 1 < n else ""
            cur = current()
            if nxt in (".", ":") and i + 2 < n and toks[i + 2][0] == "name":
                recv = MODULE_ALIAS.get(text, text)
                if text == "self":
                    recv = cur.name.split(":")[0].split(".")[0] if is_public(cur.name) else base
                member = toks[i + 2][1]
                called = i + 3 < n and toks[i + 3][1] in ("(", '"', "'", "{")
                cur.raw.add((recv, member, called))
                refs.setdefault(recv, set()).add(member)
            elif nxt == "(" or prev in ("(", ",", "=", "return") or nxt in (",", ")", "}"):
                cur.raw.add((None, text, nxt == "("))   # a call, or a function passed as a value
        i += 1
    if blocks:
        print("warning: unbalanced blocks in %s: %s" % (
            path, [b.name if isinstance(b, Func) else b for b in blocks][-3:]), file=sys.stderr)
    return funcs, top, refs, src


def anonymous_name(toks, i, cur, top):
    """Name for `x = function`, `a.b = function` and `Commands:Add("ls", ..., function`."""
    prev = toks[i - 1][1]
    if prev == "=" and toks[i - 2][0] == "name":
        name, j = toks[i - 2][1], i - 3
        while j > 0 and toks[j][1] in (".", ":") and toks[j - 1][0] == "name":
            name = toks[j - 1][1] + "." + name
            j -= 2
        # fields of a table inside a function are part of that function
        return (name if cur is top else None), not is_public(name)
    if prev == "," and cur is top:
        for j in range(i - 1, max(0, i - 60), -1):
            if toks[j][1] == "Add" and toks[j + 1][1] == "(" and toks[j + 2][0] == "string":
                return "cmd:" + toks[j + 2][1].strip("\"'"), False
            if toks[j][1] == "function":
                break
    return None, False


def load():
    paths = [MAIN] + sorted(os.path.relpath(p, ROOT).replace("\\", "/") for p in
                            glob.glob(os.path.join(ROOT, "Scripts", "**", "*.lua"), recursive=True))
    files, index = {}, {}
    for p in paths:
        funcs, top, refs, src = parse(p)
        files[p] = {"funcs": funcs, "top": top, "refs": refs, "src": src, "lines": top.end}
        for f in funcs:
            index.setdefault(f.key, f)
    modules = {os.path.splitext(os.path.basename(p))[0]: p for p in paths[1:]}
    for p, d in files.items():
        own = {f.name: f for f in d["funcs"] if not is_public(f.name)}
        for f in d["funcs"] + [d["top"]]:
            for recv, name, _called in f.raw:
                if recv is None:
                    target = own.get(name)
                    if not target:      # global function defined in another file
                        target = next((g for q in files.values() for g in q["funcs"]
                                       if g.name == name and not g.local), None)
                else:
                    target = index.get(recv + ":" + name) or index.get(recv + "." + name)
                if target and target is not f:
                    f.calls.add(target.key)
                    target.callers.add(f.key)
    return files, index, modules


APP_API = {"Init", "HandleKey", "HandleKeyUp", "HandleMouse", "Update", "Draw"}
ENGINE = re.compile(r"^(update|eventChannel\d+)$")


def unused(files):
    """Functions without callers whose name appears nowhere else either
    (calls through a table or an object, like ctx:Out, cannot be followed)."""
    out = []
    words = re.findall(r"\w+", "\n".join(d["src"] for d in files.values()))
    for d in files.values():
        for f in d["funcs"]:
            member = re.split(r"[:.]", f.name)[-1]
            if f.callers or "#" in f.name or f.name.startswith("cmd:") or ENGINE.match(f.name) or member in APP_API:
                continue
            if words.count(member) == 1:
                out.append(f)
    return out


def sig(f, calls=True):
    s = "- `%s%s(%s)` :%d-%d" % ("local " if f.local else "", f.name, f.args, f.line, f.end)
    if calls and f.calls:
        c = sorted(short(k, f.file) for k in f.calls)
        s += "  -> " + ", ".join(c[:14]) + (" ..." if len(c) > 14 else "")
    if f.callers:
        c = sorted(short(k, f.file) for k in f.callers)
        s += "  <- " + ", ".join(c[:8]) + (" ... (%d)" % len(c) if len(c) > 8 else "")
    return s


def short(key, file):
    return key.replace(os.path.basename(file) + ":", "", 1)


def header(src):
    """First descriptive line of the file's header comment."""
    for line in src.split("\n")[:6]:
        m = re.match(r"--\s*\S+\.lua\s*(?:--|\u2014)\s*(.+)", line)
        if m:
            return m.group(1).strip()
    return ""


def build(files, modules):
    main = files[MAIN]
    g = ["# GRAPH - mapa compacto de IARG-OS (generado por tools/build_graph.py; no editar a mano)", "",
         "Lee esto al empezar en vez de abrir archivos enteros. Para el codigo de una funcion:",
         "`python -I tools/build_graph.py show VFS:Move cmd:ls`. Lista completa con lineas: `FUNCTIONS.md` (con grep).", "",
         "## Archivos", "", "| Archivo | Lineas | Func. | Que es | Usa |", "|---|---|---|---|---|"]
    for p, d in files.items():
        own = os.path.splitext(os.path.basename(p))[0]
        uses = sorted(MODULE_ALIAS.get(r, r) for r in d["refs"] if MODULE_ALIAS.get(r, r) in modules and r != own)
        g.append("| `%s` | %d | %d | %s | %s |" % (p, d["lines"], len(d["funcs"]), header(d["src"]), ", ".join(uses)))

    order = re.findall(r'require\("/?([^"]+)"\)', main["src"])
    g += ["", "## Orden de carga", "", " > ".join(os.path.splitext(os.path.basename(o))[0] for o in order)]
    upd = re.search(r"^function update\(\)(.*?)^end", main["src"], re.M | re.S)
    if upd:
        body, steps = re.sub(r"--[^\n]*", "", upd.group(1)), []
        for m in re.finditer(r"(?<![\w.:])([A-Za-z_]\w*(?:[:.]\w+)?)\s*\(", body):
            if m.group(1) not in steps and m.group(1) not in KEYWORDS | {"vec2", "pcall"}:
                steps.append(m.group(1))
        g += ["", "## update()", "", " > ".join(steps)]
    for m in re.finditer(r"^function (eventChannel\d+)", main["src"], re.M):
        f = next(x for x in main["funcs"] if x.name == m.group(1))
        g.append("")
        g.append("`%s` :%d-%d -> %s" % (f.name, f.line, f.end, ", ".join(sorted(short(c, MAIN) for c in f.calls))))

    apps = re.search(r"^local APPS = \{(.*?)^\}", main["src"], re.M | re.S)
    if apps:
        names = re.findall(r"^    (\w+)\s*=\s*\{", apps.group(1), re.M)
        g += ["", "## Apps (tabla APPS de IARG-OS.lua)", "", ", ".join(names)]

    cmds = [(f, d["src"]) for d in files.values() for f in d["funcs"] if f.name.startswith("cmd:")]
    if cmds:
        g += ["", "## Comandos del CLI (`show cmd:nombre`)", ""]
        groups = {}
        for f, src in cmds:
            m = re.search(r'Add\(\s*"%s"\s*,\s*"(\w+)"' % re.escape(f.name[4:]), src)
            groups.setdefault(m.group(1) if m else "?", []).append("%s :%d" % (f.name[4:], f.line))
        for k, v in groups.items():
            g.append("- **%s**: %s" % (k, ", ".join(v)))

    cfg = {}
    for p, d in files.items():
        for m in re.finditer(r"\bOSConfig\.(\w+)", d["src"]):
            cfg.setdefault(m.group(1), set()).add(os.path.basename(p))
    if cfg:
        g += ["", "## Claves de OSConfig (se guardan en la flash)", ""]
        g += ["- `%s`: %s" % (k, ", ".join(sorted(v))) for k, v in sorted(cfg.items())]
    dead = unused(files)
    g += ["", "## Funciones que nadie llama", ""]
    g.append(", ".join("`%s` (%s:%d)" % (f.name, os.path.basename(f.file), f.line) for f in dead) or "Ninguna.")

    fn = ["# FUNCTIONS - funciones de cada archivo (generado por tools/build_graph.py; no editar a mano)", "",
          "`nombre(args)` :inicio-fin  -> a quien llama  <- quien la llama. Busca aqui con grep."]
    js = {"files": {}, "nodes": [], "edges": []}
    for p, d in files.items():
        fn += ["", "## " + p] + [sig(f) for f in d["funcs"]]
        js["files"][p] = {"lines": d["lines"]}
        for f in d["funcs"]:
            js["nodes"].append({"id": f.key, "file": p, "line": f.line, "end": f.end, "args": f.args, "local": f.local})
            js["edges"] += [[f.key, c] for c in sorted(f.calls)]
    return {"GRAPH.md": "\n".join(g) + "\n", "FUNCTIONS.md": "\n".join(fn) + "\n",
            "graph.json": json.dumps(js, separators=(",", ":")) + "\n"}


def match(files, name):
    """Exact name or key first, then case-insensitive, then substring."""
    allf = [f for d in files.values() for f in d["funcs"]]
    low = name.lower().replace(".lua:", ":")
    tests = (lambda f: name in (f.name, f.key),
             lambda f: low in (f.name.lower(), f.key.lower().replace(".lua:", ":")),
             lambda f: re.split(r"[:.]", f.name)[-1].lower() == low)
    for t in tests:
        hits = [f for f in allf if t(f)]
        if hits:
            return hits
    return [f for f in allf if low in f.key.lower()]


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    files, index, modules = load()
    args = sys.argv[1:]
    cmd = args[0] if args else "build"
    if cmd == "build":
        os.makedirs(OUT, exist_ok=True)
        for name, text in build(files, modules).items():
            with open(os.path.join(OUT, name), "w", encoding="utf-8", newline="\n") as fh:
                fh.write(text)
        print("docs/graph: %d files, %d functions, %d calls" % (
            len(files), len(index), sum(len(f.calls) for f in index.values())))
    elif cmd == "check":
        stale = []
        for name, text in build(files, modules).items():
            p = os.path.join(OUT, name)
            if not os.path.exists(p) or open(p, encoding="utf-8").read() != text:
                stale.append(name)
        print("out of date: " + ", ".join(stale) if stale else "up to date")
        sys.exit(1 if stale else 0)
    elif cmd == "outline" and len(args) > 1:
        for p, d in files.items():
            if args[1].lower() in p.lower():
                print("## %s (%d lines)" % (p, d["lines"]))
                for f in d["funcs"]:
                    print(sig(f, calls=False))
    elif cmd in ("find", "show", "impact") and len(args) > 1:
        for name in args[1:]:
            hits = [f for d in files.values() for f in d["funcs"] if name.lower() in f.key.lower()] \
                if cmd == "find" else match(files, name)
            if not hits:
                print("not found: " + name)
            for f in hits:
                if cmd == "find":
                    print(f.file + " " + sig(f))
                elif cmd == "show":
                    print("=== %s:%d-%d" % (f.file, f.line, f.end))
                    print("\n".join(files[f.file]["src"].split("\n")[f.line - 1:f.end]))
                else:
                    print("=== " + f.key)
                    seen, level = {f.key}, sorted(f.callers)
                    depth = 1
                    while level:
                        print("  %d: %s" % (depth, ", ".join(level)))
                        seen.update(level)
                        level = sorted({c for k in level if k in index for c in index[k].callers} - seen)
                        depth += 1
    else:
        print(__doc__)


if __name__ == "__main__":
    main()
