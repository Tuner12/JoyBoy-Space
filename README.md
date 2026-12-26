<p align="center"><img src="screenshots/banner.webp" width="100%" alt="JoyBoy Space，Mac 本地影视和音乐播放器"></p>

<p align="center">
<a href="#截图">截图</a> · <a href="#安装">安装</a> · <a href="#片库">片库</a> · <a href="#快捷键">快捷键</a> · <a href="#许可">许可</a>
</p>

<img src="screenshots/home.webp" width="100%" alt="首页">

## 截图

<img src="screenshots/detail.webp" width="100%" alt="详情页">

<img src="screenshots/player.webp" width="100%" alt="播放">

<img src="screenshots/library.webp" width="100%" alt="电影、动漫、音乐和专辑">

## 安装

需要 macOS 14 以上和 Xcode 命令行工具（`xcode-select --install`）。

```bash
git clone https://github.com/Tuner12/JoyBoy-Space.git
cd JoyBoy-Space
./build.sh
ditto "JoyBoy Space.app" "/Applications/JoyBoy Space.app"
```

仓库不含影片和音乐。

## 片库

```
片库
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

在右上角的齿轮里选这个文件夹。加了新文件，按 <kbd>⌘</kbd> <kbd>R</kbd> 刷新。

视频支持 MP4、M4V、MOV。片名和年份要和片单里的一致。

## 快捷键

| 按键 | 作用 |
| :--- | :--- |
| <kbd>空格</kbd> <kbd>K</kbd> 或单击画面 | 暂停、继续 |
| <kbd>←</kbd> <kbd>→</kbd> 或 <kbd>J</kbd> <kbd>L</kbd> | 10 秒；加 <kbd>⌥</kbd> 3 秒，加 <kbd>⇧</kbd> 1 分钟 |
| 按住 <kbd>→</kbd> 或按住画面 | 2 倍速 |
| <kbd>,</kbd> <kbd>.</kbd> | 上一帧、下一帧 |
| <kbd>0</kbd> – <kbd>9</kbd> | 跳到 0% – 90% |
| <kbd>⌫</kbd> | 回到跳转前的位置 |
| <kbd>[</kbd> <kbd>]</kbd> <kbd>\</kbd> | 减速、加速、原速 |
| <kbd>↑</kbd> <kbd>↓</kbd> <kbd>M</kbd> | 音量、静音 |
| <kbd>D</kbd> | 对白增强 |
| <kbd>C</kbd> <kbd>A</kbd> | 字幕、音轨 |
| <kbd>N</kbd> <kbd>⇧</kbd><kbd>P</kbd> <kbd>E</kbd> | 下一集、上一集、选集 |
| <kbd>F</kbd> 或双击画面 | 全屏 |
| <kbd>Z</kbd> | 铺满 |
| <kbd>I</kbd> <kbd>P</kbd> | 小窗 |
| <kbd>S</kbd> <kbd>⇧</kbd><kbd>S</kbd> | 截图、拷贝截图 |
| <kbd>Esc</kbd> | 返回 |

片库里用方向键选片，<kbd>回车</kbd> 打开，<kbd>⌘</kbd> <kbd>F</kbd> 搜索。

## 其他

<details>
<summary><b>更换海报和图标</b></summary>
<br>

把图片拖到海报上。拖到详情页时，竖图当海报，横图当背景。

也可以放在影片旁边：`poster.jpg`、`backdrop.jpg`、`logo.png`；音乐用 `cover.jpg` 或 `folder.jpg`。

图标：命名为 `custom-icon.png`，放在 `build.sh` 旁边，重新构建。

</details>

<details>
<summary><b>修改片单</b></summary>
<br>

改 `catalog/` 里的文本文件，一行一部，行首的 `*` 表示收藏。然后运行：

```bash
python3 scripts/build-catalog.py
```

回到软件按 <kbd>⌘</kbd> <kbd>R</kbd>。海报和资料来自 Cinemeta、AniList、MusicBrainz 和 Cover Art Archive，不用账号。

- 匹配错误：把英文名那一列换成 IMDb 编号，动漫写成 `AniList 搜索名@IMDb 编号`。
- 片名的字体和颜色：`catalog/标题.txt`。
- 打包进软件：运行 `python3 scripts/pack-library.py`，再构建一次。

</details>

<details>
<summary><b>从 Jellyfin 导入</b></summary>
<br>

先用 JoyBoy Space 打开过片库，退出后运行：

```bash
python3 scripts/import-from-jellyfin.py
```

从本机的 Jellyfin 复制海报、简介、演员和评分。手填过的内容会保留，加 `--overwrite` 全部覆盖。

</details>

<details>
<summary><b>数据位置</b></summary>
<br>

`~/Library/Application Support/JoyBoy Space/`

| 文件 | 内容 |
| :--- | :--- |
| `progress.json`　`marks.json`　`favorites.json` | 进度、标记、收藏，别删 |
| `notes.json`　`artwork/custom/` | 手填的资料、自己换的图，别删 |
| `catalog.json`　`artwork/catalog/` | 自己生成的片单，删掉后恢复自带的 |
| `tracks.json`　`browse.json`　`continue-hidden.json` | 音轨、排序、搜索记录，删掉恢复默认 |
| 其他 | 缓存，会重新生成 |

</details>

<details>
<summary><b>代码结构</b></summary>
<br>

SwiftUI 和 AVKit，没有第三方依赖。

```
Sources/LocalCinemaCore   扫描、片单、搜索、进度
Sources/LocalCinema       界面和播放器
Resources/library         自带的海报和资料
Tests                     swift test
```

标成 `hev1` 的 HEVC 视频，AVFoundation 打不开。`HEVCTagPatch` 在内存里把标记改成 `hvc1`，不改文件。

</details>

## 许可

代码使用 [MIT 许可](LICENSE)。

海报、剧照、片名艺术字、专辑封面和人物照片的版权归各自的权利人，不在 MIT 范围内，只用来展示个人片单。如需撤下，请提 issue。
