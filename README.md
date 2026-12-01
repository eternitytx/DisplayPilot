# DisplayPilot：Mac 外接 4K 高刷电竞屏与双屏排障工具

[简体中文](README.md) · [English](README.en.md) · [日本語](README.ja.md)

Mac 接一台 4K 160Hz 电竞屏，再接一台 4K 60Hz 副屏，可能出现副屏无信号、插拔后主屏闪黑，或高刷 HiDPI 下无法开启 HDR。DisplayPilot 是面向 Apple Silicon Mac 的原生菜单栏工具，可以读取实际输出时序、导出 EDID，并对已验证的显示器做运行时 EDID 覆写。

[下载 Apple Silicon 预览版（DMG）](https://github.com/eternitytx/DisplayPilot/releases/download/v1.3.7-preview.4/DisplayPilot-macOS-arm64-preview.dmg) · [发布说明与校验文件](https://github.com/eternitytx/DisplayPilot/releases/tag/v1.3.7-preview.4) · [用自己的 AI 适配](#ai-setup)

## 为什么 Mac 认得副屏，副屏却没有画面

在一例 M5 MacBook Pro 搭配 4K 240 Hz 主屏的双屏故障中，Apple 工程师确认两条显示管线都分给了先接入的主屏，副屏因此无法点亮（[Apple 工程师对 M5 案例的说明](https://developer.apple.com/forums/thread/814201)）。

本项目的实测环境是 M4 Pro 搭配 4K 160Hz 的 KTC M27P6S。调整主屏在 USB-C 上宣告的 EDID，使它以单管线输出后，得到主屏 4K 144 Hz HDR + 副屏 4K 60 Hz。144 Hz 是这台机器、这台显示器和这个接口上的结果，不是通用的管线上限。

维护者的结论是：在这类 Mac 笔记本 4K 160Hz 主屏加 4K 60Hz 副屏的管线分配问题中，涉及的芯片为 M4、M5 和 M4 Pro。原理和证据的适用边界见[显示管线与双管线合并科普](docs/mac-4k160-dual-display.md)。

## 下载

[下载 Apple Silicon 预览版（DMG）](https://github.com/eternitytx/DisplayPilot/releases/download/v1.3.7-preview.4/DisplayPilot-macOS-arm64-preview.dmg) · [发布说明与校验文件](https://github.com/eternitytx/DisplayPilot/releases/tag/v1.3.7-preview.4)

适用于配备 Apple 芯片的 Mac。Preview 4 使用临时签名，尚未经过 Apple 公证。

## 安装和首次使用

1. 打开下载的 DMG，将 DisplayPilot 拖到磁盘映像中的 Applications 文件夹。
2. 在访达的「应用程序」中打开 DisplayPilot，点击屏幕顶部菜单栏的 DisplayPilot 图标查看外接屏。
3. 如需用键盘亮度键控制外接屏，在应用设置中启用亮度键，并按提示授予辅助功能权限。只用菜单栏滑块可跳过此步。

首次打开提示「无法验证开发者」时，请先确认安装包来自本仓库的发布页。如果信任该预览版，可在尝试打开后前往「系统设置 → 隐私与安全性」，在「安全性」中找到 DisplayPilot，点「仍要打开」并确认。受管理的 Mac 可能需要管理员批准。参见 [Apple 官方首次打开说明](https://support.apple.com/zh-cn/102445)。

## 兼容范围

| 功能 | 条件 |
| --- | --- |
| 打开菜单栏、读取外接屏当前模式 | 配备 Apple 芯片（M 系列）的 Mac，构建目标为 macOS 14 或更高版本 |
| 半透明面板 | macOS 26 起使用原生玻璃，较早版本使用系统视觉效果材质 |
| 亮度和调色 | macOS 提供匹配的显示服务，且显示器响应相应的 DDC/CI 指令 |
| 限制单显示管线 | 自动配置仅匹配已验证的 KTC M27P6S EDID 指纹；其他型号、接口和固件需分别测试 |

从 preview.3 起，匹配 HDMI 和 USB-C 的已验证配置时，允许 EDID 基础块中的四字节序列号因设备而异，修补会保留本机序列号。

芯片架构覆盖与具体机型的实屏验证是两项独立的检查。USB-C、HDMI 和扩展坞可能提供不同的显示能力。系统回读成功后，仍需确认显示器面板实际有画面。

诊断中的 `factory-bytes` 表示读回的 EDID 与已验证的原厂配置一致。相同字节也可能来自软件覆写，单靠哈希无法判断覆写开关是否开启。

## 版本差异

| 功能 | preview.4 | 仅主分支 |
| --- | --- | --- |
| `list`、`dump`、`modes` 按设备读取和导出 EDID | ✓ | |
| 导出报告时自动生成 `candidate-N.bin`，`candidate` 命令 | ✓ | |
| `filter-timings` | ✓ | |
| `filter-displayid`（自 preview.2 起） | ✓ | |
| `brightness` 命令；`ddc-scan`、`hud` 支持 `--match` | | ✓ |
| 「恢复 160 Hz」显式关闭运行时覆写并回读检查 | | ✓ |

主分支的「恢复 160 Hz」会先显式关闭运行时覆写，再检查读回的 EDID 和输出模式。

## 命令行

命令行工具位于应用包内：

```sh
/Applications/DisplayPilot.app/Contents/Helpers/displaypilot list
/Applications/DisplayPilot.app/Contents/Helpers/displaypilot-probe
```

### 读取与导出（preview.4）

运行 `displaypilot list`，把输出中的完整显示器名称或注册表路径传给下面的命令。同名设备请使用路径。

```sh
displaypilot dump --match "名称或路径" --out screen.bin
displaypilot modes --match "名称或路径"
```

`dump` 导出当前生效的 EDID；`modes` 列出能唯一关联到 CoreGraphics 的设备模式。这两个读取命令也适用于系统提供可读 AV 服务的其他品牌显示器。

### 亮度控制（仅主分支）

```sh
displaypilot brightness --match "名称或路径" 40
```

对支持 DDC/CI 的 SDR 外接屏设置 40% 背光。省略百分比则读取亮度的硬件原始值与最大值。`ddc-scan` 和 `hud` 使用相同的目标选项；现有脚本省略 `--match` 时仍默认使用 M27P6S。

### 导出诊断报告

在菜单栏面板打开「设置 → 诊断 → 导出显示报告…」并选择保存位置即可，无需安装开发工具。每次导出会生成独立的 DisplayProbe 文件夹。命令行 `displaypilot-probe` 默认输出到当前目录；开发者也可运行 `swift Tools/probe-displays.swift`。

完整报告附带当前生效的 EDID，分享前请检查设备标识。报告中的 `summary.txt` 适合分享：它列出驱动报告的管线数和当前分辨率下的候选刷新率，省略 EDID 指纹、序列号字段和注册表路径。显示器是否真正出图仍需人眼确认。

### 离线分析未知型号（preview.4）

菜单栏应用导出报告时，会按显示器自动生成可供审查的 `candidate-N.bin`，并把匹配结果写入 `summary.txt`。独立运行 Swift 脚本时只导出原始诊断资料。

```sh
displaypilot candidate report.json effective-1.bin candidate.bin
```

前两个文件须取自同一次新版诊断导出。命令会核对文件名、EDID 哈希和帧缓冲的对应关系，在当前物理分辨率下选出驱动列为单管线、且与 EDID 活动尺寸、总像素和刷新率相符的最高刷新率详细时序。输出仅供离线审查，HDR、其他通告格式以及实际管线分配仍需验证。

```sh
displaypilot filter-timings INPUT MAX_HZ MAX_MHZ OUTPUT
```

同时检查基础块、CTA 详细时序和 DisplayID 详细时序，生成候选 EDID。它保留首条基础详细时序和 CTA 原生时序，遇到需要重排保留条目的情况会停止。CTA 视频格式码、范围描述符和其他时序来源仍需单独核对。输出的偏移量对应输入文件，命令不会改变当前显示状态。

```sh
displaypilot filter-displayid INPUT MAX_HZ MAX_MHZ OUTPUT
```

按指定的刷新率与像素时钟上限，过滤 DisplayID 1.2/1.3 Type I 和 2.0 Type VII 标准长度逐行时序。其余 EDID 块保持不变，输出被删除条目的绝对偏移量，并重新计算两层校验和。基础块和 CTA 块中的时序仍需审核。时钟上限请按目标机器和接口确定。

<a id="ai-setup"></a>

## 用自己的 AI 适配

如果你用的是另一款电竞屏，可以把下面整段复制给能在 Mac 上运行命令的 AI 编程工具，无需先知道显示器型号。第一轮只读取本机数据；普通聊天工具也可以先给出采集命令，等你贴回结果再继续。

```text
请帮我给这台 Apple Silicon Mac 和实际连接的显示器构建一个本地适配工具。目标是两屏都有画面、副屏保持原有刷新率，并在主屏尽量保留我常用的桌面缩放、高刷和 HDR。参考 https://github.com/eternitytx/DisplayPilot ，优先复用仓库的探测脚本和解析代码。

第一轮只读。自动识别 Mac、系统版本、两块屏幕和端口，记录当前桌面缩放、渲染尺寸、物理输出时序、HDR 状态和驱动报告的管线数。将每块屏当前生效的完整 EDID 分别保存在本地；已有覆写时标明来源未知。无法执行命令就给我可直接运行的采集步骤，等我发结果。请我确认哪块屏实际有画面。

第二轮根据同一次采集的报告和 EDID，把驱动列为单管线的候选与 EDID 中当前接口、当前分辨率的原有时序逐项比对。驱动未报告时，只列像素时钟并标为待测。试切后以驱动实际管线数和两块实屏出图为准。检查基础块、CTA、DisplayID 和范围描述符，保留设备身份及 HDR 能力声明，复核校验和。用一张表告诉我保留或移除了哪些时序、理由是什么、哪些仍未知。不要照搬 KTC 的 EDID、144 Hz、1.37 GHz 或另一个接口的时序。证据不足就列出缺项。

最后交付可复现的本机脚本、运行命令、候选文件（如有）和恢复方法。需要试切时先征得我确认，备份显示模式和覆写状态，先验证独立超时回退能恢复原配置；恢复条件不明就停在离线阶段。只用软件运行时覆写，禁止向显示器物理 EDID EEPROM 写入。一档一试；两块屏实际亮起、刷新率和 HDR 核对无误后，再由我确认保留。第一轮不要安装守护进程。
```

## 从源码构建

开发环境需要带 macOS 26 或更新 SDK 的 Xcode 或 Command Line Tools。普通用户安装发布页的 DMG 时无需开发工具。

```sh
sh release.sh --preview
```

预览版磁盘映像和 SHA-256 文件生成于 `dist/`，可用 `DISPLAYPILOT_BUILD_CACHE` 指定构建缓存路径。

正式构建前，在本机钥匙串配置 Developer ID Application 证书和 notarytool 凭据，设置 `DISPLAYPILOT_SIGN_IDENTITY` 与 `DISPLAYPILOT_NOTARY_PROFILE`，然后运行 `sh release.sh`。脚本会依次执行签名、公证、装订和 Gatekeeper 检查，成功后生成分发文件。

GitHub Actions 构建模板位于 `ci/build.yml`，仓库维护者可将其放入 `.github/workflows/build.yml` 启用。

## 反馈

如果你在其他 Mac 或显示器上试用，欢迎提交设备型号、连接方式和实际出图结果，也可以只分享诊断摘要 `summary.txt`。

[提交兼容性实测](https://github.com/eternitytx/DisplayPilot/issues/new?template=display-compatibility.yml)
