/// 应用元信息：版本号与默认更新清单地址。
library;

/// 当前版本，与 `pubspec.yaml` 的 `version:`（`+` 之前的部分）保持一致。
/// 发版时两处要一起改，`test/update_test.dart` 会校验它们是否相等。
const String appVersion = '1.1.0';

/// 桌面端与 Android 的默认更新清单地址（Web 端留空时改用当前站点的
/// `update.json`）。可在设置页改成自己的地址。
const String defaultUpdateManifestUrl = 'https://antrss.pages.dev/update.json';
