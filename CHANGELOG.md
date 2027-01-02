# Changelog

## v0.1.0-alpha.3 — Personal ledger workflow
- Search and filter dated transactions, group by day, open category-specific records.
- Monthly calendar with daily income/expense, selected-day backfill and monthly totals.
- Monthly overall and per-category budgets, progress and overspending indicators.
- Dated transaction trends and category distribution, quick category chips and recent notes.
- SQLite v1 → v2 budget migration; portable workbook format v2 still imports v1.
- Debug test build only. Recurring transactions, notification reminders and app locking are planned.

## v0.1.0-alpha.2 — Android build compatibility
- Replace the incompatible Android file picker with Flutter's maintained file_selector plugin for Excel import, and pin the CI Flutter version to the known test toolchain.
- Publish an explicitly marked debug-signed Android test APK and checksums only after CI passes. Production signing remains a separate step.

## v0.1.0-alpha.1 — Development baseline
- Offline income/expense CRUD and period/category statistics.
- Excel export/import with confirmed full restore, optional manually triggered private R2 backup.
- Browser QA preview uses only mock data and the same Flutter UI.
- Private GitHub release update protocol and Android installer handoff.
- CI for static analysis, unit tests, worker tests, browser build and Android APK.
- Source baseline: Flutter/Android build and actual device update still require CI/device verification.

## 0.1.1+4
- 步齐记账 / bookee；DDD 分层，轻量配色与主题。
- 分类自定义、图标编辑、数据迁移、四列网格；XLSX v3。
- 无 Worker 的公开发布源更新；仅 SHA-256 APK 校验、永久 Android 签名。
- 云备份独立配置，支持 Cloudflare 与系统云文件提供程序。

## 0.1.2+5
- Android manifest 的应用与启动 activity 标签统一为「步齐记账」，CI 检查 APK 的实际标签。
- 概览增加年结余、年收支与月/年账单多行表格；保留趋势、占比与分类统计，有日期的明细与未分月历史汇总分开统计。
- 记一笔先选择分类和日期；默认显示今天，选定后使用自定义分角数字键盘，支持加减、清空、退格；备注仍用系统输入法。
- 配置云入口去掉服务商后缀，发布页链接指向当前可用的私有 Release 列表。

## 0.1.3+6
- 清理旧名称，统一 Android、Web 预览及项目文档为步齐记账 / bookee；保留原应用 ID 和数据库路径。
- 检查更新包含预发布版本，无公开更新清单时可以打开私有发布页，仍校验版本和 APK 签名。

## 0.1.4+7
- 项目与单一公开仓库统一命名 bookee；Android 应用 ID、数据库路径保持兼容。
- 更新直接读取同仓库 Release，支持预发布；移除发布页入口及自动跳转，应用内下载后进入系统安装确认。
- CI 使用仓库内置令牌发布，不需要跨仓库发布令牌；保留永久签名验证。
- 调试构建只保留 Actions 工件，不再创建测试标签或 Release；正式发行仅上传 APK、SHA256SUMS、update.json。
- 发布名称仅显示版本号；自动保留最近三个版本 tag 和对应发行资产。

## 0.1.5+8
- 概览：日、月、年账单独立筛选；年度结余仅年账单显示，空月或空年不生成账单行。
- 日账单整合收支日历，移除独立日历导航与重复日明细。
- 周统计默认本周，上一周显示上周，其余保持日期区间。
- 分类管理支持长按排序与编辑弹窗内删除，紧凑自适应下拉菜单。
- 数据库与 XLSX 数据结构保持兼容。

## 0.1.6+9
- 底部预算导航改名为其他，保留月度收支、总预算与分类预算，增加资产摘要卡片。
- 手动更新资产和负债总额，以整数分保存；净资产自动计算，不改变任何账单或预算。
- 资产存入现有 SQLite preferences，XLSX v4 增加独立 Assets 工作表并兼容 v1–v3；旧备份恢复保留已有资产。
- 兼容新版 Android apksigner 按签名方案输出的证书摘要，保持原永久证书校验。

## 0.1.7+10
- 移除四个主标签页的顶部标题栏与概览右上角回到今天按钮，保留系统状态栏。
- 年度结余卡片独立选择有数据年份或当前年，年度表格仍完整显示各年真实账单。
- 其他页取消重复收支摘要，总预算突出剩余或超支差额。
- 分类下拉菜单限高并内部滚动，短菜单按内容收缩。
- 浅色以白色、深色以黑色为主，主题色用于交互和关键金额。
- 不改变数据契约、数据库或备份格式。

## 0.1.8+11
- 其他页集中总预算和分类预算，资产独立置于下方，删除重复回到本月按钮。
- 年度结余卡片移除边框，年份用左右三角切换。
- 分类长按拖动实时预览排序并自动让位，松手才持久化；拖出区域取消。
- 明细页默认当月，顶部月份切换与收支数字、紧凑筛选及搜索、按日和星期分组与平面账单行；轻点编辑、长按更多操作。
- 保留 bookee 原有视觉主题、数据契约、备份及 Android 应用身份。

## 0.1.9+12
- 明细位于主导航最左边并默认打开；移除时期筛选，保留月份选择及概览精确钻取。
- 明细和新增分类预算均使用记一笔风格的四列图标网格；概览趋势/占比切换无边框。
- 其他页预算、资产统一卡片；预算内部独立切换月/年及时间。
- 年预算独立保存；SQLite v4 新增 annual_budgets，XLSX v5 新增 AnnualBudgets；旧备份保留本机年预算。原交易、月预算、资产和备份字段不变。

## 0.1.10+13
- 增加 iOS 原生 Flutter 构建与 SideStore 免费签名 IPA、软件源；Android APK 签名及更新独立。
- iOS 使用文件选择器 UTI、系统分享导出和云盘手动备份；下载 IPA 后校验 SHA-256 并交由 SideStore 安装。
- iOS 续签与更新入口含快捷指令配置与失败处理；不会假装直接读取或刷新签名。
- 账单、月/年预算、资产和 XLSX v5 数据格式不变。

## 0.1.11+14
- 记一笔、选择分类、数字键盘、备注输入、成功保存分别使用原创短促本地音效。
- 完成音效仅在账单写入成功后播放，删除“已保存到本机”提示。保存失败仍提示，不播放成功音效。
- 备份页外观增加记账音效开关，默认开启；不修改账本数据格式。
- 重新设计青绿主题账本图标，统一 Android 自适应图标、iOS 图标、Web 预览和 SideStore。

## 0.1.12+15
- Android 更新清单改名为 android-update.json；本版额外提供旧名兼容副本，后续版本不再重复。
- 提高记账音效音量，编辑金额首次按数字或小数点覆盖旧金额，删除明细不再二次确认。
- 纯青绿色底、极简白色货币线条应用图标。

## 0.1.13+16
- 记一笔开场音优先预加载，不再因 450ms 初始化延迟而漏播；失败时重试并使用系统点击声兜底。
- 应用图标将 ¥ 顶部改为对称羊角，删除底部独立横线。

## 0.1.14+17
- 使用确认的玻璃账本 ¥ 新图标。
- 页面统一轻量水波玻璃设计：支出收入卡、预算、资产、分类、键盘、导航与弹窗。浅色保留白底，深色保留黑底。数据与操作流程不变。

## 0.1.15+18
- 本地每日提醒、隐藏汇总金额、浅色玻璃主题优化。
- 多账本、标签与周期记账；SQLite v5 与 XLSX v6 向后兼容。

## 0.1.16+19
- 新建账本支持五类预设分类模板和自定义账本。
- 常用标签池最多 20 个，按使用频率与最近使用排序，淘汰不影响历史记录。
- 检查更新后在应用私有目录缓存已校验安装包，可稍后安装及清理；保留 Android 签名校验。
- 文件迁移入口统一为导出数据、导入数据。

## 0.1.17+20
- 云备份支持独立启用三种服务商，显示启用状态、配置及最近备份记录。
- Android 将 Google Drive / OneDrive 的 XLSX 直接交给对应云盘应用，不再用普通本机保存冒充云端上传。云盘账号授权及上传结果由云盘确认；恢复限制文档来源。
- 云端恢复和文件迁移采用有大小限制的读取；Cloudflare 请求禁止重定向，兼容新版 Android 更新清单。

## 0.1.18+21
- 中文名统一改为小书记账，保留 Android/iOS 应用标识、签名和数据库路径。
- 双主题使用中性银灰/石墨玻璃、连续背景、柔和渐变边缘，不再使用青绿主题色。
- 新增记账保存成功后的短促纸片动画，尊重系统减少动态效果设置；编辑和失败保存不触发。
- 新版灰银账本图标采用独立启动资源名，CI 检查 APK 实际像素和应用名称。

## 0.1.19+22
- 备份导航改名设置；每个空白账本可选择基础货币，已有金额避免重新标币。
- 记账键盘加入实时参考汇率换算，支持常见法币及 USDT/USDC，显示报价来源和获取时间。
- 新增含外币账本的 XLSX v7 货币字段，保留旧人民币备份及整数金额兼容。

## v0.1.20
- Fixed source-currency selection with an explicit scrollable list, including USDT/USDC; changing source clears the previous quote.
- Regular frosted-glass navigation, panels and overlays; white labels and high-contrast edges on charcoal floating menus, adaptive text on page surfaces.
- Restored the exact approved v0.1.17 launcher artwork and invalidated launcher resource cache with new Android resource names.
- No ledger schema or data changes.

## v0.1.21
- Inline currency keypad: choose foreign currency before entering an amount; same screen constantly displays the converted base amount using one fetched quote per currency; refresh manually and save only valid converted amounts.
- Brighter blue/ice frosted theme and recolored original icon, preserving the exact original silhouette and app identity.
- Stronger confetti burst after the editor has fully exited and a successful database save; visible static celebration in reduced-motion mode.
- No changes to persisted ledger fields or backup schema.

## v0.1.22

- 浅色主题改为纯白底，深色主题改为纯黑底，启动图标采用浅蓝色底并保留玻璃 ¥ 图案。
- 「记一笔」换算默认使用美元，币种下拉列表可滚动，切换时保留备注、标签、分类和日期的位置。保存成功后两侧飞入彩纸，完成音效仅在写入成功后播放。修复冷启动首次记账时音效可能漏播的问题。
- Cloudflare 私有云备份可新建或更新选中的备份，仍可读取旧备份。更新功能需使用新版 Worker。Google Drive 和 OneDrive 仍由各自应用管理文件。
- 资产支持手动余额以及 BTC、SPY、QQQ 的小数持仓，按账本基础货币估值并显示报价时间。刷新失败时保留上次估值。BTC 使用分钟参考价。SPY 和 QQQ 的自动报价通常延迟 15–20 分钟，可选用自备的免费 EODHD 个人密钥，也可免密钥手动录入带日期的参考价。
- 含持仓的备份采用 XLSX v8，仍可导入 v1–v7。SQLite 表结构保持兼容。
- Android 提供永久签名 APK。iOS 提供设备 IPA，由 SideStore 在本机签名。

## v0.1.23

- 应用更名为「小书账本」。启动图标保留原有字形，改用主题蓝与纯白底。Android 和 iOS 的应用标识保持原样。
- 冷启动直达底部「记账」标签。换算、备注、标签和音效都在同一页使用。成功保存后彩纸只在记账页播放，切走即停止。
- 「其他」→「记资产」统一录入手动资产、负债和 BTC、SPY、QQQ 持仓。现金、银行存款等项目可调整手动资产合计，市场持仓按代码独立估值。已有账本和备份继续兼容。
- SPY 和 QQQ 的自动报价通常延迟 15–20 分钟，可选用自备的免费 EODHD 个人密钥，也可免密钥录入带日期的参考价。刷新失败时保留上次可用估值。
- Cloudflare 的「备份」入口可更新已显示的最近快照，也可另选备份或明确新建。更新功能依赖支持备份列表的新版 Worker。Google Drive 和 OneDrive 由云盘管理已有文件的替换。
- Android 提供永久签名 APK。iOS 提供设备 IPA，通过 SideStore 在本机签名。

## v0.1.24

- 左右横滑可切换相邻底部标签，原有列表滚动和底部点按仍可使用。「记账」金额左侧的黑色三角可收起或重新打开键盘。换算默认 USD，原币种固定在数字键上方，点开后可滚动选择，每次可见至少三行。
- 「记资产」直接打开项目选择。「流动资金」「银行存款」「房产」「其他资产」和「其他负债」可独立记账。USDT 作为新持仓，按录入数量估值。旧版合并余额和负债分别保留为「其他资产」和「其他负债」。资产摘要按项目计数，缺报价显示估值不可用。XLSX v9 保存分项，仍支持导入旧备份。
- 「MDP」可在免费的 CM（分钟参考价）和 CB（最近成交价）间选择 BTC、USDT 的报价来源，两者无需密钥。SPY、QQQ 可用个人 EODHD 免费密钥，每日 20 次，有相应权限时可取约 15–20 分钟延迟报价，权限有限时尝试收盘价。保留手动参考价。「更新」统一刷新持仓并显示报价时间，失败时保留上次有效值。
- Cloudflare 连接需使用支持列表和写入回执的 Worker。收到可验证的回执后，应用保存备份编号及确认状态，再从「备份」选择「更新最近备份」或「更新上次备份」可覆盖同一编号。「新建备份」仍单独提供。旧版 Worker 可从「恢复旧版最新备份」恢复，需升级后才能更新指定备份。Google Drive 和 OneDrive 交接后请在相应云盘核对上传结果，已有文件也由云盘替换。
- Android 提供永久签名 APK，可覆盖同签名旧版本。iOS 提供设备 IPA，由 SideStore 在本机签名。

## v0.1.25

- 「记账」音效跟随媒体音量。铃声静音时，只要媒体音量可听且系统允许播放，仍可听到音效。关闭「设置」中的记账音效或将媒体音量调至零即可静音。iOS 可与其他应用混播，Android 音量键调节媒体音量。首次交互与保存成功后的音效时机保持一致。
- 「其他」→「记资产」新增 NVIDIA（NVDA）、Tesla（TSLA）和 SpaceX（SPCX），各有独立图标，支持小数持仓和按账本基础货币估值。SPCX 对应 SpaceX 在 Nasdaq 上市的 A 类普通股。
- 「MDP」统一配置个人 EODHD 密钥。延迟行情和收盘价取决于套餐权限及数据可用性。报价失败时保留上次有效估值，也可手动录入带日期的 USD 参考价。
- 含新增美股持仓时导出 XLSX v10，仍可恢复 v1–v9 备份。SQLite 表结构和原有金额单位保持一致。
- Android 提供永久签名 APK，可覆盖同签名旧版本。iOS 提供设备 IPA，由 SideStore 在本机签名。

## v0.1.26

- 「设置」新增「反馈」入口：草稿保存在设备本机 SQLite，仅在点击「发送」时联网，通过 Bookee 独立反馈服务免登录公开发布到 GitHub 小书账本反馈 #7；发送失败或结果未确认时保留原草稿与操作编号以防重复提交。
- 「账本管理」集中至「设置」页；固定「明细」的收支摘要与筛选区以及「概览」的周期选择栏，方便长列表浏览与筛选。
- 精简 Google Drive 与 OneDrive 云备份交接说明，移除重复提示，保留上传确认、待确认状态、恢复入口及真实错误提示。
- SQLite 表结构（v5）、整数分金额单位与 XLSX 备份格式保持向后兼容，反馈草稿沿用现有 `preferences` 表。
- Android 提供永久签名 APK，可覆盖同签名旧版本。iOS 提供设备 IPA，由 SideStore 在本机签名。

## v0.1.27

- 资产汇总改为两行两列，持仓列表集中展示数量与估值。MDP 行情来源设置可跨账本保留，EODHD 密钥可在设置中清除，刷新失败时保留上次有效报价。
- 概览的趋势和分类统计随日、月、年账单切换。日趋势按小时汇总已记录的账单时间，明细同时显示对应整点。
- 底栏高亮覆盖图标和文字，横滑时随页面移动。
- SQLite v6 新增可选账单时间，旧账单保留原始数据。XLSX v11 可备份账单时间和非敏感 MDP 设置，仍可恢复旧版备份。EODHD 密钥保存在设备安全存储中。
- Android 提供永久签名 APK，可覆盖同签名旧版本。iOS 提供设备 IPA，由 SideStore 在本机签名。
