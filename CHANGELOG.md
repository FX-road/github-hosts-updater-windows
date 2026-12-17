# Changelog

## v1.0.0 — 2026-12-15

- 初始版本
- 自动拉取 GitHub520 hosts 列表，TCP 443 测速后写入系统 hosts
- 每个域名最多保留 2 个可用 IP（主备）
- 保留原有 hosts 内容，仅替换 GitHub 相关条目
- 写入前自动备份 hosts 为 `hosts.backup`
- `install.ps1`：安装并注册每日 09:00 的 SYSTEM 计划任务
- `uninstall.ps1`：卸载并清理 hosts 中的 GitHub 条目

## v1.0.1 — 2026-12-17

- 修复：从只测 TCP 连通改为 TLS 握手 + HTTP HEAD 双重验证，过滤“端口通但网页打不开”的 IP
- 候选 IP 按响应延迟排序，取最快的 2 个写入 hosts（最快放第一行）
- 扩充 github.com 候选 IP 池
