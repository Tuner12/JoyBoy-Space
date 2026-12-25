<p align="center"><img src="screenshots/icon.png" width="128" alt="图标：戴草帽的播放键"></p>
<h1 align="center">JoyBoy Space</h1>
<p align="center">把自己喜欢的电影、剧集、动漫和音乐放在一面墙上，本地有文件的点开就播。</p>

![首页](screenshots/home.jpg)

自带将近三百部作品的海报和资料，下载构建后打开就是截图里的这面海报墙。影片和音乐要自己准备。

一个原生的 Mac 软件，用 SwiftUI 和 AVKit 写成。没有账号，没有服务器，软件本身不联网，片库硬盘始终只读。需要 macOS 14 或更新的系统。

## 首页

底部一排排海报可以左右滑，鼠标停在哪张上面，大图就换成哪一部。右下角带播放标记的，说明硬盘里已经有文件。

![鼠标停在海报上](screenshots/home-hover.jpg)

| 往下滑是各个分类 | 剧集、动漫和音乐接在后面 |
| --- | --- |
| ![电影](screenshots/home-rails.jpg) | ![剧集](screenshots/home-rails-2.jpg) |

| 电影 | 动漫 | 音乐 |
| --- | --- | --- |
| ![电影](screenshots/movies.jpg) | ![动漫](screenshots/anime.jpg) | ![音乐](screenshots/music.jpg) |

每部影剧可以标“想看”“在看”“看完”，没有片源的也能标：在详情页点，或者右键点海报。硬盘里有文件的会跟着播放自动变，剧集还会显示看到第几集。标过以后，分类页可以按标记筛选，首页会多出一排“想看”。

![按标记筛选](screenshots/marks.jpg)

按 ⌘F 搜索，片名、原名、导演、演员、歌手、歌名都能搜，也认拼音和首字母，比如 `hynh` 能找到《花样年华》。在详情页点人名，会列出这个人的其他作品。

| 搜索 | 专辑 |
| --- | --- |
| ![搜索王家卫](screenshots/search.jpg) | ![专辑页](screenshots/album.jpg) |

## 点进去以后

标题用的是每部作品自己的片名艺术字。以《哈利·波特》为例：

![详情页](screenshots/hp-detail.jpg)

![分集和演职人员](screenshots/hp-cast.jpg)

![播放](screenshots/hp-play.jpg)

![播放](screenshots/hp-play-2.jpg)

| 拖动进度条，画面跟着走 | 按住画面 2 倍速，松手恢复 |
| --- | --- |
| ![拖动进度条](screenshots/hp-scrub.jpg) | ![按住 2 倍速](screenshots/hp-boost.jpg) |

## 安装

先装好 Xcode 或命令行工具（`xcode-select --install`），然后：

```bash
git clone https://github.com/Tuner12/JoyBoy-Space.git
cd JoyBoy-Space
./build.sh
ditto "JoyBoy Space.app" "/Applications/JoyBoy Space.app"
```

`build.sh` 会跑测试、编译、打包并做本地签名，不需要开发者账号。更新时先退出软件，再重新执行后两行。每次重新构建，签名都会变，macOS 会再问一次硬盘权限。

## 使用

### 1. 选片库文件夹

没有片源也能直接逛。有片源的话，在右上角的齿轮里选一个文件夹，里面放“电影”“电视剧”“音乐”中的任意几个：

```
电影/片名 (年份)/片名 (年份).mp4
电视剧/剧名 (年份)/Season 01/剧名 S01E01 - 集名.mp4
音乐/歌手 - 专辑/01 歌名.m4a
音乐/歌手/专辑/01 歌名.flac
音乐/歌手 - 歌名.mp3
```

片库在外接硬盘上时，macOS 会问是否允许访问“可移除的宗卷”，不允许就读不到。放进新文件后按 ⌘R 刷新。

- 视频支持 MP4、M4V、MOV。MKV 等格式放不了，会列在右上角的齿轮菜单里。
- 同文件夹里的 `poster.jpg`、`folder.jpg`、`cover.jpg`、`backdrop.jpg`、`logo.png` 会直接使用。没有海报时，从视频里截一帧。
- 把图片拖到海报上可以换海报。拖到详情页时，竖图当海报，横图当背景。

### 2. 改片单

软件自带将近三百部影剧、动漫和专辑的海报、剧照、片名艺术字和简介，下载后不用另外准备。把片源放进片库，片名和年份对得上，那张海报就能直接播放。

想换成自己喜欢的，就改 `catalog/` 里的电影、剧集、动漫、音乐四个文本文件。每行一条，用 `|` 分隔，第一行写着每一列是什么，第一列写 `*` 表示收藏。改完运行：

```bash
python3 scripts/build-catalog.py
```

然后在软件里按 ⌘R。结果存在本机的数据文件夹里，从这时起软件只用你自己的这一份，不再用自带的。第一次运行要重新下载全部图片，会比较久。想把自己的片单也打进软件，再运行 `python3 scripts/pack-library.py`，然后重新构建。

只有 `build-catalog.py` 会联网，而且只在你运行它的时候。影视资料来自 Cinemeta，动漫来自 AniList，音乐来自 MusicBrainz 和 Cover Art Archive，都不用账号。脚本最后会列出没找到或需要核对的条目。影视搜错时，把英文名那一列换成 IMDb 编号（`tt` 开头）；动漫写成“AniList 搜索名@IMDb 编号”。

片名默认用官方的片名艺术字，深色的会自动提亮。没有艺术字的，按类型配一种字体。想自己指定，就写在 `catalog/标题.txt` 里：`片名|字体|颜色|剧照`。字体可以写宋体、黑体、楷体、行楷、隶书、细隶、魏碑、圆体、娃娃体、手札体、翩翩体、凌慧体、雅痞、仿宋，都是 macOS 自带的，没装的会退回宋体。

### 3. 从 Jellyfin 搬资料（可选）

本机 Jellyfin 已经下载过的海报、背景、片名艺术字、简介、演职人员和社区评分可以直接复制过来，只读 Jellyfin，不联网：

```bash
python3 scripts/import-from-jellyfin.py
```

先用 JoyBoy Space 扫描过一次，退出软件再运行。可以重复运行：手填的评分和已有的简介会保留，想用 Jellyfin 的内容覆盖就加 `--overwrite`。

### 播放时的操作

| 操作 | 作用 |
| --- | --- |
| 单击画面、空格 | 暂停 / 继续 |
| 按住画面、按住 → | 2 倍速，松手恢复；已经是 2 倍时按住是 3 倍 |
| 双击画面、F | 切换全屏 |
| ← → | 快退 / 快进 10 秒，连按会累加 |
| ↑ ↓、M | 音量、静音 |
| N | 下一集 |
| 拖进度条 | 画面跟着走，按 Esc 放弃这次拖动 |
| Esc | 退出播放；在详情页是返回 |

右上角的齿轮里可以关掉“播放时自动全屏”和“自动播放下一集”，也可以更换片库文件夹。音乐从头到尾放完一张专辑，键盘上的播放键也能控制。

### 数据放在哪里

都在 `~/Library/Application Support/JoyBoy Space/`：

| 文件 | 内容 |
| --- | --- |
| `progress.json`、`marks.json`、`favorites.json` | 观看进度、标记和收藏，不要删 |
| `notes.json` | 简介、类型、评分和演职人员，手填的也在这里，不要删 |
| `artwork/custom/` | 自己换的图，还有从 Jellyfin 复制来的，不要删 |
| `catalog.json`、`artwork/catalog/` | 片单脚本生成的，删掉就变回软件自带的 |
| `artwork/generated/`、`library.json`、`media-info.json` | 缓存，删了会重新生成 |

### 换图标

默认图标是用代码画的，一共三个方案，用 `ICON=1 ./build.sh`、`ICON=2`、`ICON=3` 切换。想用自己的图片，就放到 `build.sh` 旁边，命名为 `custom-icon.png`（也可以是 jpg 或 heic），再构建一次。

## 代码结构

工程内部的代号是 LocalCinema。

- `Sources/LocalCinemaCore`：扫描、文件名解析、片单、搜索、观看进度、`hev1` 兼容读取。没有界面代码。
- `Sources/LocalCinema`：界面、视频播放器和音乐播放。
- `Resources/library`：自带的片单、图片和资料。
- `Tests`：核心库的测试，用 `swift test` 运行。

关于 `hev1`：不少 MP4 把 HEVC 视频标成 `hev1`，而苹果的播放框架只认 `hvc1`，会直接拒绝打开。`HEVCTagPatch` 和 `MediaAsset` 在读进内存时替换这 4 个字节，画面仍由硬件解码，硬盘上的文件不变。

## 许可

代码用 [MIT 许可](LICENSE)，只包括代码。仓库里没有影片和音乐。

`Resources/library/` 和截图里的海报、剧照、片名艺术字、专辑封面和人物照片，版权归各自的权利人，不在 MIT 许可范围内，只用来展示个人片单。权利人如果希望撤下某张图片，请提 issue，会尽快删除。
