<p align="center">
  <img src="assets/images/app_icon.png" alt="SaltToast" width="128" />
</p>

<h1 align="center">SaltToast</h1>

<p align="center">
  基于 Flutter 的跨平台 NovelAI 客户端与 AI 对话绘画工作台，支持 Windows、macOS、Linux 和 Android。
</p>

<p align="center">
  <a href="#安装与运行"><img src="https://img.shields.io/badge/Platform-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20Android-blue?style=flat-square" alt="Platforms" /></a>
  <a href="https://dart.dev"><img src="https://img.shields.io/badge/Dart-%3E%3D3.12-0175C2?style=flat-square&logo=dart" alt="Dart" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" alt="License" /></a>
</p>

## 界面预览

![工作台展开视图](assets/images/preview_workbench.jpg)
*完整工作台：参数设置、画板与历史记录、AI 对话*

![侧栏收起视图](assets/images/preview_compact.jpg)
*收起侧栏后的专注看图与对话模式*

<table>
  <tr>
    <td align="center" width="50%">
      <img src="assets/images/preview_mobile_canvas.jpg" alt="移动端画布与悬浮栏" width="320" />
      <br />
      <sub>窄屏 / 移动端画布与可定制底栏</sub>
    </td>
    <td align="center" width="50%">
      <img src="assets/images/preview_mobile_chat.jpg" alt="移动端 AI 对话视图" width="320" />
      <br />
      <sub>窄屏 / 移动端 AI 对话与工具执行</sub>
    </td>
  </tr>
</table>

## 主要功能

### 图像生成与参数
- **NovelAI 协议适配**：支持 NovelAI Diffusion V5 / V4.5 / V4 / V3 及 Furry 系列模型，提供 2D 分辨率画板、采样器与调度器配置、单并发排队和 429 重试。
- **额度与计费提示**：内置 Anlas 消耗计算、Opus 免费档提示以及 V5 体力状态显示。
- **参考与重绘**：支持精准参考（Character / Style / Outfit）、Vibe Transfer、多角色提示词与位置定位、局部重绘、焦点重绘与自由批注画布。
- **ComfyUI 模式**：可通过 PromptToolkit AI Bridge 连接本地 ComfyUI 下发参数并出图。

### AI 对话与工具调用
- **多协议 LLM 接入**：支持 OpenAI Chat / Responses、Anthropic Messages 和 Google Gemini Interactions 接口，支持流式输出、思考强度切换、多模态看图、上下文后台压缩与会话回溯。
- **工作台工具协同**：AI 可在对话中调用工作台能力，包括调整参数、生图与重绘、查看画板和批注、检索标签与管理词库，并支持按预设配置工具权限与批量编排。
- **技能包与 MCP 扩展**：支持导入管理 `SKILL.md` 技能包按需加载文档与资源，并支持接入 HTTP / Stdio MCP 服务。

### 提示词、词库与同步
- **标签补全与语法编辑**：内置 Danbooru 离线词库与 NovelAI 专属标签，支持语法高亮、权重快捷键、SD/NAI 语法互转以及 T5/Qwen Token 计数。
- **词组合预设库与云同步**：支持按分类保存提示词组合与预览图、待整理区整理、导入导出，以及基于 Cloudflare Workers + D1 的可选增量云同步（支持端到端加密）。

### 导出与后处理
- **元数据与水印**：支持 PNG 元数据读取、一键回填参数、脱敏导出、可见水印与 DCT 盲水印。
- **外部绘图与本地放大**：支持通过 Google Interactions、OpenAI 兼容或 `/images/generations`（如 Seedream 5.0）接入外部绘图模型做整图编辑、透明背景和图层拆分；Windows 端另支持基于驱动的 RTX VSR 本地放大。

## 安装与运行

### 下载预构建版本

前往 [GitHub Releases](https://github.com/saltysalrua/Novelai-harness/releases) 下载对应平台产物：
- **Windows (x64)**：`NovelAI-Harness-v*-windows-x64.zip`
- **macOS (Apple Silicon / arm64)**：`NovelAI-Harness-v*-macos-arm64.zip`
- **Linux (x64)**：`NovelAI-Harness-v*-linux-x64.tar.gz`
- **Android**：按设备架构选择对应 `NovelAI-Harness-v*-android-*.apk`

每次正式版与预发布均附带 `SHA256SUMS.txt` 与 GitHub Artifact Attestations 构建溯源证明，下载后可校验文件完整性与来源：

```bash
# 验证已下载文件的 SHA-256 校验和（GNU coreutils；确认输出中包含 <file>: OK）
sha256sum -c --ignore-missing SHA256SUMS.txt

# 验证 GitHub Artifact Attestation 构建溯源（需要 GitHub CLI）
gh attestation verify <file> --owner saltysalrua
```

### 从源码运行

需要 Flutter SDK 与 Dart SDK (`>= 3.12.0`)：

```bash
flutter pub get

flutter run -d windows
flutter run -d macos
flutter run -d linux
flutter run -d android
```

### 检查与测试

```bash
# 静态检查
dart run tool/gates.dart analyze

# 运行单元测试
dart run tool/gates.dart test

# 运行云同步 Worker 测试
dart run tool/gates.dart cloudflare
```

## 相关文档

- [ARCHITECTURE.md](ARCHITECTURE.md)：架构分层、目录结构与核心模块说明
- [MACOS.md](MACOS.md)：macOS 构建、签名与平台注意事项
- [cloudflare/prompt-library-sync/README.md](cloudflare/prompt-library-sync/README.md)：云同步后端部署说明
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)：第三方依赖、数据源与致谢

## 说明与许可

- 本项目为非官方第三方客户端，与 NovelAI (Anlatan, Inc.) 无从属关系，使用需自备合法账号。
- NovelAI Anlas 点数与外部 LLM / 绘图 API 费用均由用户自行承担；API 密钥仅保存在本地设备。
- 本项目基于 [MIT License](LICENSE) 开源。
