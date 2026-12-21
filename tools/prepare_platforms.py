#!/usr/bin/env python3
"""Create deterministic platform shell, then overlay the project's native installer."""
from pathlib import Path
import shutil, subprocess, tempfile, re, json
from brand_icon import apply_android, apply_web, ICON_NAME
root=Path(__file__).resolve().parents[1]
if not shutil.which('flutter'):
    raise SystemExit('Flutter SDK not found on PATH')
with tempfile.TemporaryDirectory() as parent:
    temp=Path(parent)/'pocket_ledger'
    subprocess.run(['flutter','create','--no-pub','--platforms=android,web','--org','cn.personal.ledger','--project-name','pocket_ledger',str(temp)],check=True)
    for platform in ('android','web'):
        target=root/platform
        if not target.exists():
            shutil.copytree(temp/platform,target)
# Public branding only. Keep the package identifier and SQLite path stable.
web_manifest=root/'web/manifest.json'
web_metadata=json.loads(web_manifest.read_text(encoding='utf-8'))
web_metadata.update(name='小书记账',short_name='小书记账',description='离线个人记账',theme_color='#777777',background_color='#DADBDD')
web_manifest.write_text(json.dumps(web_metadata,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
web_index=root/'web/index.html'
html=web_index.read_text(encoding='utf-8')
html=re.sub(r'<title>[^<]*</title>','<title>小书记账 · bookee</title>',html)
html=re.sub(r'(<meta[^>]*name="apple-mobile-web-app-title"[^>]*content=")[^"]*(")',r'\g<1>小书记账\2',html)
html=re.sub(r'(<meta[^>]*name="description"[^>]*content=")[^"]*(")',r'\g<1>离线个人记账\2',html)
web_index.write_text(html,encoding='utf-8')

manifest=root/'android/app/src/main/AndroidManifest.xml'
# Always replace the actual manifest label, including a generated or previously
# customized label. An activity label can override the application on launchers.
source=manifest.read_text(encoding='utf-8')
def bookee_label(match):
    tag=match.group(0)
    label=r'android:label\s*=\s*(?:"[^"]*"|\'[^\']*\')'
    if re.search(label,tag):
        return re.sub(label,'android:label="小书记账"',tag)
    return tag.replace('>', ' android:label="小书记账">',1)
def application_brand(match):
    tag=bookee_label(match)
    for key,value in [('icon','@mipmap/'+ICON_NAME),('roundIcon','@mipmap/'+ICON_NAME+'_round')]:
        attr=rf'android:{key}\s*=\s*(?:"[^"]*"|\'[^\']*\')'
        if re.search(attr,tag):
            tag=re.sub(attr,f'android:{key}="{value}"',tag)
        else:
            tag=tag.replace('>',f' android:{key}="{value}">',1)
    return tag
source,n=re.subn(r'<application\b[^>]*>',application_brand,source,count=1)
if n!=1:raise SystemExit('Android application manifest not found')
def activity_brand(match):
    tag=bookee_label(match)
    tag=re.sub(r'android:icon\s*=\s*(?:"[^"]*"|\'[^\']*\')','android:icon="@mipmap/'+ICON_NAME+'"',tag) if 'android:icon=' in tag else tag.replace('>',' android:icon="@mipmap/'+ICON_NAME+'">',1)
    return tag
source=re.sub(r'<activity\b[^>]*android:name="[^"]*MainActivity"[^>]*>',activity_brand,source)

permissions=[]
for name in ['INTERNET','REQUEST_INSTALL_PACKAGES','POST_NOTIFICATIONS','RECEIVE_BOOT_COMPLETED']:
    if f'android.permission.{name}' not in source:
        permissions.append(f'<uses-permission android:name="android.permission.{name}" />')
if permissions:
    source=source.replace('<application','\n    '.join(permissions)+'\n    <application',1)
# Android 11+ package visibility: only the two explicit cloud apps.
for package in ('com.google.android.apps.docs','com.microsoft.skydrive'):
    entry=f'<package android:name="{package}" />'
    if entry not in source:
        if '<queries>' in source:
            source=source.replace('<queries>','<queries>\n        '+entry,1)
        else:
            source=source.replace('</manifest>','<queries>'+entry+'</queries>\n</manifest>',1)
if 'updatefiles' not in source:
    provider='''<provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.updatefiles"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/update_paths" />
        </provider>'''
    source=source.replace('</application>',provider+'\n    </application>',1)
if 'com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver' not in source:
    receivers = """<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>"""
    source=source.replace('</application>',receivers+'\n    </application>',1)
manifest.write_text(source,encoding='utf-8')
notification_icon=root/'android/app/src/main/res/drawable/bookee_notification.xml'
notification_icon.parent.mkdir(parents=True,exist_ok=True)
notification_icon.write_text("""<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFFFF" android:pathData="M4,3 L19,3 L19,21 L4,21 Z M7,7 L16,7 L16,9 L7,9 Z M7,12 L16,12 L16,14 L7,14 Z M7,17 L13,17 L13,19 L7,19 Z" android:fillType="evenOdd"/>
</vector>""")
activity=root/'android/app/src/main/kotlin/cn/personal/ledger/pocket_ledger/MainActivity.kt'
activity.parent.mkdir(parents=True,exist_ok=True)
shutil.copy2(root/'android-template/MainActivity.kt',activity)
paths=root/'android/app/src/main/res/xml/update_paths.xml'
paths.parent.mkdir(parents=True,exist_ok=True)
shutil.copy2(root/'android-template/update_paths.xml',paths)
gradle=root/'android/app/build.gradle.kts'
if not gradle.exists():raise SystemExit('Requires current Flutter Kotlin Gradle template; inspect generated app/build.gradle')
s=gradle.read_text()
if 'ledgerSigningProperties' not in s:
    s='import java.util.Properties\nimport java.io.FileInputStream\n\n'+s
    s=s.replace('android {','''val ledgerSigningFile = rootProject.file("key.properties")
val ledgerSigningProperties = Properties().apply {
    if (ledgerSigningFile.exists()) load(FileInputStream(ledgerSigningFile))
}
android {
    if (ledgerSigningFile.exists()) {
        signingConfigs {
            create("release") {
                keyAlias = ledgerSigningProperties["keyAlias"] as String
                keyPassword = ledgerSigningProperties["keyPassword"] as String
                storeFile = file(ledgerSigningProperties["storeFile"] as String)
                storePassword = ledgerSigningProperties["storePassword"] as String
            }
        }
    }
''',1)
    pattern=r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)'
    s,n=re.subn(pattern,'signingConfig = if (ledgerSigningFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")',s,count=1)
    if n!=1:raise SystemExit('Android Gradle release signing template changed; inspect before continuing')
    s+='\n dependencies { implementation("androidx.core:core:1.13.1") }\n'
    gradle.write_text(s)
s=gradle.read_text()
if 'isCoreLibraryDesugaringEnabled' not in s:
    s=s.replace('compileOptions {','compileOptions {\n        isCoreLibraryDesugaringEnabled = true',1)
    s+='\n dependencies { coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4") }\n'
    gradle.write_text(s)
apply_android(root/'android/app/src/main/res')
apply_web(root/'web')
print('Prepared Android installer + Flutter web preview')
