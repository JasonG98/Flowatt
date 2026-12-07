# Flowatt

轻量 macOS 菜单栏网速与功率监控。Swift + AppKit（NSStatusItem / NSPanel / NSGlassEffectView），零第三方依赖、零遥测。

需要 **Apple Silicon、macOS 27、Xcode 27.1 / Swift 6.4**。

## 本地使用

```sh
./script/build_and_run.sh
```

生成并打开 `dist/Flowatt.app`，默认使用 ad-hoc 签名，无需开发者账号即可运行监控。风扇控制改用本机自签名证书（见下文），同样不需要 Apple 开发者账号。首次构建后也可在 Finder 中直接打开；确认后可复制到 Applications。应用没有 Dock 图标。

- 菜单栏只保留一个合并入口：两行网速（下载 / 上传）+ 右侧整机功耗，固定宽度避免数值变化时抖动；显示内容可在设置里选「网速 + 功率 / 仅网速 / 仅功率」，全速散热时自动显示功率。左键打开统一面板，右键打开设置/关于/退出菜单。
- 网速固定上下两行，圆点靠左、数值靠右：上方下载、下方上传，活动圆点使用面板强调色（青 / 石墨），无流量或数据不可用时变暗。数值最多三位有效数字；支持字节/比特、物理网卡选择、60 秒曲线和接口累计流量。网络列打开时显示最近 2 秒占用带宽的前三应用（系统 nettop 单次快照，2 秒刷新；仅面板打开时采样，关闭即停；代理/VPN 流量可能记在代理进程下）。菜单栏数值在面板打开或 App 激活时每秒刷新，空闲时每 2 秒刷新一次；网速采样仍默认每秒、功率仍默认每 2 秒，菜单栏隐藏某项时对应采样暂停。
- 功率显示 SMC 整机值，缺测时使用有依据的估算；详情包括电池、DC IN、适配器、健康度、风扇和 5 分钟曲线。
- 菜单栏功率区在合并项右侧采用闪电图标 + `16W`：数值 14 pt 常规字重、单位 11 pt 并保持同一基线；强制散热时图标换为风扇。最多两位数字，超出显示 `99+W`。悬停提示及详情保留一位小数。
- 详情面板合并为一块 560 pt 宽的双栏面板：左网络、右功率，按内容展开、无滚动区域；底部仅“设置 / 退出”横排右对齐，“关于”可从设置侧栏或右键菜单打开。网络列包含带宽前三、双色曲线和累计流量，功率列包含电源卡片、电池健康与双列风扇转速，开关行横跨整宽。
- 合并面板使用原生液态玻璃材质。网络用青 / 石墨，功率用琥珀，状态色只用于连接、充电和告警，小字标签使用墨色。面板展示功率大字读数、52 pt 电量环、上传/下载双色曲线和中性色风扇刻度。
- 设置与关于共用一个原生 AppKit 分栏窗口，侧栏使用 `NSVisualEffectView`，各页使用系统字体。通过左侧“通用 / 网络 / 功率与风扇 / 关于”导航切换。侧栏收放保持窗口尺寸，可使用 Ctrl-Cmd-S 切换。各页统一 24 点边距、分组和行高，内容随窗口展开、最大宽度 540 点；控件右对齐，只有内容溢出时显示滚动条。设置立即生效；“通用”页可选择单一菜单栏项显示的内容。再次打开 App 会显示设置。
- App 激活时，Cmd-1 打开合并面板，Cmd-2 打开“功率与风扇”设置页，Esc 关闭面板，Cmd-, 打开设置。
- 风扇只有系统自动和最大转速，默认 15 分钟恢复自动，可选 30/60 分钟或不限。全速状态不保存到下次启动。
- 通用设置的“开机自启”显示真实系统状态；等待批准时提供系统设置入口，也可关闭开关取消注册。返回 App、打开面板或设置窗口、注册/注销后立即同步状态；空闲时每 60 秒兜底刷新一次，等待批准、恢复未确认或全速散热期间每 5 秒检查一次。
- 设置的“功率与风扇”和合并面板使用同一个全速开关。首次开启会请求助手授权，批准后继续此次操作；关闭开关、睡眠、退出或等待超过 5 分钟会取消待开启请求。恢复自动未确认前不能重新开启。修改恢复时长只影响下一次全速。

**默认构建是监控版（ad-hoc 签名），风扇控制需要本地自签名证书构建 + 系统批准。** 特权控制的代码和打包已实现，但需要本机自签名证书、系统授权及本机硬件验收；未实测不得视为支持。

监控构建在风扇区域显示“仅监控”和“设置…”入口，打开应用内三步指引：创建本地签名证书并构建、批准后台助手、确认实际转速。指引提供复制创建与构建命令的操作。

不要与 Macs Fan Control、TG Pro、Stats 等风扇控制工具同时运行，避免争抢 SMC key。

开机自启与风扇助手授权是两个独立设置。建议先将 App 放到固定位置（例如 Applications）再开启自启；移动或删除 App 后需重新检查登录项。自启只在登录 Mac 时启动菜单栏监控，不自动打开设置，也不恢复上次的全速状态。

## 开发与检查

```sh
./script/check.sh                     # 格式/空白、单元测试、plist、脚本语法
./script/build_and_run.sh run         # 默认模式：构建并启动（等同于直接运行脚本）
./script/build_and_run.sh --verify    # 构建并启动，确认同一应用进程持续运行 1 秒
./script/build_and_run.sh --build-only
./script/build_and_run.sh --release   # 优化构建，只打包，不发布
./script/create_signing_identity.sh   # 创建/确认本地自签名证书（一次）
./script/build_and_run.sh --check-signing  # 只检查签名身份，不构建、不安装助手
./script/build_and_run.sh --fan-control --build-only  # 使用本地自签名证书的风扇控制构建
./script/build_and_run.sh --app-only --verify        # 仅更新已签名 App 的界面，保留现有助手
open dist/Flowatt.app --args --settings  # 启动时直接打开设置窗口（等价于再次启动 App）
swift run flowatt-probe               # 只读硬件诊断，不需 sudo
open Package.swift                   # 用 Xcode 打开
```

`./script/check.sh` 执行 Swift Testing、签名身份与本地配置 fixture、`swift format lint --strict` 与空白检查。

Swift Package 管理 App、Helper、只读 probe 和 Core/Shared/Platform 模块；不需要生成 xcodeproj。所有系统采样在专用 actor 执行，Core 可以独立测试。探针只输出功耗、电池统计、网卡名称及指定 SMC key，不输出序列号、MAC 或 SSID。

脚本默认构建 Debug；`--release` 生成优化后的同名 App。重建已注册的 helper 前，请先在设置中移除助手并退出正在运行的 Flowatt，避免已注册路径指向旧版本签名。开发过程中不要运行多个副本或同时用其他工具控制风扇。

仅修改 App 界面时可使用 `--app-only`，需要选择与现有 App/Helper 相同的签名身份（必要时加 `--sign-identity`）。它只构建并替换主程序和外层签名，保留助手文件、注册目录、配置与资源，验证失败时回滚。修改 Helper、共享协议、硬件实现或打包配置后应走完整重建流程。

## 风扇控制与签名

风扇控制使用一张**本机自签名证书**，不需要 Apple 开发者账号。SMAppService 拒绝 ad-hoc 签名，因此分发的监控版装好后必须先在本机签名一次。

最省事的路径是 Homebrew 安装后在 App 内一键启用：

1. `brew install --cask JasonG98/tap/flowatt`，打开 Flowatt。
2. 设置 →「功率与风扇」→「设置…」→「启用风扇控制…」。Flowatt 会创建 `Flowatt Local Signing` 自签证书、导入独立钥匙串、重签自身并自动重启。
3. 重启后在「功率与风扇」或功率面板开启“最大风扇转速”。首次注册会返回“Operation not permitted (code 1)”，这是等待批准的正常状态：到「系统设置 → 通用 → 登录项与扩展」批准后台助手后返回 Flowatt，当前请求会继续；等待期间关闭开关可取消。Flowatt 使用 `SMAppService.daemon`，不配置 sudoers，不以 root 启动主程序。
4. 验证最大/自动、正常退出、App 被强制终止、睡眠唤醒和租约失效，每次都确认实际转速。任何恢复失败都应停止写入测试。不要仅凭 UI 开关判断。

一键启用调用的是随 App 分发的 `local_sign_app.sh`：用系统 `openssl` 生成 RSA 2048、有效期 10 年、用途为代码签名的证书，导入 `~/Library/Keychains/flowatt-signing.keychain-db`，钥匙串密码存于登录钥匙串。不使用 sudo，不修改系统信任设置，重复运行会复用现有身份。删除该钥匙串与 `io.flowatt.signing` 钥匙串条目即可轮换证书。

**从源码构建**（开发用）走独立流程，需要在 `Config/Local.env`（已被 git 忽略）或环境变量中设置 `FLOWATT_SIGNING_KEYCHAIN` 和 `FLOWATT_SIGNING_KEYCHAIN_PASSWORD`，再运行 `./script/create_signing_identity.sh` 创建证书、`./script/build_and_run.sh --fan-control --build-only` 签名构建。`--check-signing` 可只检查身份。脚本不写入 Local.env，先签 helper 再签 App，开启 Hardened Runtime；双方从自身证书生成“预期 bundle ID + 相同叶证书”的 XPC 签名约束，拒绝无证书控制。

本地自签名证书能否被 SMAppService 接受、风扇能否实际控制，需在实机批准后验收，不能由构建成功推断。该证书未加入系统信任，只在本机有效：**产物仅限本机使用，不能分发，也不能公证。** `brew upgrade` 会覆盖为 ad-hoc 版，需重新点一次「启用风扇控制…」。

Helper 只暴露“请求最大、恢复自动、查询状态”，不接受任意转速或 SMC key。全速租约为 15 秒，App 每 5 秒续租，选择“不限”也保留租约。看门狗在租约到期时恢复自动，恢复失败会继续重试，界面显示未确认。空闲且处于自动模式时，看门狗无需读写风扇。已注册并获准运行的助手异常退出（例如收到 SIGKILL）后，launchd 会重新启动它。助手在接受请求前先尝试恢复自动。SMC 是未公开硬件接口，系统升级或机型差异可能导致只读降级。

当前助手协议为 v2：“请求最大”区分首次请求和续租，过期或失败后的延迟续租不会重新开启风扇。升级已安装的旧助手时，先移除助手再重新构建、授权，避免协议不匹配。

## 通过 Homebrew 安装

```sh
brew install --cask JasonG98/tap/flowatt
```

安装的是 ad-hoc 签名的版本。Homebrew 会给 cask 下载打 quarantine 标记，Gatekeeper 因此会拦截首次启动；cask 的 `postflight_steps` 在安装后删除该标记，所以无需再手工执行 `xattr`。产物未公证，`spctl` 仍报告 rejected 属正常，标记移除后 macOS 不再检查。网速与功率监控开箱可用；风扇控制按上一节在 App 内一键启用。

## 发布

发版由 [.github/workflows/release.yml](.github/workflows/release.yml) 在 `xcode-27` runner 上完成：推送 `v主.次.修订` 标签后，依次运行 `./script/check.sh`、构建 ad-hoc 监控版、上传 Release 产物，并把 [Casks/flowatt.rb](Casks/flowatt.rb) 推到 tap。

- 本地预览：`./script/release.sh 0.1.0` 生成 `dist/release/Flowatt-0.1.0.zip` 并更新 `Casks/flowatt.rb` 的版本与 sha256。发布构建输出到独立目录，不会覆盖 `dist/Flowatt.app` 的本地开发构建。
- 更新 tap 需要仓库 secret `TAP_TOKEN`（对 tap 有写权限的 token）；缺失时 workflow 只发 Release，并给出警告。
- `--package` 只生成 ad-hoc 监控版，不能与 `--fan-control` / `--app-only` 同用；版本号来自 `--version`，`CFBundleVersion` 取当前提交数。

## 移除

先在 Flowatt 设置里关闭开机自启，再到“功率与风扇”点击“移除风扇控制助手”。移除已启用的助手前，App 会先请求恢复自动。若无法连接助手，请确认原签名 App 位于注册时的位置，并在“系统设置 → 通用 → 登录项与扩展”检查 Flowatt 的后台运行权限，然后重新打开 App 重试。确认恢复自动并成功移除后，再退出并删除 App。无需手工操作 `/Library/LaunchDaemons`。偏好保存在 `io.flowatt.app` 的 UserDefaults 中，不保存监控历史。

开发过程中清理本地残留用 `./script/clean.sh`：删除 `dist/`、App 偏好、测试残留和签名缓存，并注销 `/Applications` 之外遗留的 Flowatt 注册（开发副本曾让 Launchpad 显示占位图标），保留 `Config/Local.env` 引用的开发签名钥匙串。助手仍注册或 Flowatt 正在运行时脚本会拒绝执行，需先在 App 内移除助手。加 `--all` 同时删除 App 内一键签名创建的 `flowatt-signing.keychain-db` 与 `io.flowatt.signing` 密码条目。

MIT License。SMC 接口参考了 Stats，版权和许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
