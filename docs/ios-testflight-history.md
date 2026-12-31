# 影见 iOS · TestFlight 发版记录

## 0.1（Build 35）

- 2026-12-31 已上传 TestFlight（内部测试，来自 `main`）。
- 观影统计区分年份菜单筛选与内容下钻：点进某一年份（查看该年、最忙年份、历年账单）走原生导航压栈，侧滑或返回直接退回「全部年份」原位置。

## 0.1（Build 34）

- 2026-12-31 已上传 TestFlight（内部测试，来自 `feature/native-stats` 分支）。
- 优化两张趋势图扫查期间的动画与防闪烁：扫查中禁用重影动画和数字翻滚，逐帧贴手跟随，轻点与松手保持柔和过渡；切换「场次 / 花费」自动重置选中态。

## 0.1（Build 33）

- 2026-12-31 已上传 TestFlight（内部测试，来自 `feature/native-stats` 分支）。
- 优化「年度观影节律」与「历年月份偏好」图表的扫查体验：长按满 0.22 秒轻震锁定外层滚动并支持连续左右扫查，松手自动退出高亮。
- 轻点柱条/节点保持锁定选中（便于点击「查看该年 / 看月历」），并在读数栏右侧提供 `×` 一键退出按钮；同时补齐「历年月份偏好」的虚线标尺与边缘坐标容错。

## 0.1（Build 32）

- 2026-12-31 已上传 TestFlight（内部测试，来自 `feature/native-stats` 分支）。
- 修复观影统计年份菜单与标题显示千位逗号分隔符的问题。
- 趋势页图表改用原生 UIKit 手势层，修复在图表上无法上下滚动页面的问题，同时恢复在「趋势」页中间位置全屏右滑返回。

## 0.1（Build 31）

- 2026-12-31 已上传 TestFlight（内部测试，来自 `feature/native-stats` 分支）。
- 重构观影统计页为原生三段工作台（趋势 / 偏好 / 账单与日历），支持左右滑动切换标签与年鉴式刊头摘要。
- 新增趋势图点按与长按扫查、多色制式分段比例条（带制式品牌标及场次弹窗）、NO.1 影院渐变卡、二刷横向海报架、主币种票价区间三联条以及原生 7 列真实月历。

## 0.1（Build 30）

- 2026-12-31 已上传 TestFlight。
- [Build 29 至 Build 30 的 App Store 更新说明](ios-0.1-30-appstore-zh-Hans.txt)。
- [修复在 Mac 上运行 iOS 版时打开设置会崩溃的问题](https://github.com/Cinema-Journal-App/cinema-journal-swiftui/commit/1f1abea)。

## 0.1（Build 29）

- 2026-12-30 TestFlight 测试版。
- [Build 28 至 Build 29 的更新记录](ios-0.1-29-testflight-zh-Hans.txt)涵盖影院跨城市排序、同名分店的统计与整理、导入判重和识票纠错。
- 对应代码为 [1bc6953](https://github.com/Cinema-Journal-App/cinema-journal-swiftui/commit/1bc6953)。

## 0.1（Build 28）

- 2026-12-30 已上传 TestFlight。
- [修复跨年预售票的年份识别](https://github.com/Cinema-Journal-App/cinema-journal-swiftui/commit/10980321d4c821a95747aab0779be08ce54655ac)。年底扫到只写「1 月 1 日」的票时，会填入次年并提示核对。票面写明年份时沿用原值。

## 0.1（Build 27）

- 2026-12-27 已提交 TestFlight。
- 上一次确认公开发布的版本为 Build 23。
- [Build 23 至 Build 27 的更新记录](ios-0.1-27-testflight-zh-Hans.txt)涵盖本机识票、顶栏和海报转场、高刷新率、横滑黑条、编辑后分享与横屏统计。
- 对应代码为 [11cec4e](https://github.com/Cinema-Journal-App/cinema-journal-swiftui/commit/11cec4e90629c2a62a8cf8d905bd89dbd4e392b3)。
