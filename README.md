<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/AppIcon-Dark.png">
    <img src="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/AppIcon.png" width="76" alt="影见">
  </picture>
</p>
<h1 align="center">影见 · Cinema Journal for iOS</h1>
<p align="center"><em>A personal cinema journal for iPhone and iPad, built with SwiftUI.</em></p>
<p align="center">
  <a href="https://beetya.ng/cinemajournal">官网</a> ·
  <a href="https://github.com/Cinema-Journal-App">全平台</a> ·
  <a href="docs/ios-testflight-history.md">发版记录</a> ·
  <a href="docs/sync-protocol.md">同步协议</a> ·
  <a href="https://beetya.ng/movie/">网页版</a> ·
  <a href="https://beetya.ng/movie/privacy">隐私政策</a>
</p>

在海报墙上点开一部电影，翻到那场的票根，看看当时坐在哪一排。影见按场次保存记录，同一部电影重看几次，就有几张不同的票。

<p align="center">
  <img src="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/ios-scan.webp" width="29%" alt="对照原票核对识别结果，影见提示这是第 2 次看《雾港来信》">
  &nbsp;
  <img src="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/ios-detail.webp" width="29%" alt="上海场《雾港来信》的渡船海报、6 排 9 座和散场随笔">
  &nbsp;
  <img src="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/ios-wall.webp" width="29%" alt="按年份排列的海报墙，收录《银河漫游》《雾港来信》和《夏日终曲》">
</p>
<p align="center"><sub>核对原票　 /　 场次详情　 /　 海报墙</sub></p>

## 用影见记录一场电影

- **收票**　拍照、选图、粘贴票根，或从系统分享菜单选择「影见识票」。本机识别后可以逐项核对，原图可留在设备上。
- **自定义栏（0.2）**　在新增或编辑记录时，点「添加自定义栏」填写栏名和内容，也可以点常用栏名直接填写。同行人、票类等信息可在详情中查看，支持搜索。分享票根时默认隐藏，点「显示自定义栏」逐项选择。
- **查找**　按片名、城市、影院和制式筛选，沿时间轴回到某个月。点「座城市」查看地图，为同名分店手动校正位置。
- **整理影院**　点「家影院」查看跨城市排行。不同城市的同名影院分别统计，改名和合并只处理当前城市。要把记录移到另一座城市，请在影院详情中选择「设置城市」。
- **制式与院线**　影厅与 2D、3D 标签分别显示。31 枚院线标志和 18 枚制式标志中，杜比和万达会按观影日期显示当时的版本。
- **回看**　横向翻看相邻场次，在宽屏上打开轮播或放映。按年份查看观影日历、多币种花费和重看排行，导出票根与年度报告。

## 在 iPhone 或 iPad 上运行

需要 macOS、Xcode 26 或更新版本、[XcodeGen](https://github.com/yonaskolb/XcodeGen) 和 iOS 17 以上的运行环境。Swift 包和应用源码都在本仓库。

```sh
git clone https://github.com/Cinema-Journal-App/cinema-journal-swiftui.git
cd cinema-journal-swiftui
xcodegen generate
open YingJian.xcodeproj
```

选择 `YingJian` 和 iPhone 或 iPad 模拟器运行。工程配置以 [project.yml](project.yml) 为准，修改后重新生成项目。真机构建需要为主应用和分享扩展设置自己的开发团队、Bundle ID 和一致的 App Group。仓库中的 App Group 为 `group.app.yingjian`。

只运行 [MovieTrackerCore](Sources/MovieTrackerCore) 的[测试](Tests/MovieTrackerCoreTests)时，在 macOS 14 或更新版本上执行以下命令即可。

```sh
swift test --no-parallel
```

## 工程导航

| 入口 | 负责内容 |
| --- | --- |
| [YingJian/Views](YingJian/Views) · [Design](YingJian/Design) | 首页、搜索、场次详情、票根转场和年度统计 |
| [YingJian/Store](YingJian/Store) | 本机片库、服务凭据、票根照片与同步调度 |
| [YingJianShare](YingJianShare) | 从其他应用接收票根图片 |
| [MovieTrackerCore](Sources/MovieTrackerCore) | Swift 数据模型、规则、识票、导入导出和加密同步 |
| [界面资源](YingJian/Assets.xcassets) | 应用图标、制式与院线标志 |

## 备份与多端同步

使用 JSON 或 CSV 迁移纯记录，使用 `yingjian-backup` 恢复海报匹配、影院校正、删除标记和偏好设置。**完整备份可能包含明文 TMDB 和 OMDb 密钥**，请妥善保管。云端识票密钥、同步凭据和本机票根原图不进入完整备份。

WebDAV 同步使用加密快照。含自定义栏的快照和完整备份使用 schema 6，多端使用时请先将所有设备升级至支持自定义栏的版本。无自定义栏时沿用 schema 3–5。影片服务密钥同步默认关闭。关闭后网盘会保留既有密钥。要同步删除，请在开关开启时清空相应字段并完成同步。并发合并和条件写入详见[同步协议](docs/sync-protocol.md)。

[Web](https://github.com/Cinema-Journal-App/cinema-journal-web) 和本项目分别维护 TypeScript 与 Swift 实现。[Android](https://github.com/Cinema-Journal-App/cinema-journal-android) 与 [HarmonyOS NEXT](https://github.com/Cinema-Journal-App/cinema-journal-arkui) 使用 [Rust 共享核心](https://github.com/Cinema-Journal-App/cinema-journal-core)，通过[互通测试](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/interop.md)验证各端读写一致。

## 素材与许可

影见图标、院线与制式标志、影片海报和服务商商标归各自权利人所有。详见[素材与许可说明](https://github.com/Cinema-Journal-App/.github/blob/main/ASSETS.md)。

本仓库未附通用代码许可证。第三方依赖遵循各自的许可。
