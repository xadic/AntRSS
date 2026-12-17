# AntRSS

一个使用 Flutter 编写的跨平台 RSS 阅读器，支持 **Android、Windows 桌面、Web**，并可以直接阅读 **微信公众号文章链接**，收藏的链接可以按自定义分类整理。

界面遵循 Material 3，宽屏（桌面 / 平板 / 大屏浏览器）为「侧边栏 + 列表 + 正文」三栏阅读，窄屏（手机）自动切换为底部导航 + 全屏阅读页。

## 功能特性

- **订阅管理**：粘贴 RSS/Atom 地址、站点主页即可添加；站点主页会自动发现 `<link rel="alternate">` 中的订阅源。
- **三栏阅读**：宽屏下左侧订阅、中间列表、右侧正文，点击即切换，保留列表滚动位置。
- **微信公众号文章**：直接粘贴 `mp.weixin.qq.com` 文章链接，自动抽取正文、作者、公众号名称并按统一排版渲染。
- **通用正文抽取**：RSS 只提供摘要时，会自动抓取原文页面并提取正文（针对 `article` / `#js_content` / `#content` 等常见结构）。
- **收藏 + 分类**：任意文章可收藏到自定义分类（可新建、改名、换色、删除），删除分类时内容自动归入「未分类」。
- **阅读体验**：字号调节、深浅色主题、标记已读 / 星标、搜索筛选、相对时间、封面缩略图；正文可拖动选中复制，点击图片可查看并缩放。
- **本地优先**：所有订阅、文章、收藏默认保存在本地（`shared_preferences`），离线可用；可选接入 Supabase，在 Windows / Android / Web 之间同步订阅与阅读进度。
- **多端同步（可选）**：邮箱密码或邮箱验证码登录，同步订阅源、已读 / 星标、收藏与分类、阅读偏好；正文缓存与代理配置只留在本机。
- **代理设置**：设置页可配置 **HTTP / SOCKS5 代理**（桌面端 / Android 抓取走代理，SOCKS5 由内置本地转发器实现）与 **CORS 代理前缀**（Web 端跨域），并支持一键「测试连接」。
- **版本更新**：设置页可手动检查新版本，启动时也会静默检查一次；读取站点上的 `update.json`，发现更新时展示更新说明并跳转下载地址。
- **共享空间**：登录同步账号后可创建空间，按邮箱允许指定账号进入；成员可在空间里分享文章、共同查看，创建者可管理成员。未配置或未登录时不影响离线使用。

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
- **Android**：也可以在微信里选 **在浏览器打开 / 用其他应用打开** → 选择 **AntRSS**，应用会自动抓取正文、打开阅读页并收藏到「未分类」（已收藏过的不会改分类）。
- 微信对非浏览器环境有风控：若出现「环境异常」或需要验证，请先用浏览器打开一次原文，或在应用内改用「用浏览器打开」。
- 抓取失败时会回退显示已有摘要，并在正文上方提示原因。
- 抓取到的正文仅保存在本地，用于个人阅读。

## 版本更新

发版时把更新清单放到站点根目录即可（本仓库的 `web/update.json` 会随 `flutter build web` 一起打进 `build/web`）：

```json
{
  "version": "1.1.0",
  "notes": "1. 新增 …\n2. 修复 …",
  "url": "https://antrss.pages.dev/",
  "android": "https://antrss.pages.dev/download/antrss.apk",
  "windows": "https://antrss.pages.dev/"
}
```

- `version`（必填）：新版本号，比当前版本大就会提示；`notes` 按行展示；`url` 为默认下载地址，`android` / `windows` / `web` 可分别覆盖。
- 设置页「版本更新」可改清单地址：留空时 Web 端读当前站点的 `update.json`，桌面 / Android 读默认的 `https://antrss.pages.dev/update.json`；也可手动「检查更新」或关闭「启动时自动检查更新」。点「稍后」会记住该版本，下一次启动不再重复提示。
- 离线、清单不存在或格式不对时静默失败，不影响离线使用；点「立即更新」用系统浏览器打开下载地址，Android 下载 APK 后手动安装（同签名可直接覆盖安装）。
- Cloudflare Pages 的单文件上限是 25 MiB，而 APK 通常更大：请把安装包放到 GitHub Releases / R2 / 任意对象存储，并把 `android` 字段指向真实地址；`build/web` 里只需要带上 `update.json`。
- 发版流程：改 `pubspec.yaml` 的 `version:` 与 `lib/app_info.dart` 的 `appVersion`（两者必须一致，`flutter test` 会校验），把 `web/update.json` 的 `version` 改成新版本号、填好下载地址，然后重新构建并上传安装包与 `build/web`。

## 多端同步（可选，Supabase）

不配置同步时应用完全离线，行为与之前一致。需要跨设备同步时按下面三步接入：

1. 在 [Supabase](https://supabase.com) 新建项目；
2. 打开 **SQL Editor**，整段执行仓库中的 [`supabase/schema.sql`](supabase/schema.sql)（建表 + RLS + `sync_push` / `sync_pull` 两个 RPC）；
3. 在 **Authentication → Providers → Email** 中启用邮箱登录（密码登录与邮箱验证码都依赖它）。

运行时通过编译期参数注入地址与公钥（Supabase 项目设置里的 Project URL 与 anon / publishable key）：

```bash
flutter run -d windows \
  --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=eyJhbGciOi...

flutter build apk --release \
  --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=eyJhbGciOi...
```

配置完成后，设置页会出现「账号与同步」：支持**邮箱 + 密码**注册 / 登录，也支持**邮箱验证码**登录（注册后若提示需要验证邮箱，可直接用验证码登录）。登录成功后会自动执行一次同步，之后本地改动会在约 4 秒后自动上传，并每 5 分钟拉取一次远端变更。

**同步范围**

| 会同步 | 只存本机 |
| --- | --- |
| 订阅源（标题、地址、站点信息、分组） | 正文缓存 `contentHtml` |
| 已读 / 星标状态（按规范化链接索引） | 抓取时间与错误信息 |
| 收藏（标题、摘要、分类、封面） | 收藏正文缓存 |
| 收藏分类（名称、颜色） | HTTP / SOCKS5 / CORS 代理配置 |
| 阅读偏好（主题、字号、每源上限、打开即读、启动刷新） | 设备与本地临时状态 |

**冲突规则**：按行做 LWW（Last-Write-Wins）。比较 `updatedAt` 毫秒时间戳，大者胜；时间完全相同时比较设备 ID 字典序，保证多端最终收敛到同一结果。服务端在 `sync_push` 中裁决，客户端拉取后只在远端更新时才覆盖本地。

**删除**：删除订阅 / 收藏 / 分类写入墓碑（`deletedAt`）而不是立即消失，以便同步到其他设备；墓碑保留 30 天后由服务端清理（见 `schema.sql` 末尾可选的 `pg_cron` 任务），本地也只在确认上传后才清理。

> 首次在已有数据的设备上登录时，本机现有数据会整体参与一次同步；时间戳较旧的数据不会覆盖其他设备上的新修改。微信文章链接会规范化为仅含 `__biz` / `mid` / `idx` / `sn`，避免同一篇文章因分享参数不同而被当成两篇。

### 共享空间（可选）

共享空间用于和指定的几位同步账号互相分享文章，同样依赖 Supabase。已有项目升级时在 **SQL Editor** 额外执行一次 [`supabase/spaces.sql`](supabase/spaces.sql) 即可（建 `shared_spaces` / `shared_space_members` / `shared_articles` 三张表、RLS 与 `space_invite` 函数）。

使用流程：

1. 登录同步账号后，底部导航（窄屏）或侧边栏（宽屏）进入 **共享空间**，点「新建空间」；
2. 进入空间点「邀请成员」，填写对方的同步账号邮箱（对方需先用该邮箱登录过一次 AntRSS，否则提示尚未注册）；
3. 被邀请的账号进入空间后即可看到共享文章；任意成员在阅读页右上角 **⋯ → 分享到共享空间** 选择空间即可分享；
4. 成员可以退出空间，创建者可以移除成员、删除空间或移除任意分享；成员可移除自己分享的文章。

权限与限制：

| 操作 | 创建者 | 成员 | 其他登录用户 |
| --- | --- | --- | --- |
| 查看空间 / 成员 / 文章 | 可以 | 可以 | 不可见 |
| 邀请 / 移除成员 | 可以 | 不可 | 不可 |
| 分享文章 | 可以 | 可以 | 不可 |
| 移除分享 | 任意一篇 | 仅自己分享的 | 不可 |
| 删除空间 | 可以 | 不可 | 不可 |

- 权限由数据库 RLS 与 `space_invite` 强制校验，客户端只做界面展示；空间与文章保存在云端，不进入本机同步队列，未配置同步服务或未登录时共享空间只显示说明，不影响离线阅读。
- 同一空间里同一链接（微信链接按规范化结果）只保留一条，重复分享会提示「已经在该空间里了」。
- 需要登录邮箱已验证的同步账号；邀请只能添加已注册的同步账号，不能邀请陌生邮箱。

### 邮箱登录与邮件链接

点击注册邮件里的链接后跳到 `http://localhost:3000/?error=access_denied&error_code=otp_expired` 是 Supabase 项目的默认配置与链接时效导致的，与应用无关：

- `http://localhost:3000` 是 Supabase 的默认 **Site URL**。到 **Authentication → URL Configuration** 把 Site URL 改成应用地址（Web 本地调试可填 `http://localhost:8099`，线上填实际域名），并把同一地址加入 **Redirect URLs**（可写 `http://localhost:8099/**`）。Web 端构建会自动把回跳地址设为当前站点，但该地址必须在白名单里，否则仍会回退到 Site URL。
- 邮件链接**只能点击一次**，默认有效期约 **1 小时**；重复点击、旧邮件或邮件安全扫描器提前访问都会得到 `otp_expired`。重新在应用里发一次即可。
- 本应用的「邮箱验证码」使用 **Magic Link** 邮件模板。请到 **Authentication → Email Templates → Magic Link** 的正文中加入 `{{ .Token }}`（6 位数字），否则邮件里只有链接，应用拿不到验证码。
- Windows 桌面与 Android 点击邮件链接只会打开浏览器，不会登录应用；这两个平台请用验证码登录。Web 端在 Site URL 正确时，点击链接会回到站点并自动建立会话。
- 开发阶段最省事：**Authentication → Providers → Email** 关闭 **Confirm email**，注册后即可直接用密码登录。
- Supabase 内置邮件服务有频率限制，正式使用建议配置自有 SMTP。

## 目录结构

```
lib/
├── main.dart                 入口
├── app.dart                  MaterialApp、主题与字体缩放
├── app_info.dart             当前版本号与默认更新清单地址
├── models/models.dart        数据模型（订阅源、文章、收藏、分类、设置）
├── services/
│   ├── network.dart          HTTP 抓取、代理调度、编码探测、错误提示
│   ├── intent_links.dart     接收系统「用其他应用打开」的链接（Android）
│   ├── update_service.dart   版本检查、更新清单解析
│   ├── proxy_spec.dart       代理字符串解析（HTTP / SOCKS5 / 认证）
│   ├── http_client_io.dart   桌面端客户端（findProxy / SOCKS5 转发器）
│   ├── http_client_stub.dart Web 端客户端（条件导入）
│   ├── socks5_bridge.dart    本地 HTTP→SOCKS5 转发器（SOCKS5 握手）
│   ├── feed_parser.dart      RSS 2.0 / Atom / RDF 解析、订阅发现、时间解析
│   ├── article_extractor.dart 通用网页与微信文章正文抽取
│   ├── store.dart            全局状态、持久化、业务逻辑（ChangeNotifier）
│   ├── sync/                 多端同步
│   │   ├── sync_models.dart      同步行、LWW 规则、设置子集
│   │   ├── sync_backend.dart     后端接口（便于替换 / 测试）
│   │   ├── supabase_backend.dart Supabase Auth 与 RPC 实现
│   │   ├── sync_engine.dart      上传 + 增量拉取流程
│   │   └── sync_controller.dart  登录状态、自动同步、界面数据源
│   └── spaces/               共享空间（依赖同步账号）
│       ├── space_models.dart         空间、成员、分享文章
│       ├── spaces_backend.dart       后端接口
│       ├── supabase_spaces_backend.dart Supabase 表 / RPC 实现
│       └── spaces_controller.dart    状态与业务逻辑
├── theme/app_theme.dart      Material 3 明暗主题
├── utils/
│   ├── utils.dart            URL 处理、时间格式化等工具
│   └── version.dart          版本号比较
└── ui/
    ├── home_shell.dart       响应式主框架（侧边栏 / 底部导航）
    ├── articles_pane.dart    文章列表（搜索、筛选、批量已读）
    ├── reader_view.dart      阅读器（正文、字号、收藏、星标）
    ├── feeds_view.dart       订阅源管理
    ├── spaces_view.dart      共享空间（列表、详情、成员与分享）
    ├── space_share.dart      选择空间并分享当前文章
    ├── bookmarks_view.dart   收藏与分类
    ├── settings_view.dart    设置
    ├── sync_settings_card.dart 账号与同步卡片
    ├── update_dialog.dart    发现新版本提示
    ├── dialogs.dart          添加订阅、分类选择、确认等对话框
    └── widgets/              通用组件（列表项、头像、空状态等）
```

`supabase/schema.sql` 为可选同步后端的建表脚本。

## 技术栈

| 用途 | 依赖 |
| --- | --- |
| 网络请求 | `http` |
| RSS / Atom 解析 | `xml` |
| HTML 解析与正文抽取 | `html` |
| 正文渲染 | `flutter_widget_from_html_core` |
| 本地存储 | `shared_preferences` |
| 多端同步（可选） | `supabase_flutter`（Auth + Postgres RPC） |
| 外部浏览器打开 | `url_launcher` |

## 已知限制

- 需要登录 / 反爬严格的站点可能无法抓取正文，此时会回退到 RSS 摘要或提示用浏览器打开。
- 微信文章的图片经过防盗链处理，部分图片可能无法在应用内显示。
- 暂无后台定时刷新；云同步需自行部署 Supabase 项目（未配置时完全离线），且只同步阅读进度与收藏元数据，不同步正文。
