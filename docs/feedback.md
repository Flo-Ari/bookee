# Bookee 应用反馈

Android 和 iOS 的「设置 → 反馈」在本机保存草稿。点击「发送」才联网，公开评论的作者是 Bookee 专用 GitHub App。Worker 只把输入原文提交到 [小书账本应用反馈 #7](https://github.com/Flo-Ari/bookee/issues/7)。反馈者无需账号或浏览器。浏览器 QA 预览使用模拟账本并保留本地编辑器。

## 请求与重试

`POST /v1/apps/bookee/feedback` 接收 `Content-Type: application/json`、32 位小写随机十六进制 `Idempotency-Key` 和 `{"body":"…"}`。JSON 只允许 `body` 字段，正文必须有内容，最多 16 KiB UTF-8。整个请求的大小上限为 100,000 字节，覆盖 JSON 转义的开销。Worker 仅接受配置的 HTTPS 服务地址和固定路径，忽略 HTTP `Origin` 作为身份信息。客户端提交同一操作时使用相同原文和编号。

- `201` 或 `200` 搭配相同 `submissionId` 和 `status: "sent"` 确认发送，应用清空草稿。
- `422` 搭配相同 `submissionId` 和 `status: "rejected"` 表示 GitHub 明确拒绝，保留可编辑草稿。`413` 表示内容过长，`409` 表示操作编号对应不同正文。
- `202`、`429`、`503`、超时或无法验证的回执都保留原文和编号。用户可以主动重试。`429` 的 `Retry-After` 使用秒数。

Bookee 使用现有 SQLite Durable Object 保存操作状态和正文摘要。Worker 等持久化成功后才发出评论请求。GitHub 拒绝无效安装令牌、明确限流，或令牌获取阶段失败时，同一操作可重试。若评论请求发出后的结果不明，原编号持续返回 `202`。此时重复提交不会再次尝试写入。维护者可按反馈编号检查状态，并对照 Issue 核验。原文不附加编号，成功或待确认的记录需要保留以保证去重。

## 防滥用

- Cloudflare 边缘按其提供的网络地址限流，每个边缘位置每个键约每 60 秒 12 个请求。公共入口不使用客户端身份、设备 ID 或内置密钥。Worker 不将网络地址写入持久状态或日志。[Cloudflare Rate Limiting](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/)
- Bookee Durable Object 每个 UTC 自然日最多允许 20 次发送尝试，UTC 00:00 重置。获得安装令牌前就占用额度，因此失败的尝试也计入。已保存的回执不占用新额度。不同编号提交完全相同的正文，在最近一次已获准尝试后的 10 分钟内限流。同一编号继续遵守操作状态与日额度。分布式流量仍受全局额度约束。
- 不写入原文、网络地址或凭据日志。限流器或持久状态不可用时返回 `503`。每日额度到达时，Worker 在发出任何上游写入前返回 `429`。

## 本地验证

在 `cloud/feedback` 用 Node.js 22.19 或更新版本运行 `npm ci`、`npm test` 和 `npm run check`。Worker 测试运行于本地 Workerd，所有 GitHub 请求由测试模拟。`npm run check` 只执行 Wrangler dry run。

依赖安装后，从仓库根目录运行以下命令。Linux 需要 SQLite 开发库。测试启动本地 Worker，用无账号的全新客户端提交反馈，每次重试前关闭并重新打开本机 SQLite 数据库，验证草稿、编号和原文保持一致，且只写入一条评论。`test/settings_feedback_test.dart` 单独验证「设置 → 反馈」界面和显式发送操作。

```sh
flutter test --dart-define=BOOKEE_TEST_WORKER=true test/settings_feedback_worker_test.dart
```

## 未来启用所需配置

生产服务使用 Workers Free 上的 `bookee-issue-feedback` 和专用 GitHub App。安装范围仅选择 `Flo-Ari/bookee`，仓库权限为 **Issues: Read and write** 和 GitHub 自动授予的 Metadata 读取权限。Worker 使用短时安装令牌并再次限定为 Bookee 仓库的 Issues 写入。该流程无需 OAuth、回调或 GitHub App client secret。[安装 GitHub App](https://docs.github.com/en/apps/using-github-apps/installing-your-own-github-app) · [安装令牌](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-an-installation-access-token-for-a-github-app)

Worker 的普通变量为 `FEEDBACK_ORIGIN`（无路径和尾部斜杠）、`GITHUB_APP_CLIENT_ID` 和 `GITHUB_INSTALLATION_ID`。唯一所需的 Worker secret 为 `GITHUB_APP_PRIVATE_KEY`（PKCS#8 PEM）；密钥只通过受保护的环境录入。沿用 `FeedbackLedger` SQLite Durable Object 和限流命名空间 `1498959471`。保留 Durable Object 中的操作记录。[Cloudflare Worker secrets](https://developers.cloudflare.com/workers/configuration/secrets/)

若 GitHub 下载的密钥以 `BEGIN RSA PRIVATE KEY` 开头，可在受保护的环境用 `openssl pkcs8 -topk8 -nocrypt -in github-app.pem` 转换成 `BEGIN PRIVATE KEY` 格式，并将输出直接交给 Worker 的 secret 录入流程。

在部署机运行 `node verify-installation.js <公开 Client ID> <本地私钥路径>`，核验该专用 App 归属 `Flo-Ari`、权限仅含 `issues: write` 与 `metadata: read`、唯一活跃安装仅选择 `Flo-Ari/bookee`（ID `1498959471`），并在完成后立即撤销临时只读 `metadata: read` 令牌，输出数字 `GITHUB_INSTALLATION_ID`。

首次注入配置时，将 PKCS#8 私钥写入工作区外的受保护临时 JSON 文件，在 `cloud/feedback` 运行 `npx wrangler deploy --strict --var FEEDBACK_ORIGIN:... --var GITHUB_APP_CLIENT_ID:... --var GITHUB_INSTALLATION_ID:... --secrets-file <临时受保护JSON>` 一次注入变量与 Secret，部署完成后立即删除临时私钥与 JSON 文件。复用已有线上配置升级时，运行 `npx wrangler deploy --keep-vars` 保留控制台已配置的普通变量与 Secret。

部署后，`GET /healthz` 应返回 `200`。发布前确认 `feedbackConfigured: true`，并结合 `verify-installation.js` 与只读 GitHub API 核对安装范围、权限和 #7 的开放状态。健康接口只确认 Worker 配置项存在。GitHub Actions 仓库变量 `BOOKEE_FEEDBACK_ORIGIN` 为原生构建提供反馈地址，未配置时仅提供本地草稿。
