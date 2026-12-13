# 潮汐音乐 Tide

SwiftUI + AVFoundation 原生 macOS 播放器。以大封面、随曲变化的深色背景和常驻控制栏为主。首版在 Apple Silicon、macOS 26.2 上构建。

## 运行

安装 Xcode Command Line Tools 后，在项目根目录执行

```sh
bash build.sh
open outputs/潮汐音乐.app
```

脚本使用系统 Swift 编译器，生成图标和封面，进行本地临时签名，验证签名并自测三段原创音频、封面与模拟 LX 解析。压缩包位于 outputs，仅针对构建机架构。未经过 Apple 公证。

## 使用

- 点击播放或按空格试听内置曲目。播放栏支持拖动进度、调节音量、列表循环、随机、单曲循环。
- 在本地音乐页导入系统支持的音频文件。应用记住原路径，移动文件后需要重新导入。收藏和本地列表保存在当前用户的偏好设置中。
- 输入歌名或歌手，回车搜索 Apple 美国区目录中的试听片段。点击歌曲会把当前列表设为队列，右键可单独加入队列。
- 音源管理可选择本地 UTF-8 .js 文件。启用后搜索使用网易云接口，播放调用 LX 的 wy / musicUrl。退出后自动停用。

## 音源范围

参考 [LX Music Desktop](https://github.com/lyswhut/lx-music-desktop) 与 [pdone 音源目录](https://github.com/pdone/lx-music-source)。未内置第三方脚本。JavaScriptCore 子进程仅实现部分 lx.on、send、request 和 EVENT_NAMES，不提供完整 LX 工具库、Node 环境或其他平台接口。部分脚本可能不兼容，第三方目录和链接也可能失效。

仅使用可信且获授权的音源。脚本可通过 HTTPS 访问网络或内网并传输选中曲目的信息。独立进程及 15 秒超时不能替代安全沙箱。自测使用模拟脚本，不验证第三方服务可用性。
