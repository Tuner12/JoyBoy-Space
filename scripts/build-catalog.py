#!/usr/bin/env python3
"""把 catalog/ 里的片单变成软件能显示的条目：查资料、取海报和封面，存到 JoyBoy Space 的数据文件夹。

软件本身不联网，联网的只有这个脚本，而且只在你运行它的时候。用的都是免账号的公开接口：
影视 Cinemeta，动漫 AniList，音乐 MusicBrainz 和 Cover Art Archive。取来的图片版权归原作者，只供自己看，不要传到别处。

片单是用 | 分隔的文本，每行一条，第一列写 * 表示收藏。改完再运行一次就行，已经有的图片不会重复下载。
搜不到或搜错时，把英文名那一列换成 IMDb 编号（tt 开头）；动漫写成“AniList 搜索名@IMDb 编号”。
"""
import argparse, hashlib, json, re, subprocess, sys, tempfile, time, unicodedata
import urllib.error, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--lists", type=Path, default=Path(__file__).parent.parent / "catalog", help="片单文件夹")
ap.add_argument("--data", type=Path, default=Path.home() / "Library/Application Support/JoyBoy Space", help="JoyBoy Space 的数据文件夹")
args = ap.parse_args()
cache, art = args.lists / ".cache", args.data / "artwork/catalog"
cache.mkdir(parents=True, exist_ok=True)
art.mkdir(parents=True, exist_ok=True)
problems, last_call = [], {}


def fetch(url, body=None, gap=0.0):
    """按网站限速，遇到限流就等一会儿再试。没有这个资源时返回 None。"""
    host = urllib.parse.urlsplit(url).netloc
    for attempt in range(5):
        if gap: time.sleep(max(0, last_call.get(host, 0) + gap - time.time()))
        last_call[host] = time.time()
        request = urllib.request.Request(url, data=body, headers={"User-Agent": "catalog-fetch/1.0", **({"Content-Type": "application/json"} if body else {})})
        try:
            with urllib.request.urlopen(request, timeout=40) as r: return r.read()
        except urllib.error.HTTPError as e:
            if e.code in (400, 404): return None
            time.sleep(float(e.headers.get("Retry-After") or 3 * (attempt + 1)))
        except (urllib.error.URLError, TimeoutError, ConnectionError): time.sleep(2 * (attempt + 1))
    return None


def fetch_json(url, body=None, gap=0.0):
    key = cache / (hashlib.sha256(url.encode() + (body or b"")).hexdigest()[:24] + ".json")
    if key.exists(): return json.loads(key.read_text())
    data = fetch(url, body, gap)
    if data is None: return None
    key.write_bytes(data)
    return json.loads(data)


def save_image(url, owner, kind, size, gap=0.0):
    ext = "png" if kind == "logo" else "jpg"
    target = art / f"{hashlib.sha256(owner.encode()).digest()[:12].hex()}-{kind}.{ext}"
    if target.exists(): return True
    data = fetch(url, gap=gap) if url else None
    if not data or len(data) < 1500: return False
    with tempfile.NamedTemporaryFile() as f:
        f.write(data); f.flush()
        quality = ["-s", "formatOptions", "78"] if ext == "jpg" else []
        done = subprocess.run(["/usr/bin/sips", "-s", "format", "jpeg" if ext == "jpg" else "png", *quality, "-Z", str(size), f.name, "--out", str(target)], capture_output=True)
    return done.returncode == 0 and target.exists()


def rows(name, columns):
    path = args.lists / f"{name}.txt"
    if not path.exists(): return
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.startswith("#"): continue
        cells = [c.strip() for c in line.split("|")]
        if len(cells) != columns: sys.exit(f"{path.name} 第 {number} 行应该有 {columns} 列，实际是 {len(cells)} 列")
        yield cells


def plain(s): return re.sub(r"[^\w]", "", unicodedata.normalize("NFKD", s).lower().replace("&", "and"))
def names(s): return [x for x in re.split(r"[、/]", s) if x]
def owner_id(prefix, title, year): return f"{prefix}:{unicodedata.normalize('NFC', title).lower()}" + (f" ({year})" if year else "")


CINEMETA, METAHUB = "https://v3-cinemeta.strem.io", "https://images.metahub.space"


def cinemeta(kind, english, year):
    """按英文名和年份找。年份差一年也算，各地上映时间常常不同。"""
    if re.fullmatch(r"tt\d+", english): imdb = english
    else:
        found = (fetch_json(f"{CINEMETA}/catalog/{kind}/top/search={urllib.parse.quote(english, safe='')}.json") or {}).get("metas", [])
        def first_year(m): return int((re.match(r"\d{4}", m.get("releaseInfo") or "") or ["0"])[0])
        close = [m for m in found if abs(first_year(m) - int(year)) <= 1]
        exact = [m for m in close if plain(m["name"]) == plain(english)]
        if not exact: return None
        imdb = min(exact, key=lambda m: abs(first_year(m) - int(year)))["id"]
    return (fetch_json(f"{CINEMETA}/meta/{kind}/{imdb}.json") or {}).get("meta") or {"id": imdb}


titles = {cells[0]: cells[1:] for cells in rows("标题", 4)}


def add_title(entry, imdb):
    """片名用官方艺术字，还是用 标题.txt 里指定的字体。"""
    font, color, _ = titles.get(entry["title"], ("", "", ""))
    if font: entry["titleFont"] = font
    if color: entry["titleColor"] = color
    if font in ("", "官方"): save_image(f"{METAHUB}/logo/medium/{imdb}/img", entry["id"], "logo", 800)
    else: (art / f"{hashlib.sha256(entry['id'].encode()).digest()[:12].hex()}-logo.png").unlink(missing_ok=True)


def add_backdrop(entry, imdb):
    """横幅剧照。剧照上印着片名的不要，软件会改用虚化的海报。"""
    if titles.get(entry["title"], ("", "", ""))[2] == "虚化": (art / f"{hashlib.sha256(entry['id'].encode()).digest()[:12].hex()}-backdrop.jpg").unlink(missing_ok=True)
    else: save_image(f"{METAHUB}/background/medium/{imdb}/img", entry["id"], "backdrop", 1920)


def add_cinemeta(entry, meta):
    add_title(entry, meta["id"])
    entry["imdbID"] = meta["id"]
    if meta.get("moviedb_id"): entry["tmdbID"] = int(meta["moviedb_id"])
    if meta.get("imdbRating"): entry["imdb"] = float(meta["imdbRating"])
    if minutes := re.match(r"(\d+)", str(meta.get("runtime") or "")): entry["minutes"] = int(minutes[1])
    if meta.get("name"): entry["aliases"].append(meta["name"])


def film(cells, kind, category):
    star, group, title, english, year, makers, cast, genres, overview = cells
    prefix = "movie" if kind == "movie" else "tv"
    entry = dict(id=owner_id(prefix, title, year), kind="movie" if kind == "movie" else "series", category=category, group=group, title=title, year=int(year), favorite=star == "*",
                 makers=names(makers), cast=names(cast), genres=names(genres), overview=overview, aliases=[] if english.startswith("tt") else [english])
    if meta := cinemeta(kind, english, year):
        add_cinemeta(entry, meta)
        base = meta["id"]
        if not save_image(f"{METAHUB}/poster/large/{base}/img", entry["id"], "poster", 1170): problems.append(f"没有海报：{title}")
        add_backdrop(entry, base)
    else:
        add_title(entry, "none")
        problems.append(f"没找到：{title}（{english}，{year}）")
    return entry


ANILIST = """query($s:String,$f:[MediaFormat],$y:Int){Page(perPage:8){media(search:$s,type:ANIME,format_in:$f,seasonYear:$y){
 id title{native romaji english} seasonYear episodes duration coverImage{extraLarge} bannerImage}}}"""


def anime(cells):
    star, form, title, search, year, makers, studio, genres, overview = cells
    search, _, imdb = search.partition("@")
    movie = form == "电影"
    entry = dict(id=owner_id("movie" if movie else "tv", title, year), kind="movie" if movie else "series", category="动漫", group="动漫", title=title, year=int(year), favorite=star == "*",
                 makers=names(makers), cast=[], studio=studio or None, genres=names(genres), overview=overview, aliases=[search])
    formats = ["MOVIE", "SPECIAL"] if movie else ["TV", "ONA", "OVA", "TV_SHORT"]
    found = []
    for wanted_year in (int(year), None):
        body = json.dumps({"query": ANILIST, "variables": {"s": search, "f": formats, **({"y": wanted_year} if wanted_year else {})}}).encode()
        found = (((fetch_json("https://graphql.anilist.co", body, gap=2.1) or {}).get("data") or {}).get("Page") or {}).get("media") or []
        found = [m for m in found if m.get("seasonYear") and abs(m["seasonYear"] - int(year)) <= 1]
        if found: break
    if found:
        same = [m for m in found if plain(search) in {plain(t or "") for t in m["title"].values()}]
        media = (same or found)[0]
        entry["aliases"] += [t for t in media["title"].values() if t]
        if not same: problems.append(f"请核对：{title} -> {media['title']['romaji']} ({media['seasonYear']})")
        if not save_image(media["coverImage"]["extraLarge"], entry["id"], "poster", 1170): problems.append(f"没有海报：{title}")
    else: problems.append(f"没找到：{title}（{search}，{year}）")
    # AniList 的横图太扁，铺满窗口会糊，所以剧照仍从 Cinemeta 取。
    if meta := cinemeta("movie" if movie else "series", imdb or search.replace(" (2011)", ""), year):
        add_cinemeta(entry, meta)
        add_backdrop(entry, meta["id"])
    else: add_title(entry, "none")
    return entry


MB = "https://musicbrainz.org/ws/2"


def album(cells):
    star, artist, title, year, genres, songs = cells
    entry = dict(id=f"album:{unicodedata.normalize('NFC', artist + ' - ' + title).lower()}", kind="album", category="音乐", group="音乐", title=title, year=int(year) if year else None, favorite=star == "*",
                 makers=[artist], cast=[], genres=names(genres), overview=None, aliases=[], songs=names(songs), tracks=[])
    def quoted(s): return '"' + s.replace("\\", "").replace('"', "") + '"'
    found = []
    for query in (f"artist:{quoted(artist)} AND releasegroup:{quoted(title)}", f"releasegroup:{quoted(title)}"):
        url = f"{MB}/release-group/?" + urllib.parse.urlencode({"query": query, "fmt": "json", "limit": 10})
        found = [g for g in (fetch_json(url, gap=1.1) or {}).get("release-groups", []) if g.get("score", 0) >= 80]
        # 第二轮只按专辑名搜，歌手必须对得上，否则会认成重名的专辑。
        if "artist:" not in query: found = [g for g in found if plain(artist) in plain("".join(c["name"] + "".join(a["name"] for a in c["artist"].get("aliases", [])) for c in g["artist-credit"]))]
        if found: break
    if not found:
        problems.append(f"没找到：{artist} - {title}")
        return entry
    found.sort(key=lambda g: (plain(g["title"]) != plain(title), abs(int((g.get("first-release-date") or "0")[:4] or 0) - int(year or 0)) if year else 0))
    group = found[0]
    if plain(group["title"]) != plain(title): problems.append(f"请核对：{artist} - {title} -> {group['title']}")
    if not entry["year"] and group.get("first-release-date"): entry["year"] = int(group["first-release-date"][:4])
    releases = (fetch_json(f"{MB}/release?" + urllib.parse.urlencode({"release-group": group["id"], "inc": "recordings", "fmt": "json", "limit": 25}), gap=1.1) or {}).get("releases", [])
    if releases:
        # 各地版本的曲目不同：先要收藏的歌都在的，再要正式发行、曲目齐全的，最后取最早的那一版。
        def titles(r): return [t["title"] for m in r["media"] for t in m.get("tracks") or []]
        def missing(r): return [s for s in entry["songs"] if not any(plain(t).startswith(plain(s)) for t in titles(r))]
        counts = sorted(len(titles(r)) for r in releases)
        usual = counts[len(counts) // 2]
        first = min(releases, key=lambda r: (len(missing(r)), r.get("status") != "Official", len(titles(r)) < usual * 0.7, r.get("date") or "9999"))
        entry["tracks"] = titles(first) + missing(first)
    if not save_image(f"https://coverartarchive.org/release-group/{group['id']}/front-1200", entry["id"], "poster", 1000, gap=0.5): problems.append(f"没有封面：{artist} - {title}")
    return entry


jobs = [(c, "movie", "电影") for c in rows("电影", 9)] + [(c, "series", "剧集") for c in rows("剧集", 9)]
with ThreadPoolExecutor(4) as pool: entries = list(pool.map(lambda j: film(*j), jobs))
print(f"影视 {len(entries)}", flush=True)
for name, columns, build in (("动漫", 9, anime), ("音乐", 6, album)):
    made = [build(c) for c in rows(name, columns)]
    entries += made
    print(f"{name} {len(made)}", flush=True)

for e in entries: e["aliases"] = sorted({a for a in e["aliases"] if a and plain(a) != plain(e["title"])})
doubles = {e["id"] for e in entries if sum(x["id"] == e["id"] for x in entries) > 1}
if doubles: sys.exit(f"片单里有重复的条目：{doubles}")
(args.data / "catalog.json").write_text(json.dumps([{k: v for k, v in e.items() if v not in (None, [])} for e in entries], ensure_ascii=False, indent=1))
print(f"写好了 {len(entries)} 条。" + ("\n" + "\n".join(problems) if problems else ""))
