<p align="center">
  <img src="assets/logo.png" width="128" height="128" alt="Touch Bar 额度应用图标">
</p>
<h1 align="center">Touch Bar 额度</h1>
<p align="center"><strong>在 MacBook Pro 的 Touch Bar 上查看 Codex 和 Cursor 剩余额度</strong></p>
<p align="center">macOS · Apple 芯片 · 原生 AppKit</p>

## ✨ 使用体验

| 位置 | 显示内容 |
| --- | --- |
| 📊 **Touch Bar 控制条** | 两个产品图标和剩余百分比。关掉 Codex 或 Cursor 的窗口后，小工具仍可在后台查询额度。 |
| 👆 **轻点额度按钮** | 按产品分组显示各周期的剩余百分比和重置时间。同组共用的重置时间只显示一次，横向滑动可看更多。 |
| 🔄 **菜单栏** | 查看额度和上次更新时间，也可以立即刷新或退出。 |

启动时、每五分钟和系统唤醒后会刷新。黄色数字表示上次成功读取的额度。首次无法读取时显示横线。

## 🛠️ 从源码构建

需要一台 **配有实体 Touch Bar 的 Apple 芯片 MacBook Pro**，以及 Xcode 命令行工具。实体显示已在 macOS 27.2.1 验证。请先在 ChatGPT 桌面端登录 Codex，并在 Cursor 中登录 Cursor 账号。

```sh
git clone https://github.com/sxy98/touchbar-quota.git
cd touchbar-quota
```

### 1. 准备 CodexBar CLI

用于获取 Cursor 额度。下面的命令下载固定的 Apple 芯片版本，校验归档后再解包。

```sh
(
  set -eu
  archive="$(mktemp -t touchbar-quota-codexbar)"
  trap 'rm -f "$archive"' EXIT
  curl -fsSL -o "$archive" \
    https://github.com/steipete/CodexBar/releases/download/v0.85.0/CodexBarCLI-v0.85.0-macos-arm64.tar.gz
  printf '%s  %s\n' \
    741c2d6f18c895b1c2ccf79893f287deac1d62ececb31f5a338473eb1e69f308 "$archive" | shasum -a 256 -c -
  mkdir -p vendor/codexbar
  tar -xzf "$archive" -C vendor/codexbar
)
```

### 2. 构建并打开

```sh
./test.sh
./build.sh
open "Touch Bar 额度.app"
```

如果没看到摘要，请在 **系统设置 → 键盘 → Touch Bar 设置** 中启用 App 控制和控制条，并收起展开的系统控制条。菜单栏图标提供相同的额度信息。

## 🔎 数据来源

- **Codex** 通过已登录的 Codex CLI App Server 查询。控制条优先显示短周期额度，详情显示账号提供的其他周期和额度池。[Codex App Server](https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt)
- **Cursor** 通过 CodexBar CLI 查询。控制条优先显示套餐总额度。登录会话的读取与缓存由 CodexBar 管理。[CodexBar 的 Cursor 说明](https://github.com/steipete/CodexBar/blob/main/docs/cursor.md)

Touch Bar 的常驻按钮依赖 macOS 未公开的控制条接口。系统版本变化可能影响显示。
