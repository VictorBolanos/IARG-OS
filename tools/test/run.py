"""Runs the whole gadget outside the game, with a fake Retro Gadgets API.

    python tools/test/run.py [--shots DIR] [TEXT]

TEXT runs only the tests whose name contains it. Each test runs in its own
process, several at a time. --shots saves a PNG of each screen the tests
photograph (needs Pillow). Needs luau.exe (github.com/luau-lang/luau/releases):
in PATH, or its path in the variable LUAU.
"""
import os, re, shutil, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent


def quote(text):
    eq = "="
    while f"]{eq}]" in text:
        eq += "="
    return f"[{eq}[\n{text}]{eq}]"


def bundle():
    out = ["SOURCES, SHEETS = {}, {}"]
    for f in [ROOT / "IARG-OS.lua", *sorted((ROOT / "Scripts").rglob("*.lua"))]:
        out.append(f'SOURCES["{f.relative_to(ROOT).as_posix()}"] = {quote(f.read_text("utf-8"))}')
    for f in (ROOT / "Img").rglob("*.png"):
        out.append(f'SHEETS["{f.relative_to(ROOT).as_posix()}"] = true')
    out.append((HERE / "mock.lua").read_text("utf-8"))
    out.append((HERE / "tests.lua").read_text("utf-8"))
    return "\n".join(out)


def draw(ops, path):
    from PIL import Image, ImageDraw
    img = Image.new("RGBA", (336, 160))
    sheets, tiles = {}, {}
    for op in ops:
        p = op.split(" ")
        if p[0] in ("sprite", "custom"):
            key = tuple(p[3:])
            if key not in tiles:
                if p[3] not in sheets:
                    sheets[p[3]] = Image.open(ROOT / p[3]).convert("RGBA")
                if p[0] == "custom":
                    sx, sy, cw, ch = (int(v) for v in p[4:8])
                else:
                    cw, ch = GRID.get(p[3], (16, 16))
                    sx, sy = int(p[4]) * cw, int(p[5]) * ch
                tile = sheets[p[3]].crop((sx, sy, sx + cw, sy + ch))
                bands = zip(tile.split(), (int(v) for v in p[-4:]))
                tiles[key] = Image.merge("RGBA", [b.point(lambda v, t=t: v * t // 255) for b, t in bands])
            img.alpha_composite(tiles[key], (int(p[1]), int(p[2])))
        else:
            x1, y1, x2, y2, r, g, b, a = (int(v) for v in p[1:])
            layer = img if a == 255 else Image.new("RGBA", img.size)
            d = ImageDraw.Draw(layer)
            if p[0] == "fill":
                d.rectangle((x1, y1, x2, y2), fill=(r, g, b, a))
            elif p[0] == "rect":
                d.rectangle((x1, y1, x2, y2), outline=(r, g, b, a))
            else:
                d.line((x1, y1, x2, y2), fill=(r, g, b, a))
            if layer is not img:
                img = Image.alpha_composite(img, layer)
    img.convert("RGB").resize((1008, 480), Image.NEAREST).save(path)


GRID = {}
grids = (ROOT / "grids.json").read_text("utf-8")
for name, a, b in re.findall(r'"([^"]+\.png)"\D*?(\d+)\D+(\d+)', grids):
    GRID[name] = (int(a), int(b))
    for f in (ROOT / "Img").rglob(Path(name).name):
        GRID[f.relative_to(ROOT).as_posix()] = (int(a), int(b))


def main():
    args = sys.argv[1:]
    shots = None
    if args[:1] == ["--shots"]:
        shots = Path(args[1])
        shots.mkdir(parents=True, exist_ok=True)
        args = args[2:]
    luau = os.environ.get("LUAU") or shutil.which("luau")
    if not luau:
        sys.exit("luau.exe not found: put it in PATH or in the variable LUAU")
    names = re.findall(r'^test\("([^"]+)"', (HERE / "tests.lua").read_text("utf-8"), re.M)
    names = [n for n in names if not args or args[0] in n]
    source = bundle()

    def run(name):
        f = Path(tmp) / f"{name}.gadget.luau"
        f.write_text(f'ONLY = "{name}"\n{source}', "utf-8", newline="\n")
        start = time.time()
        done = subprocess.run([luau, str(f)], capture_output=True, timeout=300)
        text = done.stdout.decode("latin-1").replace("\r", "")
        parts = re.split(r"@@SHOT (\S+)\n(.*?)\n@@END\n", text, flags=re.S)
        if shots:
            for shot, ops in zip(parts[1::3], parts[2::3]):
                draw(ops.splitlines(), shots / f"{shot}.png")
        report = "".join(parts[0::3])
        tick = re.search(r"@@TICK (\S+)\n", report)
        report = re.sub(r"@@TICK .*\n", "", report) + done.stderr.decode("latin-1")[-3000:]
        ok = done.returncode == 0 and tick and f"ok    {name}" in report
        report = report.rstrip() or f"FAIL  {name}: no output"
        return f"{report}  ({time.time() - start:.1f} s)", ok, float(tick[1]) if tick else 0

    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(max(1, (os.cpu_count() or 2) // 2)) as pool:
        results = list(pool.map(run, names))
    for report, _, _ in results:
        print(report)
    failed = sum(not ok for _, ok, _ in results)
    print(f"{len(names) - failed} passed, {failed} failed. Slowest tick: {max(t for _, _, t in results)} ms")
    sys.exit(bool(failed or not names))


main()
