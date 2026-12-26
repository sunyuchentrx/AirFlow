<p align="center">
  <img src="assets/icon/airflow_logo.png" width="88" height="88" alt="AirFlow Logo" />
</p>

<h1 align="center">AirFlow</h1>

<p align="center">
  像空气一样存在，让流量自然流动。<br/>
  极简风格、AI 驱动的跨平台代理客户端（Flutter + Concord Rust 内核）。
</p>

## 界面预览

> 以下预览均由真实 Flutter 界面组件在隔离环境中配合示例数据渲染生成，不包含任何本机截图或个人信息。

| 首次导入 | 主界面（暗色 · 对话反馈） | 主界面（亮色） | 节点选择 |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/onboarding_dark.png" width="210" alt="首次导入" /> | <img src="docs/screenshots/home_dark.png" width="210" alt="主界面暗色" /> | <img src="docs/screenshots/home_light.png" width="210" alt="主界面亮色" /> | <img src="docs/screenshots/nodes_dark.png" width="210" alt="节点选择" /> |

## 核心特性

- **极简体验**：大面积留白、立体呼吸主控钮与底部自然语言命令栏，平时静默无打扰。
- **Concord Rust 内核**：低内存与低 CPU 占用，支持 Clash / Base64 订阅自动解析、原生 `smart` 智能测速组、系统代理与桌面端 TUN 全局增强模式。
- **零配置本地 AI CLI**：桌面端自动检测本机已安装的 **Codex**、**Claude Code**、**Gemini CLI**、**OpenCode**，直接复用本机登录态，无需额外填写 API Key。
- **OpenAI 兼容 API**：支持 DeepSeek、通义千问、OpenAI、Ollama 等预设；模型 API 域名强制走 `DIRECT`，避免断网死锁。
- **安全可回滚**：大模型绝不直接手写 YAML，所有改动经由确定性编译器生成并通过 `concord -t` 校验、热重载与快照回滚；仅向模型传递脱敏节点名与规则摘要，订阅链接、密码与 UUID 绝不上传。
- **原生多端支持**：
  - macOS：一体化透明标题栏、原生菜单栏托盘（`NSStatusItem`）、系统代理与授权 TUN 模式。
  - Android：`VpnService` 与 Concord `libconcord.so` FFI 桥接框架。

## 快速开始

### 1. 拉取并校验 Concord 内核

```bash
./scripts/fetch_concord.sh
```

脚本会从 [concord-net/concord](https://github.com/concord-net/concord/releases) 下载对应平台二进制并执行 SHA256 校验，安装到 `bin/concord`。

### 2. 运行 macOS 桌面端

```bash
flutter pub get
flutter run -d macos
```

- 打开后可点击「使用示例链接体验」或直接粘贴你的 Clash / Base64 订阅链接。
- 点击右上角「模型」可切换本地 AI CLI 或配置 OpenAI 兼容 API。

### 3. 测试与校验

```bash
flutter analyze
flutter test
```

### 4. Android 构建（可选）

```bash
# 先交叉编译 arm64-v8a libconcord.so（需要 Rust 与 Android NDK）
./scripts/build_concord_android.sh
flutter build apk --debug
```

## 开源与致谢

- 代理核心使用 [Concord](https://github.com/concord-net/concord)（GPL-3.0-or-later），二进制不随仓库提交，由 `scripts/fetch_concord.sh` 按需拉取校验。
