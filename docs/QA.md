# 每版验收（无需先安装 APK）

## A. 同一套 Flutter UI：桌面浏览器
在 Windows/macOS/Linux 安装 Flutter 后，在项目根目录运行：
```bash
python tools/prepare_platforms.py
flutter pub get
flutter run -d chrome
```
浏览器会打开 Flutter 应用，使用模拟年度数据和内存存储，修改代码后可热重载。打开开发者工具，使用 390×844 或任意 Android 手机尺寸。刷新即重置模拟数据，不会读取你的真实账本。
如果不想安装 Flutter，GitHub Actions 的 Verify and build 完成后下载 browser-preview 工件，解压，进入包含 index.html 的目录，运行：
```bash
python -m http.server 8080
```
打开 http://localhost:8080/。也可以直接运行解压后的 `python 打开预览.py`，脚本会自动启动仅本机可访问的 Web 服务器并打开浏览器。不要将真实账本部署在公开测试网页。
此 Web 构建与 Android 共用 UI/统计/Excel 逻辑，实际 SQlite、安卓安装器、权限和原生分享要用 B 验证。

### 实时主题预览

使用 Flutter（与 CI 相同的版本）和已安装 Pillow 的 Python 3。在项目根目录运行：

```bash
python3 tools/preview_theme.py
```

打开 `http://127.0.0.1:8765/`。首次启动会生成 Flutter Web 平台文件，端口占用时可加 `--port 8766`。
页面并排运行两份真实 Bookee 界面，分别用浅色和深色启动，各自使用独立的内存模拟账本。可操作明细、概览和记账页面。
在「浅色背景」「深色背景」「图标背景」中输入六位色值即可即时更新。例如试用 `#F5F8FF`、`#101820`、`#EAF4FF`，然后输入默认的 `#FFFFFF`、`#000000`、`#FFFFFF`。
图标预览直接使用启动器的透明前景。刷新会恢复默认配色与模拟账本。

用「紧凑 · 360×640」和「常规 · 420×740」切换预览尺寸。页面默认进入「记账」，横滑可跟手切到相邻标签，底栏高亮完整包裹当前按钮的图标与文字并随滑动实时移动。点分类后可用金额左侧的黑色三角收起数字键盘，重新点三角或分类打开。开启换算后，原币种行固定在数字键上方，默认 USD。点原币种可在至少三行高的弹层中滚动选择。成功保存后的彩纸只显示在记账标签。换算使用公开汇率，断网时可通过刷新按钮重试。

- 「设置」→「云备份 · 模拟数据」→「备份」→「新建备份」。修改模拟账本，再从「备份」选「更新最近备份」或「更新上次备份」，核对日期和尾号。更新后通过「恢复备份」检查原快照。预览刷新会重置内存备份。真机的私有 Cloudflare 连接需要支持列表及写入回执的 Worker。Google Drive 和 OneDrive 的实际保存及替换由各自云盘核对。
- 冷启动音效可在刷新后直接选分类、输入金额、添加备注并保存。首次交互恢复浏览器音频上下文，保存完成后才触发完成音。浏览器的音频策略仍生效。[浏览器音频播放规则](https://developer.mozilla.org/en-US/docs/Web/API/Web_Audio_API/Best_practices)
- 「其他」→「记资产」直接选择项目。资产汇总按两行两列（项目数量 / 净资产，资产 / 负债）对称排布；持仓列表仅显示数量与估值。流动资金、银行存款、房产、其他资产和其他负债各有独立金额；USDT、BTC、SPY 和 QQQ 按用户输入的数量及单价估值。通过「MDP」管理行情来源与 EODHD 密钥状态（配置后可点红底白字「清除密钥」），点「更新」刷新可用报价并在提示条反馈结果；刷新失败保留先前报价，没有估值的项目显示「估值不可用」。预览使用模拟报价。
- 在资产选择面板向下滚动可选 NVDA、TSLA 和 SPCX。输入小数数量，点「更新 … 报价」验证估值，或手动录入带日期的 USD 参考价，再点「保存」写入（编辑已有持仓时底部单行排布「删除持仓」「取消」「保存」）。含新持仓或 MDP/整点时间数据的 XLSX v10/v11 可在当前版本恢复。

采用试选配色时，在 `lib/presentation/glass_theme.dart` 的 `bookeeTheme` 中更新 `appBackground` 的默认颜色，在 `tools/brand_icon.py` 中更新 `BACKGROUND`，然后运行 `python3 tools/brand_icon.py`。
脚本会更新 iOS 和 SideStore 使用的 `branding/bookee-icon.png`，并刷新已生成的 Android 及 Web 图标。重新启动主题预览会载入新的默认配色。继续修改界面组件时，使用上面的 `flutter run -d chrome` 热重载流程。

评估的 OpenUI 项目是 W&B 的 `wandb/openui`，其 GitHub 仓库尚未归档。它适合由模型生成 HTML 和 React 等 Web 原型，本地运行需要 Docker 或 Python/uv（源码固定到 Python 3.12），以及云模型配置或本地模型（例如 Ollama）。本项目的预览直接运行 Flutter，无需模型或 API 密钥。[OpenUI 项目说明](https://github.com/wandb/openui)

## B. Android Studio Emulator（不使用真机）
创建一台 API 35+ Android 虚拟设备：
```bash
flutter devices
flutter run -d <emulator-id>
```
这里验证实际 SQLite、重启后数据保存、飞行模式、导入导出、APK 覆盖升级、系统授权弹窗；模拟器和手机仍存在厂商差异。应使用测试账本，不上传真实记录。

真机音效检查时，开启「设置 → 记账音效」，先把手机设为铃声静音并保留媒体音量，冷启动后选择分类并保存一笔模拟记账。首开和保存成功应有音效，媒体音量为零或应用音效关闭时应无声。Android 音量键应调媒体音量。iOS 前台音效应能与其他应用音频混播。浏览器预览可检查音效开关和首手势，不能模拟实体静音开关。[Android 媒体音量](https://developer.android.com/media/platform/output) · [iOS Playback](https://developer.apple.com/documentation/AVFAudio/AVAudioSession/Category-swift.struct/playback)

## C. 每版自动化
- flutter analyze --no-fatal-infos
- flutter test（金额、周期统计、Excel 往返、更新清单、基础记账 UI）
- node --test cloud/worker.test.js（备份与更新代理）
- GitHub Actions 构建 Web + Android APK；有永久签名密钥的 tag 才能发布正式覆盖更新。
- 每个版本提供 commit SHA、tag、测试结果、未验证项目、新增/删除功能、风险说明。

### 行情来源

- CM 提供 BTC 和 USDT 的 USD 分钟参考价。社区 API 无需密钥，通用限制为每 IP 每 6 秒 10 次。参考价适用于估值，界面保留报价时间。[Coin Metrics 社区说明](https://github.com/coinmetrics/product-docs/blob/master/docs/packages/coin-metrics-community-data.md) · [API 限额](https://github.com/coinmetrics/product-docs/blob/master/docs/access-our-data/api/README.md)
- CB 使用 Coinbase Exchange 公开产品 ticker 的最近一笔 USD 成交。BTC-USD 与 USDT-USD 支持无密钥查询。公开 REST 限制为每 IP 每秒 10 次，并允许小幅突发。[产品 ticker](https://docs.cdp.coinbase.com/api-reference/exchange-api/rest-api/products/get-product-ticker) · [REST 限额](https://docs.cdp.coinbase.com/exchange/introduction/rate-limits-overview)
- EODHD 支持 SPY、QQQ、NVDA、TSLA 和 SPCX。需使用自己的个人密钥，免费计划每天 20 次，支持可用收盘价。有延迟行情权限时可取约 15–20 分钟延迟的报价。MDP 密钥只存本机安全存储。SPCX 对应 SpaceX 直接上市的 A 类普通股。预览使用模拟行情。[计划](https://eodhd.com/help/plans) · [延迟报价](https://eodhd.com/financial-apis/live-ohlcv-stocks-api) · [收盘价](https://eodhd.com/financial-apis/api-for-historical-data-and-volumes) · [SpaceX 上市信息](https://ir.spacex.com/faqs-and-contact/) · [EODHD NVDA.US](https://eodhd.com/financial-summary/NVDA.US) · [EODHD TSLA.US](https://eodhd.com/financial-summary/TSLA.US) · [EODHD SPCX.US](https://eodhd.com/financial-summary/SPCX.US)

## 验收清单
| 功能 | 操作 | 预期 |
|---|---|---|
| 概览联动与分时趋势 | 切换日账单/月账单/年账单及上一/下一周期 | 无额外周/月/年下拉，顶部账单直接联动趋势与分类统计；日账单展示 24 小时整点分时趋势；历史总额只出现在相应年度，无时间历史记录不编造小时 |
| 支出/收入 | 新增两笔 | 对应类型金额增加 |
| 小数金额 | 输入 0.01、12.35、1.234、负数 | 前两条正确，后两条被拒绝 |
| 自定义分类 | 新建分类后保存 | 该分类统计和明细可见 |
| 明细搜索 | 按备注、金额、日期、分类搜索；切换类型、月份 | 仅显示匹配明细，按日期分组，清除后恢复 |
| 日账单 | 概览切换日账单、月份，点击有交易日期 | 日历展示当天收支，进入当天明细；无独立日历导航或重复明细 |
| 年账单 | 在年结余卡片点击左右三角切换年份 | 卡片与下方统计按所选单年同步计算，年度列表仍保留其他有数据年份 |
| 分类排序 | 设置中长按拖动分类，松手前观察周围分类，拖出区域取消 | 项目动画让位，松手才保存；取消恢复原顺序 |
| 明细 | 切换月份、搜索并打开单笔 | 默认当月，按日期及星期分组，日支出小计固定贴右，有记录时间的明细在金额右侧显示整点 `HH:00`；轻点编辑、长按删除入口 |
| 主导航与主题 | 点击或横滑切换五个标签、浅色及深色 | 默认进入记账，底栏完整按钮高亮且横滑跟手同步移动，无悬浮记账按钮，白色/黑色主背景，分类图标网格可滚动 |
| 资产 | 其他 → 记资产，输入手动资产和负债（含 0），保存小数持仓，检查 MDP | 汇总 2×2 对称展示，列表精简为数量与估值，编辑页单行「删除持仓 / 取消 / 保存」及「更新 … 报价」；MDP 支持清除密钥并持久化个人设置，保存无彩纸 |
| 预算 | 设置总预算和分类预算，新增支出、超支、切换月份 | 用量立即更新；按自然月或年独立保存，预算卡片内切换周期；分类以四列图标网格选择；删除预算不影响账单 |
| 年预算迁移 | XLSX v5 导出恢复；旧 v4 备份恢复 | 年预算及月预算独立恢复；旧备份保留已有年预算 |
| Excel 兼容 | v1 旧文件导入后设置预算，再导出/导入 v2 | 旧数据保留；v2 预算往返；拒绝缺少预算表的 v2 |
| SQLite 升级 | 在旧数据库上运行新版本 | 账单和历史汇总保留；预算跨重启保存 |
| 编辑/删明细 | 修改金额，再删除 | 汇总值随之变化 |
| 离线（模拟器） | 飞行模式新增账单，退出并重开 | 数据保留，无网络请求 |
| xlsx | 导出，修改副本，再导入 | 没有重复追加；确认之后才替换 |
| 恢复取消 | 选择文件并取消替换 | 原数据不变 |
| 错误 xlsx | 表头/日期/金额不合法 | 拒绝导入，数据库未改变 |
| 备份（配置后） | 手动上传、另设备恢复 | 分用户隔离，原表一致 |
| 更新 | 高 versionCode + 同一签名 + 正确校验 | 弹出系统安装确认 |
| 更新安全 | 改 APK、旧版本号、不同签名 | 拒绝，不删除原数据库 |
| 回归 | 更新后启动原账本 | 历史数据及明细仍在 |

## D. 反馈方式
每次验收在对话中直接贴截图、短视频或按下面模板写 GitHub Issue：
```
版本 / commit:
设备或浏览器:
正在进行的操作:
期望结果:
实际结果:
截图 / 复现步骤:
```
可以直接在仓库 issues 标注 enhancement/bug；每次开发以可复现验收结果为准。

### 应用内反馈

浏览器使用模拟账本。在「设置 → 反馈」核对占位文案，输入多行测试文本后退出再进入，确认草稿仍在。当前预览显示「反馈服务暂不可用」。发送成功、失败和去重使用 `test/settings_feedback_test.dart` 的模拟服务验证。

原生客户端点击「发送」后，Bookee 专用 Worker 把原文写入 [小书账本应用反馈 #7](https://github.com/Flo-Ari/bookee/issues/7)。检查首次打开反馈无需账号，后端暂不可用时重开页面仍保留原文，再试时沿用原编号。公共接口、后续启用配置及隔离测试见 [反馈服务配置](feedback.md)。

## 0.1.1 回归
浏览器预览：打开记账 > 自定义，创建名称/图标，关闭后重新打开确认保留；设置 > 编辑并迁移有历史金额的分类，检查合计不变；备份 > 主题切换深/浅/系统；缩窄窗口，验证四列网格和下拉位置。
Android：先用模拟账本验证备份文件 v3 恢复、Google Drive/OneDrive 文档提供程序及 Cloudflare；仓库公开且永久签名就绪后，使用两个正式版本验证覆盖安装。调试签名包不能作为正式覆盖升级验证。

## 0.1.2 回归
- APK AAPT badging 必须显示「小书账本」（应用及启动 activity）和不变的 applicationId。
- 月账单 12 行，年账单按年份，点击条目打开该周期明细；未分月历史汇总仅计入年度。
- 新账单默认显示「今天」、未选分类前没有数字键盘；选择分类后显示金额、备注、数字键盘，输入 12.30/加减并保存；确认未调用系统输入法。选择具体日期后显示年月日。
- 检查更新不跳转浏览器；公开 bookee Release 中存在具备有效清单和同签名的新版本时，应用内下载并校验 APK，再唤起系统安装确认；无清单时提示暂无可安装的新版本，网络错误提示重试。
| 记账音效 | 在记账标签选分类、按数字键、输入备注、完成；切换音效开关 | 5 种短促独立声音，成功写入后播放完成音，关闭后静音，失败保留草稿并显示错误 |

- 多账本：新建空账本，添加明细、预算和资产，切回默认账本检查数据隔离；XLSX v6 导出、恢复、重启后检查各账本。
- 标签：新建标签、编辑、筛选和汇总，确认备注与原账单 ID 不变。
- 定时记账：1月31日起每月重复，2月底和3月31日正确；重复打开不补记两次；删除已生成账单不会再次生成。
- 定时提醒：手机上开启通知权限后设定时间，测试锁屏通知；Android 省电模式可能延迟。浏览器预览不支持系统通知。
