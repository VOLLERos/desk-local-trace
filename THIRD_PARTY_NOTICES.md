# Third-Party Notices

本仓库（**本机请求台 / desk-local-trace**）的自有源码（`Sources/`、`tests/`、`build.sh`、`Info.plist`、`assets/` 等）采用 MIT 许可证（见 [LICENSE](LICENSE)），版权归属 `Copyright (c) 2026 LD`。

本应用在构建时通过 `uv` 依据 [`upstream/requirements.txt`](upstream/requirements.txt) 安装固定版本的 Python 依赖，并将 `site-packages` 打包到 `本机请求台.app/Contents/Resources/vendor/`，同时将各包随附的许可证文件复制到 `本机请求台.app/Contents/Resources/Licenses/`。

> **重要合规说明（分发预编译应用时）**
>
> - 本仓库本身仅跟踪源码、依赖锁定表 [`upstream/requirements.txt`](upstream/requirements.txt) 与 [`upstream/mitmproxy-LICENSE`](upstream/mitmproxy-LICENSE)，不含预编译 `.app` 或 Python wheels。
> - 如需分发包含 `Contents/Resources/vendor/` 的构建产物，须遵守下列全部第三方许可证义务：
>   - **LGPL 组件**（`ldap3==2.9.1` 为 **LGPL-3.0-or-later**，`urwid==4.0.13` 为 **LGPL-2.1-only**）：保留相应 LGPL 许可证全文与版权声明，保留使用者修改与替换该组件（例如替换 `Contents/Resources/vendor/` 中对应包）的权利，并按条款提供对应版本的源码或合规获取方式。
>   - **MPL-2.0 组件**（`certifi==2026.11.20`、`publicsuffix2==2.20191221` 含 MPL-2.0 公共后缀列表数据）：保留原许可证声明；若对受 MPL-2.0 约束的文件本身做了修改，须按 MPL-2.0 提供对应源码。
>   - **MIT / BSD / Apache-2.0 / PSF-2.0 组件**：保留原作者版权声明、许可证全文与免责条款。

---

## 核心协议引擎

- **mitmproxy** `12.3.1`（上游 Git 标签 `v12.3.1`，提交 `51c1d6b2d8d3367a773411eb7a3eeccec82b3ea7`）
  - 许可证：MIT（全文见 [`upstream/mitmproxy-LICENSE`](upstream/mitmproxy-LICENSE)）
  - 版权：`Copyright (c) 2013, Aldo Cortesi. All rights reserved.`
  - 使用范围：通过 `Sources/engine.py` 调用其 HTTP/HTTPS/WebSocket 代理核心与 HAR 映射模块；未修改上游源码。

---

## 全部 42 项固定 Python 依赖清单

以下列表与 [`upstream/requirements.txt`](upstream/requirements.txt) 逐项一一对应，许可证与版权信息均核自对应版本的 Python 包元数据与随包许可文件（在构建后位于 `Contents/Resources/vendor/` 及 `Contents/Resources/Licenses/python-packages/`）：

| # | 包名 | 固定版本 | 许可证 | 版权 / 作者 | 说明与范围 |
|---:|---|---|---|---|---|
| 1 | `aioquic` | `1.2.0` | BSD-3-Clause | Copyright (c) Jeremy Lainé | QUIC / HTTP/3 协议支持（mitmproxy 传递依赖） |
| 2 | `argon2-cffi` | `25.1.0` | MIT | Copyright (c) 2015 Hynek Schlawack and the argon2-cffi contributors | 密码哈希库（mitmproxy 传递依赖） |
| 3 | `argon2-cffi-bindings` | `26.2.0` | MIT | Copyright (c) 2021 Hynek Schlawack and the argon2-cffi-bindings contributors | `argon2-cffi` 底层绑定 |
| 4 | `asgiref` | `3.12.1` | BSD-3-Clause | Copyright (c) Django Software Foundation and individual contributors | ASGI 辅助工具（mitmproxy 传递依赖） |
| 5 | `attrs` | `26.1.0` | MIT | Copyright (c) 2015 Hynek Schlawack and the attrs contributors | 数据类工具库 |
| 6 | `backports-zstd` | `1.7.0` | PSF-2.0（含 zstd BSD-3-Clause / GPL-2.0 双许可声明） | Python Software Foundation / Rogdham / Meta Platforms, Inc. (zstd) | Zstandard 解压支持 |
| 7 | `bcrypt` | `5.0.0` | Apache-2.0 | The Python Cryptographic Authority developers | 加密哈希库（mitmproxy 传递依赖） |
| 8 | `blinker` | `1.9.0` | MIT | Copyright 2010 Jason Kirtland | 信号分发库（Flask 传递依赖） |
| 9 | `brotli` | `1.2.1` | MIT | Copyright (c) 2009, 2010, 2013-2016 by the Brotli Authors | Brotli 压缩解压 |
| 10 | `certifi` | `2026.11.20` | MPL-2.0 | Kenneth Reitz / Certifi Contributors（含 Mozilla CA Bundle） | 默认根证书包（上游校验用） |
| 11 | `cffi` | `2.1.1` | MIT-0 (MIT No Attribution) | Armin Rigo, Maciej Fijalkowski | C 外部函数接口 |
| 12 | `click` | `8.5.1` | BSD-3-Clause | Copyright 2014 Pallets | 命令行框架（Flask 传递依赖） |
| 13 | `cryptography` | `50.0.2` | Apache-2.0 OR BSD-3-Clause | The Python Cryptographic Authority and individual contributors | TLS 与 X.509 证书处理 |
| 14 | `flask` | `3.1.3` | BSD-3-Clause | Copyright 2010 Pallets | Web 框架（mitmproxy 传递依赖） |
| 15 | `h11` | `0.16.0` | MIT | Copyright (c) 2016 Nathaniel J. Smith and other contributors | HTTP/1.1 协议库 |
| 16 | `h2` | `4.4.1` | MIT | Copyright (c) 2015-2020 Cory Benfield and contributors | HTTP/2 协议状态机 |
| 17 | `hpack` | `4.2.0` | MIT | Copyright (c) 2014 Cory Benfield | HTTP/2 头部压缩 |
| 18 | `hyperframe` | `6.1.0` | MIT | Copyright (c) 2014 Cory Benfield | HTTP/2 帧解析 |
| 19 | `itsdangerous` | `2.2.0` | BSD-3-Clause | Copyright 2011 Pallets | 签名序列化（Flask 传递依赖） |
| 20 | `jinja2` | `3.1.6` | BSD-3-Clause | Copyright 2007 Pallets | 模板引擎（Flask 传递依赖） |
| 21 | `kaitaistruct` | `0.11` | MIT | Copyright (c) 2015-2025 Kaitai Project | 二进制结构解析运行库 |
| 22 | `ldap3` | `2.9.1` | **LGPL-3.0-or-later (LGPLv3)** | Giovanni Cannata | LDAP 协议库（mitmproxy 传递依赖；分发二进制须保留替换权及源码义务） |
| 23 | `markupsafe` | `3.0.4` | BSD-3-Clause | Copyright 2010 Pallets | 标记转义（Jinja2 传递依赖） |
| 24 | `mitmproxy` | `12.3.1` | MIT | Copyright (c) 2013, Aldo Cortesi. All rights reserved. | 代理与 HAR 核心（上游提交 `51c1d6b`） |
| 25 | `mitmproxy-macos` | `0.12.16` | MIT | mitmproxy contributors (`mitmproxy/mitmproxy-rs`) | macOS 原生桥接组件 |
| 26 | `mitmproxy-rs` | `0.12.16` | MIT | mitmproxy contributors (`mitmproxy/mitmproxy-rs`) | Rust 运行时桥接元包（与 `mitmproxy-macos` 同源） |
| 27 | `publicsuffix2` | `2.20191221` | MIT AND MPL-2.0 | nexB Inc., Tomaz Solc, David Wilson and others; Mozilla Public Suffix List (MPL-2.0) | 公共域名后缀解析 |
| 28 | `pyasn1` | `0.6.5` | BSD-2-Clause | Copyright (c) 2005-2020, Ilya Etingof | ASN.1 编解码 |
| 29 | `pycparser` | `3.12` | BSD-3-Clause | Copyright (c) 2008-2027, Eli Bendersky | C 解析器（cffi 依赖） |
| 30 | `pylsqpack` | `0.3.24` | BSD-3-Clause | Copyright (c) Jeremy Lainé | QPACK 头部压缩（aioquic 依赖） |
| 31 | `pyopenssl` | `26.4.0` | Apache-2.0 | The pyOpenSSL developers | OpenSSL Python 封装 |
| 32 | `pyparsing` | `3.3.3` | MIT | Copyright (c) 2003-2025 Paul McGuire | 语法解析器 |
| 33 | `pyperclip` | `1.11.0` | BSD-3-Clause | Copyright (c) 2014, Al Sweigart | 剪贴板辅助库（mitmproxy 传递依赖） |
| 34 | `ruamel-yaml` | `0.19.1` | MIT | Copyright (c) 2014-2026 Anthon van der Neut, Ruamel bvba | YAML 解析器 |
| 35 | `service-identity` | `26.1.0` | MIT | Copyright (c) 2014 Hynek Schlawack and the service-identity contributors | TLS 服务身份校验 |
| 36 | `sortedcontainers` | `2.4.0` | Apache-2.0 | Copyright 2014-2019 Grant Jenks | 有序容器数据结构 |
| 37 | `tornado` | `6.5.10` | Apache-2.0 | Facebook / Tornado Authors | 异步网络框架（mitmproxy 及回环测试服务依赖） |
| 38 | `typing-extensions` | `4.16.0` | PSF-2.0 | Python Software Foundation / typing_extensions contributors | Python 类型注解向后兼容 |
| 39 | `urwid` | `4.0.13` | **LGPL-2.1-only** | Ian Ward and urwid contributors | 终端界面库（mitmproxy 传递依赖；分发二进制须保留替换权及源码义务） |
| 40 | `wcwidth` | `0.9.5` | MIT | Copyright (c) 2014 Jeff Quast | 终端字符宽度计算 |
| 41 | `werkzeug` | `3.1.9` | BSD-3-Clause | Copyright 2007 Pallets | WSGI 工具集（Flask 传递依赖） |
| 42 | `wsproto` | `1.3.2` | MIT | Copyright (c) 2017 Benno Rice and contributors | WebSocket 协议状态机 |

---

## mitmproxy 原版许可证全文

完整副本同步保留于 [`upstream/mitmproxy-LICENSE`](upstream/mitmproxy-LICENSE)：

```text
Copyright (c) 2013, Aldo Cortesi. All rights reserved.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```
