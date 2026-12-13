<p align="center">
  <img src="./docs/tide.svg" width="100%" alt="Tide · Music for macOS" />
</p>

<h1 align="center">潮汐音乐</h1>

<p align="center">
  为 Mac 打造的原生音乐播放器。把本地收藏、在线曲库和同步歌词放在同一个窗口里。
</p>

<p align="center">
  <strong>0.7.0</strong>　 ·　 macOS　 ·　 Apple Silicon　 ·　 SwiftUI + AVFoundation
</p>

<p align="center">
  <a href="#开始使用">开始使用</a>　 /　 <a href="#播放与歌词">播放与歌词</a>　 /　 <a href="#从源码构建">从源码构建</a>　 /　 <a href="#开发指南">开发指南</a>
</p>

## 开始使用

打开 Tide，输入歌名，按 <kbd>Return</kbd>。如果有很多同名版本，试试把歌手也写进去，例如 `林俊杰 背对背拥抱`。搜索会处理简繁体、大小写和常见分隔符，优先显示歌名与歌手都匹配的结果。

| 想听什么 | 从这里开始 |
| --- | --- |
| 一首指定的歌 | 在顶部选择曲库，或用「聚合搜索」同时查询多个曲库。点歌曲开始播放，右键可把它加入当前队列。 |
| Mac 上的收藏 | 进入「本地音乐」点「导入」，一次可以选择多个文件。移动原文件后需要重新导入。 |
| 平时常听的风格 | 打开「为你推荐」。收藏和最近播放会影响排序。点减号隐藏不感兴趣的曲目。 |
| 不用选歌的背景音乐 | 在「音源管理」里选择纯音乐，或打开 SomaFM 的连续直播频道。 |

## 播放与歌词

**封面随歌切换，播放栏始终留在底部。** 在队列和歌词间切换时，按 <kbd>Space</kbd> 就能暂停或继续。播放栏支持拖动进度、调节音量、随机播放和单曲循环。

要为本地录音配上歌词，把同名的 UTF-8 歌词文件放在音频旁边。比如 `歌手 - 歌名.flac` 对应 `歌手 - 歌名.lrc`。也可以在歌词页点「导入 LRC」。

- **跳到某一句**　播放完整曲目时，点击对应歌词即可跳转。
- **校准时间**　用「− 0.5 秒」或「+ 0.5 秒」调整。Tide 会记住每首歌的偏移量。
- **找到刚才那首歌**　播放满 5 秒后，曲目会出现在「最近播放」里。

> [!NOTE]
> **全曲、试听和直播** 会分别标注。部分曲目需要账号权限，只有试听时可单独点选片段，或打开官方页面。直播没有固定时长，无法拖动进度。

<details>
<summary><strong>内置服务与扫码登录</strong></summary>

应用启动时自动运行内置服务，退出时一同关闭。日常播放无需手动安装 Node.js、启动服务器或导入音源脚本。

需要账号权限时，在「音源管理」选择扫码登录，用对应平台的手机应用扫码并确认。扫码会授权内置的第三方客户端，确认前请核对登录提示。会话只保留在服务进程内存中，可随时退出登录。官方网页和内置服务各自管理登录状态。

可播放范围由服务方、地区和账号权限决定。对于按歌曲 ID 请求的版本，Tide 保留原曲标识。其他曲库的自动匹配会核对歌名、歌手和时长，但相同信息仍可能对应不同录音。

</details>

<details>
<summary><strong>哪些数据留在 Mac 上？</strong></summary>

收藏、播放历史、隐藏记录、本地路径和歌词偏移保存在本机。可在「最近播放」清空历史。

单独搜索将关键词交给选中的曲库。聚合搜索会将关键词发往多个服务。自动匹配可能向其他曲库发送歌名和歌手，推荐会查询常听的歌手。默认曲库按歌曲 ID 获取歌词，其他曲目可选用 [LRCLIB](https://lrclib.net/) 匹配，匹配时会发送歌名与歌手。

</details>

## 从源码构建

准备一台 **Apple Silicon Mac**，安装 Xcode Command Line Tools、Git 和 npm。首次构建需要联网下载锁定的依赖。

```bash
git clone https://github.com/aloozi/new-music.git
cd new-music
bash build.sh
open "outputs/潮汐音乐.app"
```

[构建脚本](./build.sh) 编译 Swift 源码、生成封面和图标、打包运行环境，并检查服务版本、代码签名和内置测试。成功后可在 `outputs/` 找到应用和 `Tide-arm64.zip`。构建产物使用本地临时签名，未经 Apple 公证。

## 开发指南

| 模块 | 入口 | 职责 |
| --- | --- | --- |
| 窗口与交互 | [Screen.swift](./Sources/Screen.swift) · [Player.swift](./Sources/Player.swift) | 页面切换、播放队列、收藏和历史 |
| 搜索与发现 | [Search.swift](./Sources/Search.swift) · [Discover.swift](./Sources/Discover.swift) | 关键词归一化、版本排序、去重与推荐 |
| 播放与歌词 | [Playback.swift](./Sources/Playback.swift) · [Lyrics.swift](./Sources/Lyrics.swift) | 音频与时长检查、时间标签解析 |
| 内置服务 | [Embedded.swift](./Sources/Embedded.swift) · [bridge.cjs](./Service/bridge.cjs) | 子进程生命周期、请求分发与会话管理 |
| 版本与自测 | [依赖锁文件](./Service/package-lock.json) · [App.swift](./Sources/App.swift) | 固定依赖版本、验证响应解析和播放逻辑 |

内置服务通过标准输入输出管道与主应用通信，默认不监听 HTTP 端口。开发时也可以在「音源管理」指定 `127.0.0.1` 上的兼容服务端口。内置会话凭据不会转发给该服务。

---

**音乐与致谢**　纯音乐选曲来自 [Kevin MacLeod](https://incompetech.com/music/royalty-free/licenses/)，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 授权，通过原站在线播放。另可探索 [Audius](https://audius.co/) 和 [SomaFM](https://somafm.com/)。第三方音乐的权利归各自权利人所有。
