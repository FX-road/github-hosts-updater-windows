# Changelog

## v1.0.0 — 2026-12-15

- 初始版本
- 自动拉取 GitHub520 hosts 列表，TCP 443 测速后写入系统 hosts
- 每个域名最多保留 2 个可用 IP（主备）
- 保留原有 hosts 内容，仅替换 GitHub 相关条目
- 写入前自动备份 hosts 为 `hosts.backup`
- `install.ps1`：安装并注册每日 09:00 的 SYSTEM 计划任务
- `uninstall.ps1`：卸载并清理 hosts 中的 GitHub 条目
