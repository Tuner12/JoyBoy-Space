#!/usr/bin/env python3
"""把本机的片单、海报和资料收进 Resources/library/，构建时会打进软件，别人下载后直接能看到。

只收片单、图片、简介和演职人员。观看进度、标记、设置和片库路径都不会收。
没变的图片不会重写。图片用 macOS 自带的 sips 压一遍，不用装别的东西。
"""
import argparse, json, shutil, subprocess
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--data", type=Path, default=Path.home() / "Library/Application Support/JoyBoy Space", help="JoyBoy Space 的数据文件夹")
args = ap.parse_args()
out = Path(__file__).parent.parent / "Resources/library"

entries = json.loads((args.data / "catalog.json").read_text())
ids = {e["id"] for e in entries}
notes_file = args.data / "notes.json"
notes = json.loads(notes_file.read_text()) if notes_file.exists() else {}
# 单集的 id 是“剧集 id:s1e1”。
notes = {k: v for k, v in notes.items() if k in ids or k.rpartition(":")[0] in ids}

changed = 0
for folder in ("catalog", "custom"):
    source, target = args.data / "artwork" / folder, out / "artwork" / folder
    target.mkdir(parents=True, exist_ok=True)
    files = {f.name: f for f in source.glob("*-*.*")} if source.exists() else {}
    for old in target.iterdir():
        if old.name not in files: old.unlink(); changed += 1
    for name, f in files.items():
        to = target / name
        if to.exists() and to.stat().st_mtime >= f.stat().st_mtime: continue
        if f.suffix == ".jpg": subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "82", str(f), "--out", str(to)], check=True, capture_output=True)
        if f.suffix != ".jpg" or to.stat().st_size >= f.stat().st_size: shutil.copyfile(f, to)
        changed += 1

(out / "catalog.json").write_text(json.dumps(entries, ensure_ascii=False, indent=1) + "\n")
(out / "notes.json").write_text(json.dumps(notes, ensure_ascii=False, indent=1, sort_keys=True) + "\n")
print(f"{len(entries)} 条，更新了 {changed} 张图片")
