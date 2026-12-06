# Flowatt

轻量 macOS（Apple Silicon）菜单栏网速与功率监控。变更完成后运行 `./script/check.sh`（格式、架构与安全不变量、全部测试）。

## 不可自动化边界与硬件红线

- C 层（`Packages/FlowattC`）仅封装 ABI 与系统回调，不承载产品逻辑；新 SMC key 先经只读 `swift run flowatt-probe` 确认单位与类型再接入。
- 缺测数据保持 `nil` / `—`，不得造假零；不得仅凭 UI 开关推断风扇真实状态，恢复自动未确认不得报告为已恢复。
- 默认 ad-hoc 签名仅代表监控构建；构建成功或模拟测试不能证明签名授权、Helper 注册或硬件写入有效，未实机执行的硬件/UI 项必须如实标明未验证。
- 不配置 sudoers、不以 root 启动主程序、不自动注册 root 服务；开发时不同时运行多个 Flowatt 副本，也不与其他风扇控制工具同时写入 SMC。
- 修改 Helper、共享协议、硬件实现或打包配置必须完整重建，不能用 `--app-only`；缺少签名身份时记录阻塞并继续其他可验证工作。

## Git 约定

- 提交与推送按当次授权执行，不改写 Git 历史；提交信息使用 Conventional Commits（中文正文 75 字符换行），不提交缓存、私钥或 `Config/Local.env`。
