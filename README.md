# DSH Windows Deploy

在 **Windows 10 / 11 / Windows Server** 上部署 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)（DSH）Web 版的最小套件：

- 安装 Node.js 22+（已安装则跳过）；
- 全局安装官方 `@deepseek-ai/dsh`；
- 创建 `workspace` / `logs` / `state` 和 `dsh.env`；
- 注册一个登录时自启的隐藏计划任务 `DSH-Web`；
- 用 watchdog 让 `dsh web` 退出后自动重启；
- 提供读取带 token 访问链接的 `show-url.ps1` 和一键卸载脚本。

> 非官方脚本，只做部署编排，不修改 DSH 源码。DSH 本身由 DeepSeek 维护。

---

## 基于什么 / 实现了什么

**基于**：官方 `@deepseek-ai/dsh` npm 包、Node.js、Windows 任务计划程序（Scheduled Tasks）和 PowerShell 5.1；不依赖第三方守护进程、NSSM 或安装框架。

**实现**：

- `install.ps1`：检查管理员权限 → 安装 Node.js（npmmirror 优先，nodejs.org 兜底）→ `npm i -g @deepseek-ai/dsh` → 建目录 → 注册计划任务 → 启动并等待端口；
- `watchdog.ps1`：读取 `dsh.env`，循环启动 `dsh web --no-open --port <port>`，退出 5 秒后重启；PID 写入 `state\dsh.pid`；
- `show-url.ps1`：从 `logs\dsh-web.out` 提取当前带一次性 token 的访问 URL；
- `uninstall.ps1`：停止并删除计划任务，按端口停止 dsh，可选删除安装目录；
- 所有路径、端口、Node 版本都可参数化；不写死用户名、服务器 IP、QQ 号或任何密钥。

---

## 前置条件

- Windows 10 / 11，或 Windows Server 2019 及以上；
- PowerShell 5.1（系统自带）；
- 管理员权限；
- 能访问 npm 源（默认 npmmirror，失败会切 registry.npmjs.org）。

---

## 快速开始

把仓库放到服务器上，管理员 PowerShell 执行：

```powershell
.\install.ps1
```

默认安装到 `C:\dsh`，监听 `127.0.0.1:3080`。

自定义：

```powershell
.\install.ps1 -InstallDir D:\dsh -Port 3080
```

只安装、不注册自启：

```powershell
.\install.ps1 -NoAutostart
```

只注册任务、不立即启动：

```powershell
.\install.ps1 -NoStart
```

装完读取访问链接：

```powershell
.\show-url.ps1 -InstallDir C:\dsh
```

输出类似：

```
http://127.0.0.1:3080/?<一次性 token>
```

token 等同于密码，不要发到群里或提交进 git。

---

## 从本机访问

DSH 只监听 `127.0.0.1`，不要在防火墙/安全组放行 3080。用 SSH 隧道：

```powershell
ssh -N -L 3080:127.0.0.1:3080 <user>@<server>
```

然后浏览器打开 `show-url.ps1` 输出的链接。RDP 进服务器本机访问也可以。

---

## 配置

安装目录结构：

```
C:\dsh\
├─ workspace\        DSH agent 的默认工作区
├─ logs\             dsh-web.out / dsh-web.err / watchdog.log
├─ state\dsh.pid     当前 dsh 包装进程 PID
├─ dsh.env           可选环境变量
├─ watchdog.ps1      守护脚本（install.ps1 会复制过来）
└─ dsh.env.example   环境变量模板
```

`dsh.env` 支持 `KEY=VALUE`：

```ini
# 可选；也可以启动后在 DSH Web 设置里填
DEEPSEEK_API_KEY=sk-xxxxxxxx
NODE_OPTIONS=--max-old-space-size=512
```

`watchdog.ps1` 会在启动 dsh 前把这些变量注入当前进程。

---

## 常用命令

```powershell
# 看计划任务
Get-ScheduledTask -TaskName DSH-Web | Get-ScheduledTaskInfo

# 看守护日志
Get-Content C:\dsh\logs\watchdog.log -Tail 50

# 看 dsh 输出
Get-Content C:\dsh\logs\dsh-web.out -Tail 80
Get-Content C:\dsh\logs\dsh-web.err -Tail 80

# 手动重启
Stop-ScheduledTask -TaskName DSH-Web
Start-ScheduledTask -TaskName DSH-Web

# 升级 DSH
npm i -g @deepseek-ai/dsh@latest
Restart-ScheduledTask -TaskName DSH-Web
```

---

## 卸载

```powershell
.\uninstall.ps1
```

连同 `C:\dsh` 一起删除：

```powershell
.\uninstall.ps1 -RemoveFiles
```

卸载脚本只按 `--port` 匹配本套件的 dsh 进程，不会动其他 DSH 实例。

---

## 安全说明

- DSH Web 只监听 `127.0.0.1`；不要改 `0.0.0.0`，也不要在安全组放行 3080。
- 访问 URL 里的 token 是登录凭据；`show-url.ps1` 输出后不要截图/发群。
- 计划任务以当前管理员账号运行；如果服务器多人使用，建议给 DSH 单独建一个低权限 Windows 用户，再用该用户注册任务。
- `dsh.env` 里如果写 API Key，注意 NTFS 权限，只给运行账号读。

---

## 限制

- 只支持 Windows；Linux 见同作者的 [`dsh-ubuntu-deploy`](https://github.com/hexisr/dsh-ubuntu-deploy)。
- 不负责安装/配置 SnowLuma、QQ、微信等外部服务。
- 不包含任何 DSH 源码或第三方插件；只调用官方 npm 包。
- 计划任务是“登录时启动”，不是 Windows 服务；服务器重启后需要有人登录（或配置自动登录）才会拉起。

---

## 引用与第三方

- [@deepseek-ai/dsh](https://www.npmjs.com/package/@deepseek-ai/dsh)：DeepSeek 官方 npm 包，版权归其作者；本仓库不打包。
- [Node.js](https://nodejs.org/)（MIT）：运行时，由安装脚本从官方/镜像下载。
- Windows Task Scheduler / PowerShell：系统组件。
- 本项目与 DeepSeek 官方无隶属或背书关系。

## License

MIT
