# Flowatt

轻量 macOS 菜单栏网速与功率监控。Swift + AppKit（NSStatusItem / NSPanel / NSGlassEffectView），零第三方依赖、零遥测。

需要 **Apple Silicon、macOS 27、Xcode 27.1 / Swift 6.4**。

## 本地使用

```sh
./script/build_and_run.sh
```

生成并打开 `dist/Flowatt.app`，默认使用 ad-hoc 签名，无需开发者账号即可运行监控。首次构建后也可在 Finder 中直接打开；确认后可复制到 Applications。应用没有 Dock 图标。

- 菜单栏两个独立入口：网速、整机功耗。左键打开面板，右键打开设置/关于/退出菜单。
- 网速固定上下两行，圆点靠左、数值靠右：上方绿点代表下载，下方红点代表上传，当前采样周期有流量时亮起，无流量或数据不可用时变暗。数值最多三位有效数字；支持字节/比特、物理网卡选择、60 秒曲线和接口累计流量。菜单栏数值在面板打开或 App 激活时每秒刷新，空闲时每 2 秒刷新一次；网速采样仍默认每秒、功率仍默认每 2 秒。
- 功率显示 SMC 整机值，缺测时使用有依据的估算；详情包括电池、DC IN、适配器、健康度、风扇和 5 分钟曲线。
- 菜单栏功率采用闪电图标加单行 `16W`：数字常规字重，单位略小并保持同一基线，无空格，左右仅保留少量留白；强制散热时图标换为风扇。最多两位数字，超出显示 `99+W`。悬停提示及详情保留一位小数。
- 详情面板按内容展开，无滚动区域；底部“设置 / 关于 / 退出”横排。电池健康直接显示，网速曲线带上传/下载图例。
- 原生液态玻璃界面：功率大字读数与电量环、上传/下载双列双色曲线、双列风扇转速刻度；硬件最低值标注为“标称最低”，系统自动模式可能停转。设置与关于沿用同一套玻璃材质与字体层级。
- 设置与关于共用一个原生分栏窗口，通过左侧“通用 / 网络 / 功率与风扇 / 关于”导航切换。侧栏收放保持窗口尺寸，可使用 Ctrl-Cmd-S 切换。各页统一标题、分组和留白，内容最大宽度 540 点；设置立即生效，两个入口不能同时关闭。再次打开 App 会显示设置。
- App 激活时，Cmd-1 / Cmd-2 打开网络 / 功率详情，Esc 关闭面板，Cmd-, 打开设置。
- 风扇只有系统自动和最大转速，默认 15 分钟恢复自动，可选 30/60 分钟或不限。全速状态不保存到下次启动。
- 通用设置的“开机自启”显示真实系统状态；等待批准时提供系统设置入口，也可关闭开关取消注册。返回 App、打开面板或设置窗口、注册/注销后立即同步状态；空闲时每 60 秒兜底刷新一次，等待批准、恢复未确认或全速散热期间每 5 秒检查一次。
- 设置的“功率与风扇”和功率详情使用同一个全速开关。首次开启会请求助手授权，批准后继续此次操作；关闭开关、睡眠、退出或等待超过 5 分钟会取消待开启请求。恢复自动未确认前不能重新开启。修改恢复时长只影响下一次全速。

**默认构建是监控版（ad-hoc 签名），风扇控制需要签名构建 + 系统批准。** 特权控制的代码和打包已实现，但需要有效代码签名身份、系统授权及本机硬件验收；当前验证状态见 [验收记录](docs/验收记录.md)。

监控构建在风扇区域显示“仅监控”和“设置…”入口，打开应用内三步指引：准备签名版本、批准后台助手、确认实际转速。指引提供打开 Xcode 和复制构建命令的操作。

不要与 Macs Fan Control、TG Pro、Stats 等风扇控制工具同时运行，避免争抢 SMC key。

开机自启与风扇助手授权是两个独立设置。建议先将 App 放到固定位置（例如 Applications）再开启自启；移动或删除 App 后需重新检查登录项。自启只在登录 Mac 时启动菜单栏监控，不自动打开设置，也不恢复上次的全速状态。

## 开发与检查

```sh
./script/check.sh                     # 格式/空白、单元测试、plist、脚本语法
./script/build_and_run.sh run         # 默认模式：构建并启动（等同于直接运行脚本）
./script/build_and_run.sh --verify    # 构建并确认应用进程
./script/build_and_run.sh --build-only
./script/build_and_run.sh --release   # 优化构建，只打包，不发布
./script/build_and_run.sh --check-signing  # 只检查签名身份，不构建、不安装助手
./script/build_and_run.sh --fan-control --build-only  # 要求证书的风扇控制构建
./script/build_and_run.sh --app-only --verify        # 仅更新已签名 App 的界面，保留现有助手
open dist/Flowatt.app --args --settings  # 启动时直接打开设置窗口（等价于再次启动 App）
swift run flowatt-probe               # 只读硬件诊断，不需 sudo
open Package.swift                   # 用 Xcode 打开
```

`./script/check.sh` 当前覆盖 **108 项 Swift Testing**（App 58 / Platform 25 / Core 25）+ 11 项签名身份 fixture，并执行 `swift format lint --strict` 与空白检查；2026-10-30 的实际输出见 [docs/evidence/2026-10-30/](docs/evidence/2026-10-30/)。

Swift Package 管理 App、Helper、只读 probe 和 Core/Shared/Platform 模块；不需要生成 xcodeproj。所有系统采样在专用 actor 执行，Core 可以独立测试。探针只输出功耗、电池统计、网卡名称及指定 SMC key，不输出序列号、MAC 或 SSID。

脚本默认构建 Debug；`--release` 生成优化后的同名 App。重建已注册的 helper 前，请先在设置中移除助手并退出正在运行的 Flowatt，避免已注册路径指向旧版本签名。开发过程中不要运行多个副本或同时用其他工具控制风扇。

仅修改 App 界面时可使用 `--app-only`，需要选择与现有 App/Helper 相同的签名身份（必要时加 `--sign-identity`）。它只构建并替换主程序和外层签名，保留助手文件、注册目录、配置与资源，验证失败时回滚。修改 Helper、共享协议、硬件实现或打包配置后应走完整重建流程。

## 风扇控制与签名

1. 在 Xcode → Settings → Apple Accounts 中登录账号，选中团队，在 Manage Certificates → ＋ 中创建 Apple Development 证书；已有有效开发证书或 Developer ID Application 身份可直接使用。可通过 `./script/build_and_run.sh --check-signing` 检查。这个命令只读取身份，不创建证书、不修改信任设置，也不安装助手。
2. 在源码目录运行 `./script/build_and_run.sh --fan-control --build-only`。未配置身份时，如果只有一个有效的 Apple Development / Developer ID Application 身份会自动选择；多个身份时按输出提示加 `--sign-identity SHA-1`；没有身份时会在退出现有 App 或构建之前停止并解释原因。此模式不会回退到临时签名。
3. 如需固定身份，可自行创建或编辑 `Config/Local.env` 中的 `FLOWATT_SIGN_IDENTITY`，保留原文件其他设置；也可一直使用命令行参数。优先级为 `--sign-identity` > 显式环境变量 > Local.env > 默认临时签名。脚本不写入 Local.env，先签 helper 再签 App，开启 Hardened Runtime。双方从自身证书生成“预期 bundle ID + 相同叶证书”的 XPC 签名约束，拒绝无证书控制。
4. 将 App 放到固定位置再启动，在设置的“功率与风扇”或功率面板开启“最大风扇转速”，并在「系统设置 → 通用 → 登录项与扩展」批准后台助手。批准后返回 Flowatt，当前请求会继续；等待期间关闭开关可取消。Flowatt 使用 `SMAppService.daemon`，不配置 sudoers，不以 root 启动主程序。
5. 按[验收清单](docs/Agent开发指南.md)验证最大/自动、退出/崩溃、睡眠和租约失效。不要仅凭 UI 开关判断实际风扇转速。

默认不带 `--fan-control` 且未配置身份时仍为监控构建。自动选择仅涵盖上述两种 Apple 身份；可显式指定其他有效代码签名身份，但本地自签名证书是否被 SMAppService 接受仍需实机验证，不由构建成功推断。主程序和助手使用同一 Apple 签名身份的建议见 [Apple 技术说明](https://developer.apple.com/forums/thread/799910)，证书管理步骤见 [Xcode 文档](https://help.apple.com/xcode/mac/current/en.lproj/dev154b28f09.html)。

Helper 只暴露“请求最大、恢复自动、查询状态”，不接受任意转速或 SMC key。租约 15 秒、每 5 秒续租，选择“不限”也保留租约。恢复失败会继续重试并显示未确认；SIGKILL 无法被捕获，launchd 将重新启动 helper 并尝试恢复自动。SMC 是未公开硬件接口，系统升级或机型差异可能导致只读降级。

当前助手协议为 v2：“请求最大”区分首次请求和续租，过期或失败后的延迟续租不会重新开启风扇。升级已安装的旧助手时，先移除助手再重新构建、授权，避免协议不匹配。

本项目只提供源码，不提供签名分发包。推荐从源码本地构建，不修改系统安全设置来绕过下载产物的限制。

## 移除

先在 Flowatt 设置里关闭开机自启、点击“移除风扇控制助手”，确认恢复自动后退出 App，再删除 App。无需手工操作 `/Library/LaunchDaemons`。偏好保存在 `io.flowatt.app` 的 UserDefaults 中，不保存监控历史。

## 文档

- [需求](docs/轻量%20Mac%20菜单栏监控工具%20·%20需求文档.md)、[架构](docs/Flowatt%20·%20系统架构设计.md)
- [实施决策 ADR 001](docs/adr/001-实施基线.md)、[ADR 002 · AppKit 重构与极致性能](docs/adr/002-极致性能与AppKit重构.md)、[硬件接口](docs/数据源与硬件接口规格.md)
- [性能优化方案](docs/性能优化方案-2026-10-29.md)、[应用审查报告](docs/审查报告-2026-10-29.md)、[simplify 简化记录](docs/简化记录-2026-10-30.md)、[2026-10-30 验证日志](docs/evidence/2026-10-30/)
- [开发规范](docs/开发规范.md)、[开发与验收指南](docs/Agent开发指南.md)、[验收记录](docs/验收记录.md)

MIT License。SMC 接口参考了 Stats，版权和许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。Flowatt 仓库地址尚未指定；可通过 `FLOWATT_REPOSITORY_URL` 配置关于页的真实链接。
