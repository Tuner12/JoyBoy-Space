#!/usr/bin/env python3
"""把本机 Jellyfin 已经有的海报、剧照、片名艺术字、简介、评分和演职人员复制给 JoyBoy Space。

只读 Jellyfin 的数据（先复制一份数据库再查询），不联网，也不写片库硬盘。
要先打开过一次 JoyBoy Space 并完成扫描。软件里已有的图片和简介默认保留，加 --overwrite 才会替换。
评分、分级和演职人员每次都按 Jellyfin 更新，手动填的豆瓣、IMDb、烂番茄评分不受影响。
"""
import argparse, hashlib, json, shutil, sqlite3, subprocess, tempfile
from pathlib import Path

support = Path.home() / "Library/Application Support"
ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--data", type=Path, default=support / "JoyBoy Space", help="JoyBoy Space 的数据文件夹")
ap.add_argument("--jellyfin", type=Path, default=support / "jellyfin", help="Jellyfin 的数据文件夹")
ap.add_argument("--overwrite", action="store_true", help="替换软件里已有的图片和简介")
args = ap.parse_args()

index_file, db = args.data / "library.json", args.jellyfin / "data/jellyfin.db"
if not index_file.exists(): raise SystemExit("还没有片库记录：请先打开 JoyBoy Space，选好片库文件夹再运行。")
if not db.exists(): raise SystemExit(f"没有找到 Jellyfin 的数据库：{db}")

index = json.loads(index_file.read_text())
root = Path(index["root"])
owners = {}  # 硬盘上的路径 -> (软件里的 id, 是不是单集)
for m in index["library"]["movies"]:
    owners[str(root / m["file"]["relativePath"])] = (m["id"], False)
for s in index["library"]["series"]:
    for season in s["seasons"]:
        for e in season["episodes"]:
            rel = Path(e["file"]["relativePath"])
            owners[str(root / rel)] = (e["id"], True)
            owners[str(root / rel.parts[0] / rel.parts[1])] = (s["id"], False)

with tempfile.TemporaryDirectory() as tmp:
    for f in db.parent.glob("jellyfin.db*"): shutil.copy(f, tmp)
    con = sqlite3.connect(Path(tmp) / "jellyfin.db")
    items = con.execute("select Id, Path, Overview, Genres, OfficialRating, CommunityRating from BaseItems where Path is not null").fetchall()
    images = con.execute("select ItemId, ImageType, Path from BaseItemImageInfos").fetchall()
    credits = con.execute("""select m.ItemId, p.Name, p.PersonType, m.Role from PeopleBaseItemMap m
                             join Peoples p on p.Id = m.PeopleId order by m.ListOrder""").fetchall()
    people = {name: (item_id, bio) for item_id, name, bio in con.execute("select Id, Name, Overview from BaseItems where Type like '%.Person'")}
    con.close()

notes_file, art = args.data / "notes.json", args.data / "artwork/custom"
notes = json.loads(notes_file.read_text()) if notes_file.exists() else {}
art.mkdir(parents=True, exist_ok=True)
KINDS = {0: ("poster", "jpg", 1500), 2: ("backdrop", "jpg", 2560), 4: ("logo", "png", 1200)}  # Jellyfin 的图片类型编号
JOBS = {"Actor": "actor", "GuestStar": "guest", "Creator": "creator", "Director": "director", "Writer": "writer", "Producer": "producer"}
copied = 0
casts = {}  # 片子的 id -> {姓名: 人物}


def copy_image(source, owner, kind, ext, size):
    """转成软件用的格式。已有的不动，返回是否真的写了一张。"""
    target = art / f"{hashlib.sha256(owner.encode()).digest()[:12].hex()}-{kind}.{ext}"
    if not Path(source).is_file() or (target.exists() and not args.overwrite): return 0
    done = subprocess.run(["/usr/bin/sips", "-s", "format", "jpeg" if ext == "jpg" else "png", "-Z", str(size), source, "--out", str(target)], capture_output=True)
    return int(done.returncode == 0)


def add_people(item_id, title_id, episode_id=None):
    cast = casts.setdefault(title_id, {})
    for credited, name, kind, role in credits:
        if credited != item_id: continue
        job = JOBS.get(kind, "other")
        person = cast.setdefault(name, {"name": name, "jobs": []})
        if job not in person["jobs"] and not (job == "guest" and "actor" in person["jobs"]): person["jobs"].append(job)
        # 幕后人员的“角色”只是把职务用英文重写一遍，不要。
        if job in ("actor", "guest") and role: person.setdefault("role", role)
        if episode_id and episode_id not in person.setdefault("episodes", []): person["episodes"].append(episode_id)
        if bio := people.get(name, (None, None))[1]: person["bio"] = bio.strip()


matched = [(row, *owners[row[1]]) for row in items if row[1] in owners]
series_of = {e["id"]: s["id"] for s in index["library"]["series"] for season in s["seasons"] for e in season["episodes"]}
# 先放整部剧的演员表，再补上只在单集里出现的人。
for row, owner, is_episode in sorted(matched, key=lambda m: (m[2], m[1])):
    item_id, _, overview, genres, certificate, score = row
    note = notes.setdefault(owner, {})
    if overview and (args.overwrite or not note.get("overview")): note["overview"] = overview.strip()
    if genres and not is_episode and (args.overwrite or not note.get("genres")): note["genres"] = genres.replace("|", "、")
    if certificate and not is_episode: note["certificate"] = certificate
    if score: note.setdefault("ratings", {})["community"] = round(score, 2)
    add_people(item_id, series_of.get(owner, owner), owner if is_episode else None)
    for image_item, image_type, source in images:
        if image_item != item_id or image_type not in KINDS or (is_episode and image_type != 0): continue
        copied += copy_image(source, owner, *(("thumbnail", "jpg", 800) if is_episode else KINDS[image_type]))

ORDER = ["actor", "guest", "creator", "director", "writer", "producer", "other"]
for title_id, cast in casts.items():
    if not cast: continue
    notes.setdefault(title_id, {})["cast"] = sorted(cast.values(), key=lambda p: min(ORDER.index(j) for j in p["jobs"]))
    for name in cast:
        for image_item, image_type, source in images:
            if name in people and image_item == people[name][0] and image_type == 0: copied += copy_image(source, f"person:{name}", "portrait", "jpg", 720)

notes = {k: v for k, v in notes.items() if v}
notes_file.write_text(json.dumps(notes, ensure_ascii=False, indent=2, sort_keys=True))
print(f"对上了 {len(matched)} 个条目，导入了 {copied} 张图片、{sum(map(len, casts.values()))} 位演职人员。软件开着的话，重新打开就能看到。")
