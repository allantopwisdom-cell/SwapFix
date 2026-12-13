# SwapFix Monitor 0.9.0

本分支从 gavin 的 SwapFix 0.9.0 提取 Swap 用量显示和运行状态页，改为独立的只读监测工具。免费，禁止收费。构建仅覆盖此分支。上传的 Git bundle 与 tar 包中 49 个工作文件逐字节一致，原始提交为 `c813fd26c6bb31e4e9b4ddae223a2c1dc658f5ce`。

目标为 iPhone15,3、iOS 16.5 (20F66) 的 Dopamine RootHide 环境。软件包标识为 `com.swapfix.monitor090`，版本为 `0.9.0~monitor1`。安装前在 Sileo 检查队列，不需要卸载 RH6。安装后关闭并重开设置，打开 SwapFix Monitor。可以下拉刷新。离开页面后停止定时更新。

在 NewTerm 运行 `swapfix-status --status` 获取一次采样，或使用 `swapfix-status --json` 获取 JSON。容量单位为字节，界面显示 MiB。返回码 0 表示能读取 Swap，1 表示读数或输出失败，2 表示参数错误。读取失败不显示为零。只显示可用的 RH6 回执摘要，回执超过 180 秒或时间异常时不显示旧计数。无需安装 RH6、Python 或其他内存管理插件。

本版保留原图标及状态显示，独立命名设置面板和命令行工具。采用 RH6 的 RootHide 打包结构。无常驻服务、额外权限配置、安装脚本、内核定位或修改功能，不改变容量、换出、回收、App 优先级或任何其他插件的配置。

GitHub Actions 用固定的 RootHide Theos 和 iOS 16.5 SDK 编译 arm64 与 arm64e，运行合成数据测试并校验 DEB 文件清单和 Mach-O 签名页。下载产物时可在解压目录执行 `shasum -a 256 -c SHA256SUMS.txt` 复核。设备上的加载、权限和读数仍需实测。
