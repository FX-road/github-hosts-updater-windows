# GitHub Hosts Updater

> 自动测速并更新 GitHub 相关域名的 hosts，缓解国内访问 GitHub 时的 DNS 污染与连接超时问题。

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue.svg)](https://learn.microsoft.com/powershell/)

## 背景

国内访问 GitHub 时经常遇到：

- `github.com` 被解析到错误 IP，网页打不开
- 能 ping 通但 clone 卡住、TLS 握手超时
- 手动改 hosts 后过几天 IP 又失效

本项目把"找可用 IP → 测速 → 写 hosts → 定期刷新"做成自动化脚本。

## 特性

- **自动拉取 IP 列表**：默认使用社区维护的 [GitHub520](https://github.com/521xueweihan/GitHub520) hosts 源
- **写入前实测**：对候选 IP 做 TLS 握手 + 真实 HTTP HEAD 请求，只保留能打开 GitHub 的地址，并按延迟排序取最快的 2 个（一主一备）
- **保留原 hosts**：只替换 GitHub 相关条目（`# --- github start/end ---` 标记之间），其余内容原样保留
- **自动备份**：写入前把原 hosts 备份为 `hosts.backup`
- **每日自动刷新**：`install.ps1` 注册计划任务，每天 09:00 以 SYSTEM 身份运行（不弹 UAC）
- **可卸载**：`uninstall.ps1` 删除任务、清理 hosts 中的 GitHub 条目
- **无第三方依赖**：下载通道依次尝试 Python → Invoke-WebRequest → curl，任一可用即可

## 环境要求

- Windows 10 / 11
- Windows PowerShell 5.1 或 PowerShell 7+
- 管理员权限（修改系统 hosts 必需）
- 可访问 `raw.hellogithub.com`（用于拉取 IP 列表）

## 安装

以**管理员身份**打开 PowerShell，进入项目目录后执行：

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\install.ps1
```

安装脚本会：

1. 把 `update_github_hosts.ps1` 复制到 `C:\ProgramData\github-hosts-updater\`
2. 生成 `run.cmd` 启动器（自动记录检测到的 Python 路径）
3. 注册计划任务 `GitHubHostsUpdater`（每天 09:00，SYSTEM 权限）
4. 立即执行一次

验证：

```powershell
# 查看任务
schtasks /Query /TN "GitHubHostsUpdater" /V /FO LIST

# 查看更新日志
Get-Content C:\ProgramData\github-hosts-updater\update.log -Tail 3

# 查看 hosts 中的 GitHub 条目
Select-String -Path C:\Windows\System32\drivers\etc\hosts -Pattern "github" | Select-Object -First 10
```

## 手动运行（不装计划任务）

```powershell
# 管理员 PowerShell
powershell -ExecutionPolicy Bypass -File .\update_github_hosts.ps1
```

常用参数：

| 参数 | 说明 |
|---|---|
| `-LogDir <路径>` | 日志与备份目录，默认 `C:\ProgramData\github-hosts-updater` |
| `-PreferredOnly` | 只使用脚本内置的候选 IP 池，不拉取远程列表 |
| `-PythonPath`（通过环境变量 `PYTHON_EXE` 传入） | 指定 Python 解释器路径（可选） |
| `-Quiet` | 不输出到控制台，只写日志 |

## 卸载

```powershell
# 管理员 PowerShell
.\uninstall.ps1
```

默认会删除计划任务、清理 hosts 中的 GitHub 条目并删除安装目录（备份文件会另存到 `%TEMP%`）。  
想保留 hosts 条目，用 `.\uninstall.ps1 -KeepHostsEntries`。

## 工作原理

```text
┌──────────────────────┐
│ 拉取 IP 列表          │  Python / IWR / curl
│ raw.hellogithub.com  │
└──────────┬───────────┘
           ▼
┌──────────────────────┐
│ 候选 IP 池            │  内置候选 + 远程列表去重
└──────────┬───────────┘
           ▼
┌──────────────────────┐
│ TLS + HTTP 测速          │  每个域名选 2 个最快可用的
└──────────┬───────────┘
           ▼
┌──────────────────────┐
│ 重写 hosts            │  备份 → 替换 github 条目 → flushdns
└──────────────────────┘
```

涉及写入的域名：`github.com`、`api.github.com`、`codeload.github.com`、`raw.githubusercontent.com`、`objects.githubusercontent.com`、`gist.githubusercontent.com`、`avatars.githubusercontent.com`。

## 常见问题

**Q: 装完还是打不开 GitHub？**  
A: 先 `ipconfig /flushdns`，浏览器 `Ctrl+F5` 强刷。如果仍不行，看 `update.log` 是否提示 `No reachable github.com IP found`——说明当时的候选 IP 都不通，可手动把新的可用 IP 加进脚本里的 `$Preferred` 候选池再运行。

**Q: 为什么不能一键永久解决？**  
A: hosts 只是绕过 DNS 污染，IP 会变。本项目用"每日刷新 + 多候选测速"来缓解，但线路被干扰时仍可能失效；长期稳定建议使用代理。

**Q: 会不会改坏我的 hosts？**  
A: 只替换 `github` 相关的行和标记段，其他内容原样保留；写入前会把原文件备份为 `hosts.backup`。万一出错，把备份文件复制回 `C:\Windows\System32\drivers\etc\hosts` 即可。

**Q: 计划任务为什么用 SYSTEM 运行？**  
A: 写 hosts 需要管理员权限。以当前用户 + "最高权限"注册的任务在部分机器上会被拒绝执行（上次结果码 `0x800710E0`），改用 SYSTEM 后验证稳定。

**Q: 支持 Windows 10 吗？**  
A: 支持，Windows 10 / 11 均可，只需 PowerShell 5.1+。

## 目录结构

```text
github-hosts-updater/
├── install.ps1               # 安装 + 注册计划任务
├── uninstall.ps1             # 卸载
├── update_github_hosts.ps1   # 主脚本
├── README.md
├── CHANGELOG.md
├── LICENSE
└── .gitignore
```

## 免责声明

- IP 列表来源于社区项目 GitHub520，本项目不保证其准确性
- hosts 修改方案仅用于学习与个人网络排障，请自行评估风险
- 与 GitHub, Inc. 无任何关联

## License

[MIT](LICENSE)
