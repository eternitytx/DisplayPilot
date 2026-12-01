# DisplayPilot

DisplayPilot 是面向 Apple 芯片 Mac 的外接显示器菜单栏工具。它显示当前缩放和刷新率，在硬件支持时调节背光、对比度和 RGB 增益，并可为经过验证的显示器限制 EDID 时序。

## 下载

[下载 Apple Silicon 预览版（DMG）](https://github.com/liupei86/DisplayPilot/releases/download/v1.3.7-preview.2/DisplayPilot-macOS-arm64-preview.dmg) · [发布说明与校验文件](https://github.com/liupei86/DisplayPilot/releases/tag/v1.3.7-preview.2)

当前预览包使用临时签名，首次打开可能被 Gatekeeper 拦截。需要在组织管理的 Mac 上使用时，请遵循管理员的安装策略。已验证配置见下表。

## 安装和首次使用

正式分发包名为 `DisplayPilot-macOS-arm64.dmg`。打开磁盘映像，将 DisplayPilot 拖到 Applications，然后从「应用程序」打开。面板位于菜单栏。亮度快捷键需要辅助功能权限，菜单栏滑块可单独使用。文件名含 `preview` 的构建供开发验证，使用临时签名。

## 兼容范围

| 功能 | 条件 |
| --- | --- |
| 打开菜单栏、读取外接屏当前模式 | 配备 Apple 芯片（M 系列）的 Mac，构建目标为 macOS 14 或更高版本 |
| 半透明面板 | macOS 26 起使用原生玻璃，较早版本使用系统视觉效果材质 |
| 亮度和调色 | macOS 提供匹配的显示服务，且显示器响应相应 DDC/CI 指令 |
| 限制单显示管线 | 当前自动配置匹配已验证的 KTC M27P6S EDID 指纹。其他型号、接口和固件需分别测试 |

芯片架构覆盖与具体机型的实屏验证是两项独立的检查。USB‑C、HDMI 和扩展坞可能提供不同的显示能力。系统回读成功后，仍需确认显示器面板实际有画面。

## 命令行和兼容性报告

应用附带命令行工具。运行以下命令读取外接屏列表：

```sh
/Applications/DisplayPilot.app/Contents/Helpers/displaypilot list
```

在菜单栏设置的「诊断 → 导出显示报告…」中选择保存文件夹即可，无需安装 Swift。命令行入口为 `/Applications/DisplayPilot.app/Contents/Helpers/displaypilot-probe`。开发者也可运行 `swift Tools/probe-displays.swift` 导出当前有效 EDID 和驱动时序。报告写入当前目录下新建的 DisplayProbe 文件夹。分享前请检查 EDID 中的设备序列号等标识。

报告中的 `summary.txt` 适合分享；它列出驱动报告的管线数和当前分辨率下的候选刷新率，省略 EDID 指纹、序列号字段和注册表路径。显示器是否真正出图仍需要人眼确认。

### 离线分析未知型号

`displaypilot filter-displayid INPUT MAX_HZ MAX_MHZ OUTPUT` 用用户指定的刷新率与像素时钟上限过滤 DisplayID 1.2/1.3 Type I、2.0 Type VII 标准长度逐行时序。它保留其余 EDID 块，输出删除条目的绝对偏移量，重新计算两层校验和。基础块和 CTA 块中的时序仍需审核；命令仅生成本地候选文件。请按目标机器和接口确定时钟上限。此命令包含在 preview.2 下载包中。

## 从源码构建

开发环境使用带 macOS 26 或更新 SDK 的 Xcode 或 Command Line Tools。普通用户安装正式 DMG 时无需安装开发工具。

```sh
sh release.sh --preview
```

预览版磁盘映像和 SHA-256 文件生成于 `dist/`。可用 `DISPLAYPILOT_BUILD_CACHE` 指定构建缓存路径。正式构建前在本机钥匙串配置 Developer ID Application 证书和 notarytool 凭据，设置 `DISPLAYPILOT_SIGN_IDENTITY` 与 `DISPLAYPILOT_NOTARY_PROFILE`，运行 `sh release.sh`。正式脚本执行签名、公证、装订和 Gatekeeper 检查，成功后生成分发文件。

GitHub Actions 构建模板位于 `ci/build.yml`。仓库维护者可以将其放入 `.github/workflows/build.yml` 启用。
