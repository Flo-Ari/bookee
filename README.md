# bookee · 小书账本
Android-first Flutter / SQLite offline ledger, Apache-2.0. Single public repository: Flo-Ari/bookee (source and APK releases). No real ledger data in Git, tags, APK, or preview.

## 功能
- 概览内独立日/月/年账单（仅年账单显示结余大卡片），周/月/年趋势与分类统计、明细、其他（预算与资产）。
- 先选分类与日期，再通过应用内数字键盘录入金额（加减、退格、清空）和备注。
- 分类四列方格；自定义、编辑图标/名称，删除前迁移有关明细、历史汇总与预算。
- 浅色、深色、跟随系统；SQLite 本地保存设置。
- 设置 → 反馈支持本地草稿。配置反馈服务后，用户可在应用内直接将原文公开提交到 [小书账本应用反馈 #7](https://github.com/Flo-Ari/bookee/issues/7)。
- XLSX 文件迁移（格式 v3，兼容 v1/v2）；金额保存为整数分。
- 手动云备份：Cloudflare 私有 Worker 或 Android 文件提供程序（Google Drive、OneDrive，取决于已安装和登录的云盘应用）。
- 更新独立于云备份：公开 APK Release（含预发布）、SHA-256、Android 签名和版本检查；在应用内检查、下载和校验后进入 Android 安装确认。手机不需要内置 GitHub Token 或 Worker。

## DDD
- `lib/domain`：实体、值规则、分类迁移、仓储接口。
- `lib/application`：用例服务，组织领域操作。
- `lib/infrastructure`：SQLite / 模拟仓储、工作簿、云端备份、更新。
- `lib/presentation`：Flutter 页面、对话框、主题。根路径只保留兼容导出和入口。

## 测试
```bash
python3 tools/prepare_platforms.py
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run -d chrome
```
GitHub Actions 构建 browser-preview 和 android-debug-apk；调试构建仅保存在 Actions 工件，不创建版本 tag 或 Release。只有永久签名构建才发布版本，只保留最近三个版本 tag 和 Release。浏览器预览为模拟数据。Android applicationId 不变；所有发行包保持同一永久签名。旧安装包签名不同，须先导出并验证账本备份。

## 发布
Git 使用 SHA-1 对象 ID；新 APK 仅提供 SHA256SUMS 和 android-update.json（不另附 SHA1SUMS）。CI 使用同仓库内置 GITHUB_TOKEN 发布，无需额外发布令牌。永久 Android 签名以 GitHub Secrets 保存，不进入源码、APK 或账本。缺少签名时，CI 仅提供 Actions 构建工件，不创建 Release；可升级的 APK 与 android-update.json 只在永久签名构建通过后发布。

Cloudflare 私有备份在 `cloud/` 中配置 R2 私有 bucket 和独立 `BACKUP_TOKENS`，部署后在应用中填写 HTTPS URL 与独立令牌。在「备份」中可选择更新近期快照或新建，更新现有快照需要新版 Worker。Google Drive 和 OneDrive 由云盘应用接收新文件并管理已有文件的替换。备份由用户手动触发。

Bookee 反馈服务部署在独立的 Workers Free Worker 中。原生构建通过 `BOOKEE_FEEDBACK_ORIGIN` 启用发送，参见 [反馈服务配置](docs/feedback.md)。

- 其他页的资产与负债总额手动维护、净资产自动计算；本机存储并随 XLSX v5/手动云备份迁移；导入旧版账本时保留已有资产。

- 月预算与年预算独立设置，年预算随 XLSX v5 和手动云备份迁移，旧文件恢复保留本机年预算。

### iPhone
参见 [iOS 安装与续签](docs/IOS.md)。使用 GitHub Release 的 IPA 经 SideStore 本机免费签名，
或在 SideStore 添加发行软件源。首次安装需要 Mac/电脑；后续通过手机续签。

Android 发布仅使用 android-update.json；客户端仍支持读取历史版本的 update.json。

### 账本与定时功能

- 明细顶部选择账本，可新建、切换、重命名及删除非默认账本，各账本独立统计。旧账单自动保留于默认账本。
- 冷启动进入「记账」。备注旁可选择或创建标签，明细可按标签筛选并显示汇总。
- 备份页的定时记账提供每日、每周、每月、每年自动补记。启动或返回前台时补记，规则游标和账单在同一 SQLite 事务保存。每日提醒需要系统通知权限。
- XLSX v6 同时备份全部账本、规则和标签；继续支持 v1–v5 导入。详见 docs/data-contract.md。
