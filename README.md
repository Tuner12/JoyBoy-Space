<p align="center"><img src="screenshots/banner.webp" width="100%" alt="JoyBoy Space：我喜欢的，都在这面墙上"></p>

<p align="center"><b>Mac 上的私人影院</b><br>电影、剧集、动漫、音乐，挂满一面墙，点开就播。</p>

<p align="center">
<a href="#逛一逛">逛一逛</a>　·　<a href="#装上">装上</a>　·　<a href="#放进自己的片子">放进自己的片子</a>　·　<a href="#快捷键">快捷键</a>　·　<a href="#更多">更多</a>
</p>

<br>

## 逛一逛

### 停在哪张海报，就走进哪部片

<img src="screenshots/home.webp" width="100%" alt="鼠标依次停在不同海报上，首页跟着换">

<br>

### 每部片，用它自己的字

<img src="screenshots/titles.webp" width="100%" alt="花样年华、你的名字、我的阿勒泰、孤独摇滚、绝命毒师、海贼王的详情页">

<br>

### 灯关了，开演

<img src="screenshots/hp-detail.webp" width="100%" alt="《哈利·波特》详情页">

<img src="screenshots/hp-play.webp" width="100%" alt="播放画面">

| 拖到哪，看到哪 | 按住画面，两倍速 |
| :---: | :---: |
| <img src="screenshots/hp-scrub.webp" alt="拖动进度条时的预览"> | <img src="screenshots/hp-boost.webp" alt="按住画面两倍速"> |
| **分集和演员** | **全屏，只剩画面** |
| <img src="screenshots/hp-cast.webp" alt="分集和演职人员"> | <img src="screenshots/hp-play-2.webp" alt="播放画面"> |

<br>

### 一整面墙

| 电影 | 动漫 |
| :---: | :---: |
| <img src="screenshots/movies.webp" alt="电影"> | <img src="screenshots/anime.webp" alt="动漫"> |
| **音乐** | **专辑** |
| <img src="screenshots/music.webp" alt="音乐"> | <img src="screenshots/album.webp" alt="专辑页"> |
| **想看、在看、看完** | **片名、人名、拼音，都搜得到** |
| <img src="screenshots/marks.webp" alt="按标记筛选"> | <img src="screenshots/search.webp" alt="搜索"> |

<br>

## 装上

```bash
git clone https://github.com/Tuner12/JoyBoy-Space.git
cd JoyBoy-Space
./build.sh
ditto "JoyBoy Space.app" "/Applications/JoyBoy Space.app"
```

> [!NOTE]
> 需要 macOS 14 以上和 Xcode 命令行工具（`xcode-select --install`）。
> 近三百部作品的海报和资料已经在里面，装好就是上面的样子。影片和音乐，放你自己的。

<br>

## 放进自己的片子

```
我的片库
├── 电影
│   └── 花样年华 (2000)
│       └── 花样年华 (2000).mp4
├── 电视剧
│   └── 哈利·波特 (2026)
│       └── Season 01
│           └── 哈利·波特 S01E01 - 大难不死的男孩.mp4
└── 音乐
    └── Linkin Park - Hybrid Theory
        └── 01 Papercut.flac
```

点右上角的齿轮，选中这个文件夹。以后加了新片，按 <kbd>⌘</kbd> <kbd>R</kbd>。

片名和年份对得上，墙上那张海报就能播了。视频认 MP4、M4V、MOV。片库只读，一个字节都不会动。

<br>

## 快捷键

| | |
| :--- | :--- |
| <kbd>空格</kbd>　或单击画面 | 暂停、继续 |
| <kbd>→</kbd>　或画面，按住不放 | 两倍速，松手恢复 |
| <kbd>←</kbd> <kbd>→</kbd> | 退、进 10 秒，连按累加 |
| <kbd>↑</kbd> <kbd>↓</kbd>　<kbd>M</kbd> | 音量、静音 |
| <kbd>F</kbd>　或双击画面 | 全屏 |
| <kbd>N</kbd> | 下一集 |
| <kbd>Esc</kbd> | 返回 |
| <kbd>⌘</kbd> <kbd>F</kbd> | 搜索 |

<br>

## 更多

<details>
<summary><b>换海报、换图标</b></summary>
<br>

把图片拖到海报上就换好了。拖进详情页，竖图当海报，横图当背景。

片子旁边的 `poster.jpg`、`backdrop.jpg`、`logo.png` 会直接拿来用，音乐认 `cover.jpg` 和 `folder.jpg`。

图标：把自己的图命名为 `custom-icon.png`，放在 `build.sh` 旁边，重新构建。

</details>

<details>
<summary><b>换成自己的片单</b></summary>
<br>

片单是 `catalog/` 里的四个文本文件，一行一部，行首的 `*` 是收藏。改完运行：

```bash
python3 scripts/build-catalog.py
```

回到软件按 <kbd>⌘</kbd> <kbd>R</kbd>。海报和资料来自 Cinemeta、AniList、MusicBrainz 和 Cover Art Archive，不用账号，第一次会久一点。

- 找错了：把英文名那一列换成 IMDb 编号，动漫写成 `AniList 搜索名@IMDb 编号`。
- 换片名的字体和颜色：写在 `catalog/标题.txt`。
- 打包进软件：运行 `python3 scripts/pack-library.py`，再构建一次。

</details>

<details>
<summary><b>从 Jellyfin 搬资料</b></summary>
<br>

先用 JoyBoy Space 打开过片库，退出后运行：

```bash
python3 scripts/import-from-jellyfin.py
```

海报、简介、演员和评分会从本机的 Jellyfin 复制过来。手填过的内容会留着，想全部覆盖就加 `--overwrite`。

</details>

<details>
<summary><b>数据在哪</b></summary>
<br>

`~/Library/Application Support/JoyBoy Space/`

| | |
| :--- | :--- |
| `progress.json`　`marks.json`　`favorites.json` | 进度、标记、收藏，别删 |
| `notes.json`　`artwork/custom/` | 手填的资料、自己换的图，别删 |
| `catalog.json`　`artwork/catalog/` | 自己生成的片单，删掉就回到自带的 |
| 其他 | 缓存，会重新生成 |

</details>

<details>
<summary><b>看代码</b></summary>
<br>

SwiftUI 和 AVKit，没有第三方依赖。没有账号，没有服务器，软件不联网。

```
Sources/LocalCinemaCore   扫描、片单、搜索、进度
Sources/LocalCinema       界面和播放器
Resources/library         自带的海报和资料
Tests                     swift test
```

不少 MP4 把 HEVC 标成 `hev1`，苹果的播放框架打不开。`HEVCTagPatch` 在内存里把它改成 `hvc1`，照样硬件解码，文件不动。

</details>

<br>

## 许可

代码是 [MIT](LICENSE)。

海报、剧照、片名艺术字、专辑封面和人物照片的版权归各自的权利人，不在 MIT 范围内，只用来展示个人片单。需要撤下某张，提个 issue，会尽快删除。
