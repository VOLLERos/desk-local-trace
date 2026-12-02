# 本机请求台 · desk-local-trace

面向 macOS 的原生本机 HTTP / HTTPS / WebSocket 请求调试台，用于替代 Proxyman 的日常本机开发抓包与 HAR 排查流程（独立开发和维护，与 Proxyman 官方无隶属关系）。

它只代理你自己登记的本机回环服务端口（`127.0.0.1`、`localhost`、`::1`），**不修改系统代理、不安装系统根证书、不需要管理员权限**，适合调试本地后端接口、查看慢请求和连接失败阶段、双选对比两条请求，以及导出自动脱敏的分享版 HAR。

![本机请求台主窗口](docs/screenshot.png)

## 主要能力

- **安全边界清晰**：仅监听 `127.0.0.1` 随机端口，仅转发至已登记的本机回环目标端口，未登记端口直接返回 `403`。
- **协议与时序**：基于锁定版本 `mitmproxy 12.3.1` 引擎，支持 HTTP/1.1、HTTP/2（客户端至代理）、分块流式响应（SSE / NDJSON）、WebSocket 双向帧与分阶段耗时时间线（DNS、连接、TLS、发送、等待、接收）。
- **检索、标注与对比**：按应用标记（`X-Debug-Client`）、域名、协议/状态/慢请求快捷筛选，`⌘F` 全文检索，为请求添加标注，按住 `⌘` 双选两条请求并排对比头部、正文与时间线。
- **本地保存与脱敏分享**：`⌘S` 保存完整本地 HAR 1.2（含标注）；`⇧⌘E` 导出脱敏分享 HAR，自动遮蔽认证头、Cookie、自定义头以及常见敏感字段（`token`、`password`、`secret`、`api_key` 等），并可追加自定义遮蔽字段名。
- **按需会话级 HTTPS**：不触碰系统钥匙串；勾选本轮 HTTPS 测试后在临时目录生成仅限当前用户可读的会话 CA，仅由测试客户端显式通过 `--cacert` 信任，停止录制自动清理。

## 系统要求与依赖

- **系统**：macOS 14.0（Sonoma）及以上（Apple Silicon 与 Intel 均支持按本机架构构建）。
- **工具依赖**：
  - Xcode Command Line Tools（`xcode-select --install`）
  - **Python 3.13**（例如 `brew install python@3.13`）
  - **uv**（例如 `brew install uv`）

## 一条命令构建

```sh
git clone https://github.com/VOLLERos/desk-local-trace.git
cd desk-local-trace
./build.sh
```

构建完成后会在仓库根目录生成 `本机请求台.app`（默认使用 ad-hoc 签名 `-` 和默认 Bundle ID `io.github.volleros.desk-local-trace`）。

### 自定义签名、Bundle ID 与 Python 3.13 路径

复制一份本地配置模板（已被 `.gitignore` 忽略）：

```sh
cp config.local.sh.example config.local.sh
```

可按需设置环境变量或在 `config.local.sh` 中指定：

- `SIGN_ID`：代码签名证书名称或 SHA-1 指纹，默认 `-`（ad-hoc）。
- `BUNDLE_ID_PREFIX` / `BUNDLE_ID`：自定义应用包标识，默认 `io.github.volleros.desk-local-trace`。
- `PYTHON_BIN`（或运行时 `TRACE_PYTHON`）：自定义 Python 3.13 可执行文件路径。

运行应用时，程序会按以下顺序自动查找 Python 3.13 解释器：

1. 环境变量 `TRACE_PYTHON`
2. 偏好设置 `defaults write <你的BundleID> pythonPath /path/to/python3.13`
3. `/opt/homebrew/opt/python@3.13/bin/python3.13`
4. `/usr/local/opt/python@3.13/bin/python3.13`
5. `/Library/Frameworks/Python.framework/Versions/3.13/bin/python3.13`
6. `PATH` 中的 `python3.13`

## 3 分钟上手（马上看到结果）

### 方式 A：启动自带的回环测试服务并亲自抓一条请求

1. 启动测试服务（会输出临时监听端口，例如 `54321`）：

   ```sh
   .build/engine/bin/python tests/service.py
   ```

2. 打开刚构建好的应用：

   ```sh
   open 本机请求台.app
   ```

3. 点击窗口左上角录制按钮，在「接入自己的测试服务」填入上面打印的端口，点击「开始记录」。右下角会出现本轮代理地址 `127.0.0.1:<代理端口>`。
4. 在另一个终端通过显式代理发出请求（替换端口）：

   ```sh
   http_proxy=http://127.0.0.1:<代理端口> no_proxy='' NO_PROXY='' \
     curl -H 'X-Debug-Client: demo-cli' http://127.0.0.1:<服务端口>/api/slow
   ```

5. 窗口中立即出现 `200` 请求行；点击后可在下方切换头部、正文和时间线查看约 240 ms 的等待耗时。点击右侧书签可加标注，按 `⇧⌘E` 可导出脱敏 HAR 并用 `⌘O` 重开核对。

### 方式 B：一键跑完自动化回环测试

无需修改系统代理或安装根证书，一条命令即可验证 HTTP/1.1、HTTP/2、HTTPS（含未信任 CA 拒绝与显式信任通过）、SSE 流式响应、WebSocket 双向消息、端口拒绝（`502`）、未登记端口拦截（`403`）以及分享 HAR 脱敏回读：

```sh
./tests/run.sh
```

通过时终端会打印 JSON 摘要，包含 `"upstream_requests": 12`、`"captured": 14`、`"shared_reopened": 14` 等字段，并在本地忽略目录 `tests/results/` 写入本次自测产物。

## HTTPS 信任与脱敏边界

- **HTTPS**：勾选「允许本轮 HTTPS 测试」后，引擎在 `0700` 权限的临时目录生成会话 CA；点击右下角代理地址可复制临时公开 CA 路径，仅在被测客户端显式传入（如 `curl --cacert <CA路径>`）。停止录制即删除临时目录。**本应用不包含安装系统根证书、修改系统代理或安装网络扩展的功能。**
- **脱敏导出边界**：分享 HAR 会重写为干净的 HAR 1.2，剥离 Cookie、认证头、自定义头、自由文本、二进制图片正文和手写标注，并按字段名遮蔽查询参数、JSON、表单和结构化 WebSocket 消息中的敏感键；但 **URL 路径和未命名的普通 JSON 文本仍可能包含业务信息**，外发前建议用 `⌘O` 重开复查。

## 所需权限与理由

- **无需管理员权限（sudo）**、无需辅助功能、无需屏幕录制、无需安装根证书或修改网络配置。
- 仅使用标准用户态本机回环 Socket（`127.0.0.1`）以及系统文件选择对话框读写你主动打开/保存的 `.har` 文件。

## 卸载办法

1. 退出正在运行的「本机请求台」，删除 `本机请求台.app`（若曾复制到 `/Applications`，一并删除）。
2. 如需清除界面偏好设置，执行（按你构建时使用的 Bundle ID 调整）：

   ```sh
   defaults delete io.github.volleros.desk-local-trace
   ```

## 许可证与第三方说明

- 自有代码采用 **MIT License**（`Copyright (c) 2026 LD`），全文见 [LICENSE](LICENSE)。
- 底层代理核心使用 **mitmproxy 12.3.1**（MIT，`Copyright (c) 2013, Aldo Cortesi. All rights reserved.`，全文见 [upstream/mitmproxy-LICENSE](upstream/mitmproxy-LICENSE)）。
- 全部 42 项固定 Python 依赖的许可证与版权清单（含 `ldap3` LGPLv3、`urwid` LGPL-2.1-only 等组件的合规说明）详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。构建产物会将上述全部许可一并打包至 `本机请求台.app/Contents/Resources/Licenses/`。
