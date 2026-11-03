# Flowatt 工作约定

## 项目范围

- 轻量 macOS 菜单栏网速与功率监控，目标环境为 Apple Silicon、macOS 27、Xcode 27.1 / Swift 6.4。
- 零第三方运行/构建依赖、零网络请求、零遥测，不持久化监控历史，不保存全速风扇状态。
- 只保留一个 `NSStatusItem` 和一块 560 pt 双栏合并面板；设置与关于共用分栏窗口。界面统一使用 AppKit，不重新引入 SwiftUI。
- 风扇只提供系统自动和最大转速，特权写入必须经过签名鉴权的 Helper，不提供任意转速或 SMC key 写入能力。
- 修改平台边界前阅读 [README.md](README.md) 和 [Package.swift](Package.swift)，保持现有模块和 XPC 边界。

## 开发约定

- 使用一个 Swift Package 管理 App、Helper、只读 probe、Core/Shared/Platform 模块和测试，不维护第二套 xcodeproj 构建图。
- Core 只导入 Foundation；IOKit 只出现在 Platform 和 C 桥接层。C 仅封装 ABI 与系统回调，不承载产品逻辑。
- 保持 App、Helper 与 Shared XPC 协议边界。Helper 只暴露请求最大、恢复自动、查询状态三个操作。
- Swift 6 严格并发；App 默认 `MainActor`，阻塞采样放专用 actor。模型优先使用 `Sendable` 值类型，每个 `@unchecked Sendable` 都必须说明同步边界。
- 曲线使用固定容量内存缓冲，复用现有采样循环，不新增采样定时器。面板关闭后不读取额外传感器，菜单栏隐藏某项时暂停对应采样。
- 新硬件 key 先通过只读 probe 确认单位和类型，再接入产品；不要输出序列号、MAC 或 SSID。
- 使用工具链 swift-format，每份源文件保持单一职责。生成物放入构建输出目录，不提交缓存、App 产物或本地签名配置。
- 保留被 Git 忽略的 [Config/Local.env](Config/Local.env)，构建脚本不得改写它。

## 沟通准则

- 遵循格赖斯合作原则及数量、质量、关系、方式四项准则：信息充分而不冗余，论述真实且有依据，回应紧扣问题，表达清晰有序。
- 区分实测、推断和未验证项；不牺牲准确性与必要深度来换取简短。

## Git 提交与推送

- 提交和推送分别按当次授权执行，不改写 Git 历史。
- 提交信息使用 Conventional Commits，中文正文按 75 字符换行；核对 Git 身份，并按当前环境要求添加实际模型的 Co-authored-by 尾注。
- 不提交构建缓存、签名私钥、本地环境配置或验收生成物。

## 硬件与验证红线

- 默认 ad-hoc 签名只代表监控构建；构建成功不能证明签名授权、Helper 注册或风扇写入有效。
- 不配置 sudoers，不以 root 启动主程序，不自动注册 root 服务。特权验收缺少签名身份时，继续完成其他可验证工作并明确记录阻塞。
- 缺测数据不得显示为假零；不要仅凭 UI 开关判断实际风扇状态，恢复失败不得报告为已恢复。
- 实际硬件和 UI 验证结果应在交付说明中如实记录；模拟测试不能建立硬件支持结论。
- 未实际执行，不得宣称 24 小时驻留、风扇写入、签名授权、多屏或辅助功能验收通过。
- 修改数学或恢复逻辑至少运行相关测试；修改 UI 需构建 App 并实机检查；修改 Helper、共享协议、硬件实现或打包配置需完整重建，不能用 `--app-only` 代替。

## 常用命令

```sh
./script/check.sh
./script/build_and_run.sh
./script/build_and_run.sh --verify
./script/build_and_run.sh --build-only
./script/build_and_run.sh --release
./script/build_and_run.sh --check-signing
./script/build_and_run.sh --fan-control --build-only
./script/build_and_run.sh --app-only --verify
open dist/Flowatt.app --args --settings
swift run flowatt-probe
swift test
```

重建已注册的 Helper 前，先在设置中移除助手并退出正在运行的 Flowatt。开发过程中不要运行多个副本，也不要与其他风扇控制工具同时写入 SMC。
