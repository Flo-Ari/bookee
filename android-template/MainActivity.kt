package cn.personal.ledger.pocket_ledger

import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.PackageInfo
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private var backup: Pair<ByteArray, MethodChannel.Result>? = null
    private val backupRequest = 8104
    @Deprecated("Android document provider callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != backupRequest) return
        val pending = backup ?: return
        backup = null
        if (resultCode != RESULT_OK || data?.data == null) {
            pending.second.success(false)
            return
        }
        try {
            contentResolver.openOutputStream(data.data!!, "wt")?.use { it.write(pending.first) }
                ?: error("无法打开所选文件")
            pending.second.success(true)
        } catch (e: Exception) {
            pending.second.error("BACKUP_FAILED", e.message, null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocket_ledger/installer")
            .setMethodCallHandler { call, result ->
                if (call.method == "saveWorkbook") {
                    try {
                        check(backup == null) { "已有备份进行中" }
                        val bytes = call.argument<ByteArray>("bytes") ?: error("Missing workbook")
                        val name = call.argument<String>("name") ?: "bookee.xlsx"
                        backup = Pair(bytes, result)
                        startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                            putExtra(Intent.EXTRA_TITLE, name)
                        }, backupRequest)
                    } catch (e: Exception) {
                        backup = null
                        result.error("BACKUP_FAILED", e.message, null)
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
