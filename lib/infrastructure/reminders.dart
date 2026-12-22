import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Local device notifications contain no private amounts or notes.
class LedgerReminder {
  static const id=73401;
  final _notifications=FlutterLocalNotificationsPlugin();
  bool get supported=>!kIsWeb&&(defaultTargetPlatform==TargetPlatform.android||defaultTargetPlatform==TargetPlatform.iOS);
  Future<void> _prepare() async {
    if(!supported)throw UnsupportedError('浏览器仅用于预览，提醒需在手机上启用');
    await _notifications.initialize(const InitializationSettings(
      android:AndroidInitializationSettings('bookee_notification'),
      iOS:DarwinInitializationSettings(requestAlertPermission:false,requestBadgePermission:false,requestSoundPermission:false)));
  }
  Future<void> enable(int hour,int minute) async {
    await _prepare();
    final android=_notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final ios=_notifications.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    final granted=android!=null?await android.requestNotificationsPermission():
      ios!=null?await ios.requestPermissions(alert:true,sound:true,badge:false):false;
    if(granted!=true)throw StateError('尚未允许通知，请在系统设置中开启通知权限');
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation(await FlutterTimezone.getLocalTimezone()));
    final now=tz.TZDateTime.now(tz.local);
    var next=tz.TZDateTime(tz.local,now.year,now.month,now.day,hour,minute);
    if(!next.isAfter(now))next=tz.TZDateTime(tz.local,now.year,now.month,now.day+1,hour,minute);
    await _notifications.zonedSchedule(id,'小书账本','今天的账单记了吗？',next,
      const NotificationDetails(android:AndroidNotificationDetails('bookee_daily','每日记账提醒',
          channelDescription:'每日定时提醒记账',importance:Importance.defaultImportance),
        iOS:DarwinNotificationDetails()),
      androidScheduleMode:AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents:DateTimeComponents.time);
  }
  Future<void> disable() async {
    await _prepare();
    await _notifications.cancel(id);
  }
}
