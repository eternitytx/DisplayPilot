# macOS 显示管线：为什么一块 4K 高刷屏会让另一块屏无信号？

[简体中文](mac-4k160-dual-display.md) · [English](mac-4k160-dual-display.en.md) · [日本語](mac-4k160-dual-display.ja.md)

## 为什么 M4 Pro Mac mini 能同时点亮这两块屏？

同样接两块华硕 PG32UCDM，M5 MacBook Pro 一次只能点亮一块；换到 M4 Pro Mac mini，通过 USB-C 接入，使用者在同一版 macOS 上看到了两块屏的桌面。Apple 为 2024 款 M4 和 M4 Pro Mac mini 列出的外接上限是三台。看双屏规格，区别更直观：M4 Pro Mac mini 可以一台输出 4K 240 Hz，同时另一台输出 4K 144 Hz。高刷主屏工作时，这台 mini 仍有能力驱动第二块屏。[Mac mini 显示支持](https://support.apple.com/en-us/102194) · [M4 Pro 双屏规格](https://support.apple.com/en-us/149071) · [用户的同屏对照](https://developer.apple.com/forums/thread/814201?page=2)

先插 KTC 4K 160 Hz 电竞屏，再接小米 4K 60 Hz 副屏，M4 Pro MacBook Pro 能读出副屏的名字，副屏却显示「无信号」。把接线顺序倒过来，两块屏都亮了。线、屏和接口都没换，变的只是哪块屏先被发现。

## 读到名字，不等于能点亮

Mac 接上屏幕后，先读取它的 EDID，也就是屏幕提供的型号和可用显示模式清单。有了这份清单，系统报告里就能显示屏幕名字。

要让画面亮起来，Mac 还得持续、准时地把每一帧送到屏幕，这一步叫扫描输出。显示引擎里负责这项工作的硬件通路，叫作显示管线（display pipe）。接口数量从外面看得见，管线怎样分配从外面看不见。所以副屏「被识别但无信号」，问题出在扫描输出这一步，而不是发现这一步。

## 第一块屏怎样占用了两条管线

两条管线可以合起来服务同一台显示器。Apple CoreOS 硬件支持工程师 Kevin Elliott 在一个 M5 MacBook Pro 案例中向工程团队核实过：4K 240 Hz 模式需要两条管线，系统把两条都分给了先发现的屏幕。第二块屏接入时已经没有空闲管线，当时的软件也不会把已分配的管线挪给它。用 EDID 模拟器限制第一块屏的初始模式后，它只占一条，另一条就留给了第二块屏。[Apple Developer Forums 原始讨论](https://developer.apple.com/forums/thread/814201)

这也解释了为什么在「显示器」设置里手动降刷新率，和改变 EDID 后重新接入，结果可能不同。前者只是在已有模式里换一档，后者改变了 Mac 第一次分配资源时看到的模式清单。论坛用户报告，手动调低第一块屏的刷新率后，第二块屏仍未亮起。

管线合并并不只出现在这几款笔记本上。有用户在 M4 Max 接三块 5K 高刷屏时也记录到管线成对分配。[BetterDisplay 讨论记录](https://github.com/waydabber/BetterDisplay/discussions/5656)

## 为什么是 M4、M5 和 M4 Pro 笔记本

本项目的调查结论将这一特定双屏故障限定在三款 Mac 笔记本芯片：M4、M5 和 M4 Pro。

依据来自 Apple 规格页上的一个落差：这些 MacBook 的 4K 外接能力是单外屏最高 240 Hz、双外屏各最高 144 Hz。160 Hz 正好落在两者之间，所以「单接主屏能选 160 Hz」和「再接一块副屏会怎样」成了两个不同的问题。Apple 没有在规格页里单列 160 + 60 这种不对称组合，也没有公布逐档的管线分配表。

[M4 / M4 Pro MacBook Pro](https://support.apple.com/en-us/149474) · [M5 MacBook Pro](https://support.apple.com/en-us/149463) · [M4 / M5 MacBook Air](https://support.apple.com/en-us/122212) · [M4 Pro Mac mini（对照）](https://support.apple.com/en-us/149071)

需要区分两种证据。M5 案例是 Apple 工程团队确认的 4K 240 Hz 双管线占用。M4 Pro 是我们自己的 KTC 160 Hz 显示器上的实测，故障时没有采到同一时刻的双管线计数。

## KTC 在 M4 Pro 上的实测结果

在这台 M4 Pro MacBook Pro 上，KTC 单接时能选 160 Hz。先接副屏再接 KTC，两块屏都曾亮起；在双屏状态拔掉副屏，主屏有时回到 160 Hz HDR，副屏再接回来却没有信号。改走内置 HDMI 时插拔表现又不一样，所以项目按显示器和接口分别保存原始数据。

DisplayPilot 的「限制单显示管线」会临时调整 macOS 看到的 EDID。针对这份已验证的 KTC USB-C 配置，它保留原厂 4K 144 Hz 时序，移除超出本次筛选预算的时序，再让系统重新选择。管线仍由 macOS 分配，工具不改写显示器 EEPROM。

调整后，主屏驱动报告水平、垂直管线数均为 1，时序未拆分。主屏在 2048 × 1152 HiDPI 下显示 4K 144 Hz HDR，副屏保持 4K 60 Hz。这里的 144 Hz 是这块 KTC 在本例中保留下来的原厂时序，不是单条管线的通用上限。

后续还发现，把桌面空间调到 2304 × 1296 后物理输出仍是 4K 144 Hz，但 HDR 选项消失，降到 60 Hz 后恢复。HDR 开关消失或桌面短暂闪黑，本身不能用来判断是否发生了管线合并。

## 在自己的 Mac 上快速排查

记下机型、接口、屏幕型号和接线顺序。然后在三个时点各导出一份显示报告（「设置 → 诊断 → 导出显示报告」）：

- 主屏单独接入
- 接上副屏后
- 调换接线顺序后

每次记录系统识别了几块屏、实际亮了几块、主屏的输出时序、驱动报告的管线数。驱动没有给出计数时记为未知。如果能抓到副屏黑屏时主屏占两条、双屏点亮后变成一条，这组前后对照最能说明问题。

想让自己的 AI 帮忙采集数据并生成适配配置，见 [用自己的 AI 适配](../README.md#ai-setup)。
