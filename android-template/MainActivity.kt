package cn.personal.ledger.pocket_ledger

import android.content.Intent
import android.content.ClipData
import java.io.ByteArrayOutputStream
import android.content.pm.PackageManager
import android.content.pm.PackageInfo
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private val mime = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    private val maxBackupBytes = 20 * 1024 * 1024
    private val readRequest = 8105
    private var cloudRead: Pair<String, MethodChannel.Result>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        volumeControlStream = AudioManager.STREAM_MUSIC
    }

    private fun cloudPackage(provider: String?): String = when (provider) {
        "googleDrive" -> "com.google.android.apps.docs"
        "oneDrive" -> "com.microsoft.skydrive"
        else -> error("未知云盘")
    }

    private fun cloudLaunch(pkg: String): Intent =
        packageManager.getLaunchIntentForPackage(pkg) ?: error("请先安装并登录对应的云盘应用")

    @Deprecated("Android document provider callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != readRequest) return
        val pending = cloudRead ?: return
        cloudRead = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            pending.second.success(null)
            return
        }
        // Never silently read from a local file or a different account provider.
        val owner = uri.authority?.let { packageManager.resolveContentProvider(it, 0)?.packageName }
        if (uri.scheme != "content" || owner != pending.first) {
            pending.second.error("WRONG_PROVIDER", "请从所选云盘中选择文件，而不是本机或其它云盘", null)
            return
        }
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val out = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    var total = 0
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        total += n
                        require(total <= maxBackupBytes) { "备份超过20 MB" }
                        out.write(buffer, 0, n)
                    }
                    out.toByteArray()
                } ?: error("无法读取云盘文件")
                runOnUiThread { pending.second.success(bytes) }
            } catch (e: Exception) {
                runOnUiThread { pending.second.error("BACKUP_READ_FAILED", e.message, null) }
            }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocket_ledger/installer")
            .setMethodCallHandler { call, result ->
                if (call.method in listOf("cloudAppAvailable", "openCloudApp", "sendCloudWorkbook", "readCloudWorkbook")) {
                    try {
                        val pkg = cloudPackage(call.argument<String>("provider"))
                        when (call.method) {
                            "cloudAppAvailable" -> result.success(packageManager.getLaunchIntentForPackage(pkg) != null)
                            "openCloudApp" -> {
                                startActivity(cloudLaunch(pkg))
                                result.success(null)
                            }
                            "sendCloudWorkbook" -> {
                                cloudLaunch(pkg) // Check installation before creating a private export.
                                val bytes = call.argument<ByteArray>("bytes") ?: error("缺少备份")
                                require(bytes.isNotEmpty() && bytes.size <= maxBackupBytes) { "备份文件为空或超过20 MB" }
                                val name = call.argument<String>("name") ?: error("缺少文件名")
                                require(name.matches(Regex("bookee-[0-9]+\\.xlsx"))) { "无效文件名" }
                                val folder = File(cacheDir, "cloud-share").apply { mkdirs() }
                                folder.listFiles()?.filter { System.currentTimeMillis() - it.lastModified() > 86400000L }?.forEach { it.delete() }
                                val file = File(folder, name)
                                file.writeBytes(bytes)
                                val uri = FileProvider.getUriForFile(this, "$packageName.updatefiles", file)
                                val intent = Intent(Intent.ACTION_SEND).apply {
                                    type = mime
                                    setPackage(pkg)
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    clipData = ClipData.newRawUri(name, uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                try {
                                    // Only the explicitly selected cloud app receives the URI.
                                    startActivity(intent)
                                } catch (e: Exception) {
                                    file.delete()
                                    throw IllegalStateException("云盘应用无法接收备份，请更新云盘应用后重试", e)
                                }
                                result.success(null)
                            }
                            "readCloudWorkbook" -> {
                                check(cloudRead == null) { "已有云端恢复进行中" }
                                cloudLaunch(pkg)
                                cloudRead = Pair(pkg, result)
                                try {
                                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                        addCategory(Intent.CATEGORY_OPENABLE)
                                        type = "*/*"
                                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(mime, "application/octet-stream"))
                                    }, readRequest)
                                } catch (e: Exception) {
                                    cloudRead = null
                                    throw e
                                }
                            }
                        }
                    } catch (e: Exception) {
                        result.error("CLOUD_BACKUP_FAILED", e.message, null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method != "installApk") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val file = File(call.argument<String>("path") ?: error("Missing path")).canonicalFile
                    val allowed = File(filesDir, "updates").canonicalFile
                    require(file.parentFile == allowed && file.name.matches(Regex("bookee-[0-9]+-[0-9a-f]{64}\\.apk")) && file.isFile) {
                        "APK must come from the private update cache"
                    }
                    verifyUpdate(file)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                        result.success("permission_required")
                        return@setMethodCallHandler
                    }
                    val uri = FileProvider.getUriForFile(this, "$packageName.updatefiles", file)
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(intent)
                    result.success("installer_opened")
                } catch (e: Exception) {
                    result.error("INSTALL_REJECTED", e.message, null)
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun flags(): Int = if (Build.VERSION.SDK_INT >= 28)
        PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo): Set<String> {
        val sigs = if (Build.VERSION.SDK_INT >= 28)
            info.signingInfo?.apkContentsSigners else info.signatures
        return (sigs ?: emptyArray()).map { sig ->
            MessageDigest.getInstance("SHA-256").digest(sig.toByteArray())
                .joinToString("") { "%02x".format(it.toInt() and 0xff) }
        }.toSet()
    }

    @Suppress("DEPRECATION")
    private fun code(info: PackageInfo): Long = if (Build.VERSION.SDK_INT >= 28)
        info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun verifyUpdate(file: File) {
        val candidate = packageManager.getPackageArchiveInfo(file.absolutePath, flags()) ?: error("无效的 APK 文件")
        val installed = packageManager.getPackageInfo(packageName, flags())
        require(candidate.packageName == packageName) { "应用 ID 不一致，拒绝安装" }
        require(code(candidate) > code(installed)) { "新版本号必须高于已安装版本" }
        val expected = signers(installed)
        require(expected.isNotEmpty() && expected == signers(candidate)) { "APK 签名与当前版本不一致。请先导出并验证 Excel 备份。签名不同时不能覆盖安装。" }
        // Android PackageInstaller independently verifies the signed APK before installation.
    }
}
