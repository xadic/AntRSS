# AntRSS

一个使用 Flutter 编写的跨平台 RSS 阅读器，支持 **Android、Windows 桌面、Web**，并可以直接阅读 **微信公众号文章链接**，收藏的链接可以按自定义分类整理。

界面遵循 Material 3，宽屏（桌面 / 平板 / 大屏浏览器）为「侧边栏 + 列表 + 正文」三栏阅读，窄屏（手机）自动切换为底部导航 + 全屏阅读页。

## 功能特性

- **订阅管理**：粘贴 RSS/Atom 地址、站点主页即可添加；站点主页会自动发现 `<link rel="alternate">` 中的订阅源。
- **三栏阅读**：宽屏下左侧订阅、中间列表、右侧正文，点击即切换，保留列表滚动位置。
- **微信公众号文章**：直接粘贴 `mp.weixin.qq.com` 文章链接，自动抽取正文、作者、公众号名称并按统一排版渲染。
- **通用正文抽取**：RSS 只提供摘要时，会自动抓取原文页面并提取正文（针对 `article` / `#js_content` / `#content` 等常见结构）。
- **收藏 + 分类**：任意文章可收藏到自定义分类（可新建、改名、换色、删除），删除分类时内容自动归入「未分类」。
- **阅读体验**：字号调节、深浅色主题、标记已读 / 星标、搜索筛选、相对时间、封面缩略图。
- **本地存储**：所有订阅、文章、收藏都保存在本地（`shared_preferences`），不上传云端。
- **代理设置**：设置页可配置 **HTTP / SOCKS5 代理**（桌面端 / Android 抓取走代理，SOCKS5 由内置本地转发器实现）与 **CORS 代理前缀**（Web 端跨域），并支持一键「测试连接」。

## 快速开始

```bash
flutter pub get
```

按平台运行：

```bash
flutter run -d windows     # Windows 桌面
flutter run -d chrome      # Web
flutter run -d android     # Android（需已连接设备/模拟器）
```

打包：

```bash
flutter build windows --release   # build/windows/x64/runner/Release/antrss.exe
flutter build apk --release       # build/app/outputs/flutter-apk/app-release.apk
flutter build web --release       # build/web
```

本地预览 Web 产物（自带极简静态服务器）：

```bash
dart run tool/serve.dart 8099   # 打开 http://127.0.0.1:8099
```

## 代理设置

「设置 → 网络」提供两套互不影响的代理配置，保存后立即生效，并可用「测试连接」验证（会请求一次 `news.ycombinator.com/rss`，显示 HTTP 状态、体积与耗时）。

### 1. 代理服务器（桌面端 / Android）

抓取订阅与正文时使用的传输层代理，支持 **HTTP / HTTPS** 与 **SOCKS5**。在设置里先选类型，再填地址：

```
127.0.0.1:7890                  # HTTP 代理
socks5://127.0.0.1:7891         # SOCKS5 代理（也可只填 127.0.0.1:7891 后选 SOCKS5）
socks5://user:pass@host:1080    # 带用户名密码（RFC 1929）
```

- 选择「不使用」即直连。
- **HTTP 代理**：通过 `HttpClient.findProxy` 生效。
- **SOCKS5 代理**：`dart:io` 的 `HttpClient` 只支持 HTTP 代理，因此应用会在 `127.0.0.1` 上启动一个本地转发器，把 HTTP/HTTPS 请求（含 `CONNECT` 隧道）转成 SOCKS5 隧道，对上层完全透明。
- 两者都只影响应用自身的请求；Web 端由浏览器接管网络，此项不生效（界面会标注「Web 端无效」）。

> 常见坑：同一个客户端（如 Clash / v2rayN）的 HTTP 端口与 SOCKS5 端口通常不同（例如 7890 是 HTTP，7891 是 SOCKS5）。**类型选错会表现为「连接超时」**，此时换一种类型再测试即可。

### 2. CORS 代理前缀（Web 端）

浏览器受同源策略限制，Web 端**必须**配置才能在应用内抓取 RSS 与正文：

1. 打开「设置 → 网络 → CORS 代理」；
2. 选择预设（AllOrigins / CorsProxy / r.jina.ai）或填入自己的代理；
3. 支持两种写法：
   - 以 `=`、`?url=` 等结尾的前缀：`https://api.allorigins.win/raw?url=`（自动拼接编码后的地址）；
   - 占位符写法：`https://r.jina.ai/{url}`。

> 提示：Web 端如果没有配置 CORS 代理，添加订阅时会直接提示「跨域请求被浏览器拦截」，正文区也会显示同样的原因与「重试 / 浏览器打开」入口。

## 关于微信公众号文章

- 在微信中打开文章 → 右上角菜单 → **复制链接** → 粘贴到「添加订阅 / 链接」即可。
- 微信对非浏览器环境有风控：若出现「环境异常」或需要验证，请先用浏览器打开一次原文，或在应用内改用「用浏览器打开」。
- 抓取失败时会回退显示已有摘要，并在正文上方提示原因。
- 抓取到的正文仅保存在本地，用于个人阅读。

## 目录结构

```
lib/
├── main.dart                 入口
├── app.dart                  MaterialApp、主题与字体缩放
├── models/models.dart        数据模型（订阅源、文章、收藏、分类、设置）
├── services/
│   ├── network.dart          HTTP 抓取、代理调度、编码探测、错误提示
│   ├── proxy_spec.dart       代理字符串解析（HTTP / SOCKS5 / 认证）
│   ├── http_client_io.dart   桌面端客户端（findProxy / SOCKS5 转发器）
│   ├── http_client_stub.dart Web 端客户端（条件导入）
│   ├── socks5_bridge.dart    本地 HTTP→SOCKS5 转发器（SOCKS5 握手）
│   ├── feed_parser.dart      RSS 2.0 / Atom / RDF 解析、订阅发现、时间解析
│   ├── article_extractor.dart 通用网页与微信文章正文抽取
│   └── store.dart            全局状态、持久化、业务逻辑（ChangeNotifier）
├── theme/app_theme.dart      Material 3 明暗主题
├── utils/utils.dart          URL 处理、时间格式化等工具
└── ui/
    ├── home_shell.dart       响应式主框架（侧边栏 / 底部导航）
    ├── articles_pane.dart    文章列表（搜索、筛选、批量已读）
    ├── reader_view.dart      阅读器（正文、字号、收藏、星标）
    ├── feeds_view.dart       订阅源管理
    ├── bookmarks_view.dart   收藏与分类
    ├── settings_view.dart    设置
    ├── dialogs.dart          添加订阅、分类选择、确认等对话框
    └── widgets/              通用组件（列表项、头像、空状态等）
```

## 技术栈

| 用途 | 依赖 |
| --- | --- |
| 网络请求 | `http` |
| RSS / Atom 解析 | `xml` |
| HTML 解析与正文抽取 | `html` |
| 正文渲染 | `flutter_widget_from_html_core` |
| 本地存储 | `shared_preferences` |
| 外部浏览器打开 | `url_launcher` |

## 已知限制

- 需要登录 / 反爬严格的站点可能无法抓取正文，此时会回退到 RSS 摘要或提示用浏览器打开。
- 微信文章的图片经过防盗链处理，部分图片可能无法在应用内显示。
- 暂无后台定时刷新与云同步，刷新在启动时或手动触发。
