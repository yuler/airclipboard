# airclipboard

[![Release](https://img.shields.io/github/v/release/yuler/airclipboard?label=release)](https://github.com/yuler/airclipboard/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](#license)
[![Website](https://img.shields.io/badge/website-airclipboard.yuler.dev-0f172a)](https://airclipboard.yuler.dev)
[![Platforms](https://img.shields.io/badge/platforms-macOS%20%7C%20Linux%20%7C%20iOS-informational)](#支持平台与架构)

[English](./README.md) | **简体中文**

**私人版纯文本 AirDrop —— 跨设备、免账号、端到端加密的极简云剪贴板。**

在手机上复制一段文字、验证码或命令，电脑上立刻可贴；在电脑上复制一段内容，手机上一键拉取。不绑定操作系统生态，不依赖聊天软件中转，不收集任何账号与明文数据。

---

## 为什么做 airclipboard？

如果你符合以下任意一种场景，你会懂传统方案有多割裂：

* **跨生态混搭**：用着 iPhone + Linux / Windows，或者 Android + Mac，系统自带的接力/隔空剪贴板完全不可用。
* **受限网络环境**：公司电脑不方便登私人微信/Telegram，或者手机与电脑处于隔离的内网/不同局域网。
* **不想把聊天软件当剪贴板**：每次传一段链接或验证码，都要切进文件传输助手 → 粘贴 → 发送 → 另一端再手动选中复制，操作路径太长。
* **拒绝隐私裸奔与账号繁琐**：剪贴板里经常有密码、Token、地址和敏感片段，不想注册第三方账号，也不想把明文存进陌生人的数据库。
* **偶尔需要临时传给别人 / 公用机**：想让同事把一段配置发到自己剪贴板，或临时在另一台电脑贴一段文字，但不想让对方装 App，更不想暴露自己的常用剪贴板。

`airclipboard` 只做一件事：**把跨设备纯文本传递的摩擦压到最低，同时把隐私控制权 100% 留在你手里。**

---

## 核心特性

* **极度克制的定位**：专注短文本同步（链接、代码段、验证码、笔记片段），不塞文件传输、富文本历史库或社交功能。
* **免账号匿名 + 端到端加密（E2EE）**：无需注册登录，扫码即完成设备配对；所有内容在端侧经 `AES-256-GCM` 加密，盲中继服务器仅见密文，且只做几分钟的内存短时缓存。
* **移动端极短触发入口**：针对 iOS/Android 禁止后台静默读剪贴板的系统限制，深度适配原生快捷方式：
  * **iOS**：快捷指令（支持敲击背面 / Action Button / 控制中心一键触发）+ 系统分享菜单直传。
  * **Android** *（规划中）*：下拉快捷磁贴无感秒传 + 任意界面划词菜单直接「发到电脑」。
* **多级连接，自由自建**：
  * 同局域网优先 **LAN 直连**（支持 mDNS 自动发现），无公网也能用。
  * 支持直接填入 **Tailscale** 内网节点，纯自用甚至无需公网服务器。
  * 支持 **自建 Rust 单文件 Relay**，后续支持 **一键部署 Cloudflare Worker**，也兼容公共免费盲中继。
* **临时访客与部分授权**：PC 端一键生成限时二维码，支持设置 **仅写入（`write-only`）** 或 **阅后即焚（`read-once`）** 权限。对方无需安装任何客户端，手机扫码打开纯静态网页即可加密发送（密钥通过 URL `#fragment` 传递，不经过服务器），到期、阅后或由发起端主动关闭后自动销毁。

---

## 支持平台与架构

| 平台 / 组件            | 形态                                                         | 技术栈            | 状态                     |
| ---------------------- | ------------------------------------------------------------ | ----------------- | ------------------------ |
| **Relay 盲中继**       | 轻量单文件服务（内嵌静态 Web） / CF Worker *（规划中）*      | Rust / TypeScript | 已实现（Rust）           |
| **CLI & 后台守护进程** | 命令行 + 无头守护进程（Linux TUI / 托盘规划中）              | Go                | 已实现（CLI & Daemon）   |
| **macOS**              | 原生菜单栏常驻应用 + LaunchAgent                             | Swift             | 已实现                   |
| **iOS**                | AppIntent 快捷指令 + 控制中心 + Share Extension              | Swift             | 已实现（TestFlight）     |
| **Web（访客/应急）**   | 免安装纯静态页面（本地 Web Crypto 加密）                     | HTML + CSS + JS   | 已实现                   |
| **Android**            | 快捷磁贴 + 透明发送通道 + 划词菜单                           | Kotlin            | 规划中                   |
| **Windows**            | CLI / 托盘（原生 GUI 待定）                                  | Go                | 规划中                   |

完整的技术选型、加密规范与交互时序图请参阅 [`docs/ARCHITECTURE.md`](./docs/ARCHITECTURE.md)，协议细节见 [`spec/PROTOCOL.md`](./spec/PROTOCOL.md)，术语定义见 [`GLOSSARY.md`](./GLOSSARY.md)。

---

## 安装

```sh
curl -fsSL https://airclipboard.yuler.dev/install.sh | sh
```

* **macOS 14+**：安装 `AirClipboard.app` 到 `/Applications`，并把内置的 `airclipboard` 链接到 `~/.local/bin/airclipboard`。如需仅安装独立 CLI，可加 `--cli`（`curl -fsSL https://airclipboard.yuler.dev/install.sh | sh -s -- --cli` 或 `AIRCLIPBOARD_CLI_ONLY=1`）。
* **Linux（amd64 / arm64）**：安装独立版 `airclipboard` CLI 到 `~/.local/bin/airclipboard`。
* 重复执行即原地升级；`AIRCLIPBOARD_VERSION=X.Y.Z` 可指定当前发版线（`desktop-v*` 或 `cli-v*`）的版本。所有产物见 [Releases](https://github.com/yuler/airclipboard/releases)。

## 发布

每条发版线独立打 tag、独立递增版本号（完整发版流程与版本关系见 [`docs/RELEASING.md`](./docs/RELEASING.md)，也可直接运行 `mise run release` 交互式打 tag）：

| 发版线    | Tag              | 产物                                                                          |
| --------- | ---------------- | ----------------------------------------------------------------------------- |
| `desktop` | `desktop-vX.Y.Z` | 签名公证 DMG（内置 CLI）、`SHA256SUMS`、`appcast.xml`                         |
| `cli`     | `cli-vX.Y.Z`     | 独立 CLI（`linux-{amd64,arm64}`、已签名 `darwin-{amd64,arm64}`）、`SHA256SUMS` |
| `relay`   | `relay-vX.Y.Z`   | 规划中                                                                        |
| `ios`     | `ios-vX.Y.Z`     | TestFlight 上传 + GitHub Release 发版记录                                     |
| `android` | `android-vX.Y.Z` | APK *（规划中）*                                                              |

* **桌面发布**：在 `main` 上推送 `desktop-vX.Y.Z` 标签，`.github/workflows/release-desktop.yml` 会构建、签名（Developer ID）、公证 DMG（内置同一 commit 编译的 CLI），创建 GitHub Release（`--latest`），再触发 Pages 部署。
* **CLI 发布**：在 `main` 上推送 `cli-vX.Y.Z` 标签，`.github/workflows/release-cli.yml` 会构建 Linux 与 Developer ID 签名的 macOS 独立 CLI 二进制，创建 GitHub Release，再触发 Pages 部署。
* **iOS 发布**：在 `main` 上推送 `ios-vX.Y.Z` 标签，`.github/workflows/release-ios.yml` 会以 `MARKETING_VERSION=X.Y.Z` 归档签名并上传 TestFlight，创建 GitHub Release，再触发 Pages 部署。
* **`latest.json`**：Pages 部署时由 [`scripts/pages-latest-json.sh`](./scripts/pages-latest-json.sh) 根据 GitHub Releases 生成 `https://airclipboard.yuler.dev/releases/<line>/latest.json`，`install.sh` 和各端更新检查读取它。手动修改 Release 后，重新运行 Pages workflow 即可刷新。
* **自动更新**：macOS App 使用 [Sparkle](https://sparkle-project.org)。[`scripts/macos-appcast.sh`](./scripts/macos-appcast.sh) 基于前 3 个 desktop release 生成 `appcast.xml` 与二进制 delta 并附加到 Release，Pages 在 `https://airclipboard.yuler.dev/releases/desktop/appcast.xml` 提供 feed。更新弹窗会列出区间内每个版本的变更。一次性配置：运行 Sparkle 的 `generate_keys`，私钥存为 secret `SPARKLE_EDDSA_PRIVATE_KEY`，公钥存为仓库变量 `SPARKLE_PUBLIC_ED_KEY`。`airclipboard upgrade` 会按运行形态自动分流更新（`AirClipboard.app` 内置版走 `desktop` 线更新整个 App，独立安装版走 `cli` 线替换二进制；`--check` 仅列出变更链接）。
* **本地构建**：`VERSION=X.Y.Z mise run macos:release`（产物在 `macos/.build/release/`）或 `VERSION=X.Y.Z mise run cli:release`（产物在 `cli/.build/release/`）。凭据从根目录 `.env` 读取（见 [`.env.example`](./.env.example)）；无凭据时使用 ad-hoc 签名并跳过公证。

---

## 连接与部署方式

`airclipboard` 支持三种后端连接模式，均可在客户端随时切换或组合降级：

1. **纯局域网 / Tailscale 直连模式（零服务器）**：在电脑端启动本地监听（局域网支持 mDNS 自动发现），手机直接通过局域网或 Tailscale 地址推送与拉取，流量完全不经过公网。
2. **私有 Rust Relay 模式（推荐自建）**：单二进制文件，内置访客静态网页，低内存常驻，丢在任意 VPS 或家庭 NAS 即可运行。
3. **Cloudflare Worker 模式 *（规划中）***：一键部署至个人 Cloudflare 账号，利用免费额度即可满足个人全天候跨网同步。

---

## 路线图

- [x] 确定 HTTP/WS 极简协议规范（`spec/PROTOCOL.md`）与跨语言 E2EE 测试向量（`spec/crypto-test-vectors.json`）
- [x] Rust Relay 盲中继服务端（含内存 TTL、限流与内嵌静态 Web 访客页）
- [x] Go CLI 与后台守护进程（含 macOS Keychain 密钥存储、mDNS 局域网直连、Linux 剪贴板适配）
- [x] macOS Swift 菜单栏客户端（签名公证 DMG 发版）
- [x] iOS Swift 客户端（`AirClipboardKit`、AppIntents 快捷指令、控制中心组件、系统分享扩展与 TestFlight CI）
- [x] 临时访客二维码授权流（`write-only` / `read-once` 与发起端主动关闭）
- [ ] Linux TUI / 系统托盘
- [ ] iOS App Store 正式上架
- [ ] Relay 预编译产物与 Docker 镜像发布（`relay-v*` 发版线）
- [ ] Android Kotlin 客户端（`TileService` 快捷磁贴与 `ACTION_PROCESS_TEXT` 划词直传）
- [ ] Cloudflare Worker 一键部署模板
- [ ] Windows CLI / 系统托盘

---

## License

MIT
