import 'dart:math';
import 'dart:ui' show FontFeature, ImageFilter, PointerDeviceKind;
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../application/ledger_service.dart';
import '../application/book_store.dart';
import '../application/entry_feedback.dart';
import '../application/settings_feedback.dart';
import '../infrastructure/entry_audio.dart';
import '../infrastructure/feedback_transport.dart';
import '../infrastructure/reminders.dart';
import '../domain/category_rules.dart';
import '../domain/book_templates.dart';
import '../domain/amount_draft.dart';
import '../domain/currency.dart';
import '../infrastructure/exchange_rates.dart';
import '../domain/asset_totals.dart';
import '../domain/market_holdings.dart';
import '../infrastructure/market_prices.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:file_selector/file_selector.dart' as selector;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:bookee/infrastructure/database.dart';
import 'package:bookee/domain/ledger_store.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/infrastructure/workbook.dart';
import 'package:bookee/infrastructure/cloud.dart';
import 'package:bookee/domain/cloud_selection.dart';
import 'package:bookee/infrastructure/drive_backup.dart';
import 'package:bookee/infrastructure/updater.dart';
import 'feedback_page.dart';

part 'ledger_views.dart';
part 'category_widgets.dart';
part 'bill_overview.dart';
part 'entry_editor.dart';
part 'asset_widgets.dart';
part 'glass_theme.dart';
part 'book_widgets.dart';
part 'celebration.dart';
part 'currency_widgets.dart';

const appName='小书账本';

enum _HomeTab { entry, records, overview, other, settings }
enum _CloudBackupChoice { updateLatest, chooseExisting, create }

Future<void> startApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db=LedgerDatabase();
  try {
    await db.open();
    final audio=EntryAudio(); audio.prepare();
    runApp(LedgerApp(db,feedback:audio.play,unlockAudio:audio.unlock,
      feedbackTransport:_nativeFeedback()));
  }
  catch(e) { runApp(MaterialApp(title:appName,theme:bookeeTheme(Brightness.light),darkTheme:bookeeTheme(Brightness.dark),home:Scaffold(body:Center(child:Padding(padding:const EdgeInsets.all(24),child:Text('数据库打开失败：$e')))))); }
}

FeedbackTransport? _nativeFeedback() {
  if(kIsWeb||!(defaultTargetPlatform==TargetPlatform.android||defaultTargetPlatform==TargetPlatform.iOS))return null;
  const origin=String.fromEnvironment('BOOKEE_FEEDBACK_ORIGIN');
  final uri=Uri.tryParse(origin);
  if(uri==null||origin.isEmpty)return null;
  final client=http.Client();
  try{
    return HttpFeedbackTransport(origin:uri,client:client);
  }on ArgumentError{
    client.close();
    return null;
  }
}

class LedgerApp extends StatefulWidget {
  final LedgerStore db;
  final EntryFeedback feedback;
  final VoidCallback? unlockAudio;
  final ThemeData Function(Brightness)? themeBuilder;
  final CloudArchive? previewArchive;
  final MarketRefresh? previewMarket;
  final MdpSecretStore? mdpSecretStore;
  final FeedbackTransport? feedbackTransport;
  const LedgerApp(this.db,{super.key,this.feedback=silentEntryFeedback,this.unlockAudio,this.themeBuilder,this.previewArchive,this.previewMarket,this.mdpSecretStore,this.feedbackTransport});
  @override State<LedgerApp> createState()=>_LedgerAppState();
}
class _LedgerAppState extends State<LedgerApp>{
  ThemeMode mode=ThemeMode.system;
  late final BookStore books=BookStore(widget.db);
  @override void initState(){super.initState();widget.db.preference('theme').then((v){if(mounted)setState(()=>mode=ThemeMode.values.firstWhere((m)=>m.name==v,orElse:()=>ThemeMode.system));});}
  ThemeData theme(Brightness brightness)=>widget.themeBuilder?.call(brightness)??bookeeTheme(brightness);
  @override Widget build(BuildContext context)=>MaterialApp(
    title:appName,debugShowCheckedModeBanner:false,locale:const Locale('zh','CN'),
    supportedLocales:const [Locale('zh','CN'),Locale('en','US')],localizationsDelegates:GlobalMaterialLocalizations.delegates,
    theme:theme(Brightness.light),darkTheme:theme(Brightness.dark),themeMode:mode,
    home:Home(books,feedback:widget.feedback,unlockAudio:widget.unlockAudio,previewArchive:widget.previewArchive,previewMarket:widget.previewMarket,
      mdpSecretStore:widget.mdpSecretStore,feedbackTransport:widget.feedbackTransport,
      mode:mode,onTheme:(v){setState(()=>mode=v);widget.db.setPreference('theme',v.name);}),
  );
}
class Home extends StatefulWidget {
  final BookStore db;
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onTheme;
  final EntryFeedback feedback;
  final VoidCallback? unlockAudio;
  final CloudArchive? previewArchive;
  final MarketRefresh? previewMarket;
  final MdpSecretStore? mdpSecretStore;
  final FeedbackTransport? feedbackTransport;
  const Home(this.db,{super.key,required this.mode,required this.onTheme,this.feedback=silentEntryFeedback,this.unlockAudio,this.previewArchive,this.previewMarket,this.mdpSecretStore,this.feedbackTransport});
  @override State<Home> createState()=>_HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  final _previewMdpSecrets=MemoryMdpSecretStore();
  MdpSecretStore get _mdpSecrets=>widget.mdpSecretStore??(widget.previewMarket!=null?_previewMdpSecrets:const SecureMdpSecretStore());
  List<LedgerBook> books=[];
  int celebration=0;
  bool celebrating=false;
  int entryVisit=0;
  bool entryOpened=false;
  late final PageController _pageController=PageController(initialPage:page.index);
  int _dragStartPage=0;
  int? _animatingTarget;
  int _animationEpoch=0;
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed&&!busy){_load();loadCloudSettings();}}
  @override void dispose(){_pageController.dispose();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  Future<void> _migrateLegacyMdpSettings()async{
    try{
      final before=await widget.db.preference(MdpSettings.preferenceKey);
      if(before!=null)return;
      await MarketPrices.loadPersonalSettings(widget.db,secrets:_mdpSecrets);
      if(!mounted)return;
      final after=await widget.db.preference(MdpSettings.preferenceKey);
      if(after!=null&&!busy)await _load();
    }catch(_){/* optional migration */}
  }
  Future<void> initializeBooks()async{
    try{
      await widget.db.initialize();
      try{soundEnabled=await widget.db.preference('entry_sound')!='off';}catch(_){/* use the default */}
      await _load();
      unawaited(_migrateLegacyMdpSettings());
    }catch(e){if(mounted)setState(()=>error=e.toString());}
  }
  LedgerSnapshot? data;
  AssetTotals assetTotals=AssetTotals.zero;
  _HomeTab page=_HomeTab.entry;
  DateTime dailyMonth=DateTime(DateTime.now().year,DateTime.now().month);
  DateTime dayAnalysisDate=DateTime(DateTime.now().year,DateTime.now().month,DateTime.now().day);
  DateTime monthAnalysisDate=DateTime(DateTime.now().year,DateTime.now().month,1);
  String recordCategory='',recordType='';
  LedgerPeriod? recordPeriod;
  int recordScope=0;
  bool showDistribution=false;
  String billMode='month';
  int monthBillYear=DateTime.now().year;
  int annualBillYear=DateTime.now().year;
  String type='expense';
  bool busy=false,soundEnabled=true,hideTotals=false;
  LedgerPeriod get activeOverviewPeriod=>switch(billMode){
    'day'=>LedgerPeriod('日',dayAnalysisDate),
    'month'=>LedgerPeriod('月',monthAnalysisDate),
    _=>LedgerPeriod('年',DateTime(annualBillYear)),
  };
  Future<void> toggleTotals(bool value) async {
    await action(()async{await widget.db.setPreference('hide_totals',value?'on':'off');if(mounted)setState(()=>hideTotals=value);});
  }
  void entryCue(EntryCue cue){if(soundEnabled)widget.feedback(cue);}
  void openEntryCue(){
    if(entryOpened)return;
    entryOpened=true;
    if(soundEnabled)widget.unlockAudio?.call();
    entryCue(EntryCue.open);
  }

  void selectTab(_HomeTab tab,{bool animate=true}){
    if(page==tab)return;
    FocusScope.of(context).unfocus();
    setState((){
      if(page==_HomeTab.entry){entryVisit++;celebrating=false;entryOpened=false;}
      page=tab;
    });
    if(tab==_HomeTab.entry&&data!=null)openEntryCue();
    if(!_pageController.hasClients)return;
    final reducedMotion=MediaQuery.of(context).disableAnimations;
    if(!animate||reducedMotion){
      _animationEpoch++;
      _animatingTarget=null;
      _pageController.jumpToPage(tab.index);
      return;
    }
    final epoch=++_animationEpoch;
    _animatingTarget=tab.index;
    _pageController.animateToPage(tab.index,duration:const Duration(milliseconds:240),curve:Curves.easeOutCubic).whenComplete((){
      if(_animationEpoch==epoch)_animatingTarget=null;
    });
  }

  void _onPageChanged(int index){
    final tab=_HomeTab.values[index];
    if(_animatingTarget!=null&&_animatingTarget!=index)return;
    if(page==tab)return;
    FocusScope.of(context).unfocus();
    setState((){
      if(page==_HomeTab.entry){entryVisit++;celebrating=false;entryOpened=false;}
      page=tab;
    });
    if(tab==_HomeTab.entry&&data!=null)openEntryCue();
  }
  final reminder=LedgerReminder();
  String reminderTime='';
  Future<void> configureReminder() async {
    final saved=reminderTime.split(':');
    final initial=saved.length==2?TimeOfDay(hour:int.parse(saved.first),minute:int.parse(saved.last)):const TimeOfDay(hour:20,minute:0);
    final next=await showGlassDialog<String>(context:context,builder:(dialog)=>AlertDialog(
      title:const Text('定时提醒'),
      content:Text(reminderTime.isEmpty?'每天提醒你记账。':'每天 $reminderTime 提醒记账。'),
      actions:[
        if(reminderTime.isNotEmpty)TextButton(onPressed:()=>Navigator.pop(dialog,'off'),child:const Text('关闭提醒')),
        TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('取消')),
        FilledButton(onPressed:()=>Navigator.pop(dialog,'time'),child:const Text('设置时间')),
      ]));
    if(next==null||!mounted)return;
    if(next=='off'){
      await action(()async{await reminder.disable();await widget.db.setPreference('daily_reminder','');if(mounted)setState(()=>reminderTime='');});
      return;
    }
    final time=await showTimePicker(context:context,initialTime:initial);
    if(time==null||!mounted)return;
    final value='${time.hour.toString().padLeft(2,'0')}:${time.minute.toString().padLeft(2,'0')}';
    await action(()async{await reminder.enable(time.hour,time.minute);await widget.db.setPreference('daily_reminder',value);if(mounted)setState(()=>reminderTime=value);});
  }
  String? error;
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);initializeBooks();loadUpdateCache();loadCloudSettings();widget.db.preference('hide_totals').then((v){if(mounted&&v!=null)setState(()=>hideTotals=v=='on');});widget.db.preference('daily_reminder').then((v){if(mounted&&v!=null&&RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(v))setState(()=>reminderTime=v);});}
  Future<void> _load() async {
    try {
      await widget.db.catchUp(DateTime.now());
      final s=await widget.db.snapshot(),all=await widget.db.allBooks();
      if(mounted) setState((){data=s;books=all;assetTotals=s.assetTotals??AssetTotals.zero;error=null;});
    } catch(e){if(mounted)setState(()=>error=e.toString());}
  }
  void notice(String s){if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> action(Future<void> Function() f) async {
    if(busy)return;
    setState(()=>busy=true);
    try{await f();}catch(e){notice('操作失败：$e');}
    finally{if(mounted)setState((){busy=false;updateProgress=null;});}
  }
  Future<bool> confirm(String title,String description) async =>
    await showGlassDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(title),content:Text(description),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),
      FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('确认'))]))??false;
  Future<void> edit(LedgerEntry initial) async {
    if(data==null||busy)return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    final result=await Navigator.of(context).push<LedgerEntry>(MaterialPageRoute(fullscreenDialog:true,
      builder:(c)=>Editor(data!,LedgerService(widget.db),initial:initial,feedback:entryCue,
        onSaveGesture:(){if(soundEnabled)widget.unlockAudio?.call();})));
    if(!mounted)return;
    if(result!=null) await action(()async{
      await widget.db.save(result);entryCue(EntryCue.complete);
      await _load();
    });else await _load();
  }
  Future<void> submitEntry(LedgerEntry entry) async {
    if(busy)throw StateError('请稍后重试');
    final visit=entryVisit;
    setState(()=>busy=true);
    try{
      await widget.db.save(entry);
      if(!mounted)return;
      entryCue(EntryCue.complete);
      await _load();
      if(mounted&&page==_HomeTab.entry&&entryVisit==visit){
        setState((){celebration++;celebrating=true;});
      }
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> delete(LedgerEntry e) async {
    await action(()async{await widget.db.remove(e.id);await _load();notice('已删除');});
  }
  Rect? get shareOrigin {
    final box=context.findRenderObject();
    return box is RenderBox&&box.hasSize?box.localToGlobal(Offset.zero)&box.size:null;
  }
  Future<void> exportWorkbook() async => action(()async {
    final bytes=LedgerWorkbook.encode(await widget.db.fullSnapshot());
    final name='账本_${DateTime.now().millisecondsSinceEpoch}.xlsx';
    await Share.shareXFiles([XFile.fromData(bytes,mimeType:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',name:name)],
      fileNameOverrides:[name],text:'$appName Excel 备份',sharePositionOrigin:shareOrigin);
  });
  Future<void> restore(Uint8List bytes) async {
    final s=LedgerWorkbook.decode(bytes);
    if(!mounted)return;
    final assetNote=s.assetTotals==null?'旧版文件不含资产，将保留本机资产。':'资产和负债将同时恢复。';
    final annualNote=s.annualBudgets==null?'旧版文件不含年预算，将保留本机年预算。':'年预算将同时恢复。';
    final marketNote=s.holdings==null?'旧版文件不含市场持仓，继续保留同编号账本的本机持仓。':'市场持仓和上次报价将同时恢复。';
    if(!await confirm('恢复并替换本机账本？',
      '文件包含 ${1+(s.books?.length??0)} 个账本、默认账本 ${s.entries.length} 条明细。确认后将替换文件包含的账本。${s.books==null?'旧版备份将保留其他账本、定时规则及同编号账单标签。':'同时恢复标签和定时规则。'}$assetNote$annualNote$marketNote 请先单独导出当前账本。')) return;
    await widget.db.restoreLibrary(s);await _load();notice('恢复成功');
  }
  Future<void> importWorkbook() async=>action(()async{
    final picked=await selector.openFile(acceptedTypeGroups:const [selector.XTypeGroup(
      label:'Excel',extensions:['xlsx'],uniformTypeIdentifiers:['org.openxmlformats.spreadsheetml.sheet'],mimeTypes:['application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'])]);
    if(picked==null)return;
    await restore(await CloudBackup.readBackupBytes(picked.openRead(),contentLength:await picked.length()));
  });
  CloudSelection cloudSelection=CloudSelection([]);
  bool cloudConfigured=false,cloudLoaded=false;
  final cloudAvailable=<BackupProvider,bool>{};
  final cloudActivity=<BackupProvider,String>{};
  String? lastCloudBackupId;
  bool get androidCloud=>!kIsWeb&&defaultTargetPlatform==TargetPlatform.android;
  int cloudLoadEpoch=0,cloudSelectionRevision=0;
  Future<void> loadCloudSettings()async{
    if(widget.previewArchive!=null){
      final last=await widget.db.preference('cloud_last_cloudflare');
      final id=await widget.db.preference('cloud_last_cloudflare_id');
      if(mounted)setState((){
        if(last!=null)cloudActivity[BackupProvider.cloudflare]=last;
        lastCloudBackupId=id;
      });
      return;
    }else if(kIsWeb)return;
    final epoch=++cloudLoadEpoch,revision=cloudSelectionRevision;
    bool current()=>mounted&&epoch==cloudLoadEpoch;
    String? raw,legacy;
    try{
      raw=await widget.db.preference(CloudSelection.key);
      legacy=await widget.db.preference('cloud');
      final activity=<BackupProvider,String>{};
      final lastId=await widget.db.preference('cloud_last_cloudflare_id');
      for(final p in BackupProvider.values){
        final last=await widget.db.preference('cloud_last_${p.name}');
        if(last!=null&&last.isNotEmpty){
          activity[p]=p.isDrive?last
            .replaceFirst('已交给云盘 · 请在 ${p.label} 核对保存结果','上传待确认')
            .replaceFirst('已交给系统分享 · 请在 ${p.label} 核对保存结果','目标及上传待确认')
            .replaceFirst('已转交，上传待确认','上传待确认')
            .replaceFirst('已分享，目标及上传待确认','目标及上传待确认'):last;
        }
      }
      if(!current())return;
      // Local switches must work even if secure storage or a cloud app stalls.
      setState((){
        if(revision==cloudSelectionRevision)cloudSelection=CloudSelection.read(raw,legacy:legacy,configured:cloudConfigured);
        cloudLoaded=true;
        lastCloudBackupId=lastId;
        cloudActivity..clear()..addAll(activity);
      });
    }catch(_){if(current())setState(()=>cloudLoaded=true);return;}
    // Check each provider independently, without blocking selection.
    Future<void> checkDrive(BackupProvider p)async{
      var available=false;
      try{available=await DriveBackup.available(p);}catch(_){/* unavailable */}
      if(current())setState(()=>cloudAvailable[p]=available);
    }
    Future<void> checkCloudflare()async{
      var configured=false;
      try{
        final (url,token)=await CloudBackup.config();
        configured=url.isNotEmpty&&token.isNotEmpty;
      }catch(_){/* unavailable */}
      if(!current())return;
      setState((){
        if(revision==cloudSelectionRevision||!cloudConfigured)cloudConfigured=configured;
        // Preserve a legacy configured Cloudflare destination, unless the user
        // has explicitly changed the independent provider switches meanwhile.
        if(revision==cloudSelectionRevision)cloudSelection=CloudSelection.read(raw,legacy:legacy,configured:configured);
      });
    }
    await Future.wait([checkCloudflare(),if(androidCloud)for(final p in BackupProvider.values.where((p)=>p.isDrive))checkDrive(p)]);
  }
  Future<void> enableCloud(BackupProvider p,bool enabled)=>action(()async{
    final selection=cloudSelection.toggle(p,enabled);
    cloudSelectionRevision++;
    await widget.db.setPreference(CloudSelection.key,selection.encode());
    if(mounted)setState(()=>cloudSelection=selection);
  });
  Future<void> configureCloudflare()async{
    await action(()async{
      final (url,token)=await CloudBackup.config();
      if(!mounted)return;
      final config=await showGlassDialog<(String,String)>(context:context,builder:(c)=>CloudConfigDialog(url,token));
      if(config==null)return;
      await CloudBackup.configure(config.$1,config.$2);
      if(config.$1.trim().replaceFirst(RegExp(r'/+$'),'')!=url||config.$2.trim()!=token){
        await widget.db.setPreference('cloud_last_cloudflare','');
        await widget.db.setPreference('cloud_last_cloudflare_id','');
        if(mounted)setState((){cloudActivity.remove(BackupProvider.cloudflare);lastCloudBackupId=null;});
      }
      cloudSelectionRevision++;
      if(mounted)setState(()=>cloudConfigured=true);
    });
  }
  Future<void> openDrive(BackupProvider p)=>action(()async{
    if(androidCloud){await DriveBackup.open(p);}
    else{
      final url=Uri.parse(p==BackupProvider.googleDrive?'https://drive.google.com/drive/my-drive':'https://onedrive.live.com/');
      if(!await launchUrl(url,mode:LaunchMode.externalApplication))throw StateError('无法打开${p.label}');
    }
  });
  Future<void> recordCloudActivity(BackupProvider p,String status)async{
    final now=DateTime.now();
    final stamp='${now.year}-${now.month.toString().padLeft(2,'0')}-${now.day.toString().padLeft(2,'0')} ${now.hour.toString().padLeft(2,'0')}:${now.minute.toString().padLeft(2,'0')}';
    final value='$status · $stamp';
    if(mounted)setState(()=>cloudActivity[p]=value);
    try{await widget.db.setPreference('cloud_last_${p.name}',value);}catch(_){/* status only */}
  }

  CloudArchive get archive=>widget.previewArchive??const WorkerCloudArchive();

  Future<void> saveCloudArchive([BackupRecord? existing]) async {
    final confirmed=await confirm(existing==null?'新建云备份？':'更新现有备份？',
      existing==null?'将当前完整账本保存为一份新的备份。':
        '将用当前完整账本替换 ${backupLabel(existing)}。');
    if(!confirmed||!mounted)return;
    await action(()async{
      final bytes=LedgerWorkbook.encode(await widget.db.fullSnapshot());
      // Reject an unreadable export before it can overwrite a restorable copy.
      LedgerWorkbook.decode(bytes);
      final receipt=await archive.save(bytes,existing:existing);
      final message=existing==null?'已新建备份':'已更新现有备份';
      if(mounted)setState(()=>lastCloudBackupId=receipt.id);
      try{await widget.db.setPreference('cloud_last_cloudflare_id',receipt.id);}catch(_){/* receipt remains confirmed */}
      await recordCloudActivity(BackupProvider.cloudflare,'$message · ${backupLabel(receipt)}');
      notice(message);
    });
  }

  String backupLabel(BackupRecord backup){
    final time=backup.modifiedAt.toLocal().toString().substring(0,19);
    final id=backup.id=='latest'?'旧版最新备份':backup.id.substring(max(0,backup.id.length-6));
    return '$time · $id';
  }

  Future<BackupRecord?> pickCloudBackup(List<BackupRecord> records,String title) =>
    showGlassDialog<BackupRecord>(context:context,builder:(c)=>SimpleDialog(title:Text(title),children:[
      if(records.isEmpty)const SimpleDialogOption(child:Text('还没有备份')),
      for(final backup in records)SimpleDialogOption(onPressed:()=>Navigator.pop(c,backup),child:Text(backupLabel(backup))),
    ]));

  Future<List<BackupRecord>?> listCloudBackups() async {
    List<BackupRecord>? records;
    UnsupportedError? unsupported;
    await action(()async{
      try{
        records=(await archive.list()).toList()..sort((a,b)=>b.modifiedAt.compareTo(a.modifiedAt));
      }on UnsupportedError catch(e){
        unsupported=e;
      }
    });
    if(mounted&&unsupported!=null)await showGlassDialog<void>(context:context,builder:(dialog)=>AlertDialog(
      title:const Text('云备份服务需要升级'),content:Text(unsupported!.message??''),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('知道了'))],
    ));
    return records;
  }

  Future<void> openCloudBackup() async {
    final records=await listCloudBackups();
    if(!mounted||records==null)return;
    final recent=records.isNotEmpty&&(records.length==1||records.first.modifiedAt.isAfter(records[1].modifiedAt))
      ?records.first:null;
    final previous=records.where((item)=>item.id==lastCloudBackupId).firstOrNull;
    final target=previous??recent;
    final choice=await showGlassDialog<_CloudBackupChoice>(context:context,builder:(dialog)=>SimpleDialog(
      title:const Text('Cloudflare 备份'),children:[
        if(records.isEmpty)const SimpleDialogOption(child:Text('还没有备份，可新建第一份。')),
        if(target!=null)SimpleDialogOption(onPressed:()=>Navigator.pop(dialog,_CloudBackupChoice.updateLatest),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(previous!=null&&previous!=recent?'更新上次备份':'更新最近备份',style:const TextStyle(fontWeight:FontWeight.w600)),Text(backupLabel(target)),
          ])),
        if(records.isNotEmpty&&(target==null||records.length>1))
          SimpleDialogOption(onPressed:()=>Navigator.pop(dialog,_CloudBackupChoice.chooseExisting),
            child:Text(target==null?'选择要更新的备份':'选择其他备份')),
        SimpleDialogOption(onPressed:()=>Navigator.pop(dialog,_CloudBackupChoice.create),child:const Text('新建备份')),
      ],
    ));
    if(!mounted)return;
    if(choice==_CloudBackupChoice.create){await saveCloudArchive();return;}
    final picked=switch(choice){
      _CloudBackupChoice.updateLatest=>target,
      _CloudBackupChoice.chooseExisting=>await pickCloudBackup(records,'选择要更新的备份'),
      _=>null,
    };
    if(mounted&&picked!=null)await saveCloudArchive(picked);
  }

  Future<void> restoreCloudArchive() async {
    final records=await listCloudBackups();
    if(!mounted||records==null)return;
    final record=await pickCloudBackup(records,'选择要恢复的备份');
    if(mounted&&record!=null)await action(()async{await restore(await archive.restore(record));});
  }

  Future<void> uploadCloud(BackupProvider p)async{
    if(!cloudSelection.enabled.contains(p)||busy)return;
    if(!await confirm('上传新备份到 ${p.label}？',androidCloud?
      '请在${p.label}中确认账号和上传。':
      '请在系统分享菜单中选择${p.label}并确认上传。'))return;
    await action(()async{
      final bytes=LedgerWorkbook.encode(await widget.db.fullSnapshot());
      if(bytes.isEmpty||bytes.length>DriveBackup.maxSize)throw StateError('备份文件为空或超过20 MB');
      if(androidCloud){
        final name='bookee-${DateTime.now().millisecondsSinceEpoch}.xlsx';
        await DriveBackup.send(p,bytes,name);
        await recordCloudActivity(p,'上传待确认');
      }else if(AppUpdater.isIOS){
        final name='bookee-${DateTime.now().millisecondsSinceEpoch}.xlsx';
        final result=await Share.shareXFiles([XFile.fromData(bytes,mimeType:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',name:name)],
          fileNameOverrides:[name],sharePositionOrigin:shareOrigin);
        if(result.status!=ShareResultStatus.dismissed){
          await recordCloudActivity(p,'目标及上传待确认');
        }
      }else{throw UnsupportedError('当前平台不支持云盘备份');}
    });
  }
  Future<void> restoreCloud(BackupProvider p)async{
    if(!cloudSelection.enabled.contains(p)||busy)return;
    if(p==BackupProvider.cloudflare){await action(()async{await restore(await CloudBackup.download());});return;}
    if(!await confirm('从 ${p.label} 恢复？',androidCloud?
      '在文件选择器侧栏进入${p.label}，选择备份文件。不会接受本机或其他云盘文件。':
      '在「文件」中选择${p.label}中的备份文件；系统不提供来源验证，请自行核对。'))return;
    if(androidCloud){await action(()async{final bytes=await DriveBackup.read(p);if(bytes!=null)await restore(bytes);});}
    else if(AppUpdater.isIOS){await importWorkbook();}
  }
  Widget cloudProviderRow(BackupProvider p){
    final enabled=cloudSelection.enabled.contains(p);
    final available=cloudAvailable[p];
    final canUse=p.isDrive?(androidCloud?available==true:AppUpdater.isIOS):cloudConfigured;
    final status=switch(p){
      BackupProvider.cloudflare=>cloudConfigured?'已配置连接':'未配置连接',
      _ when androidCloud=>switch(available){
        null=>'正在检测云盘应用',
        true=>'云盘已安装',
        false=>'未安装云盘应用',
      },
      _=>null,
    };
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      SwitchListTile(key:ValueKey('cloud-provider-${p.name}'),contentPadding:EdgeInsets.zero,
        secondary:Icon(p.isDrive?Icons.cloud_outlined:Icons.dns_outlined),
        title:Text(p.label),subtitle:status==null?null:Text(status),value:enabled,
        onChanged:busy||!cloudLoaded?null:(v)=>enableCloud(p,v)),
      if(enabled)...[
        if(cloudActivity[p]!=null)Padding(padding:const EdgeInsets.only(left:4,bottom:4),
          child:Text(cloudActivity[p]!,style:Theme.of(context).textTheme.bodySmall)),
        Wrap(spacing:4,runSpacing:0,children:[
          TextButton(onPressed:busy?null:(p.isDrive?()=>openDrive(p):configureCloudflare),child:Text(p.isDrive?'打开云盘':'配置连接')),
          if(p.isDrive)...[
            TextButton(onPressed:busy||!canUse?null:()=>uploadCloud(p),child:const Text('上传新文件')),
            TextButton(onPressed:busy||!canUse?null:()=>restoreCloud(p),child:const Text('恢复')),
          ]else...[
            ...cloudArchiveActions(canUse),
            TextButton(onPressed:busy||!canUse?null:()=>restoreCloud(p),child:const Text('恢复旧版最新备份')),
          ],
        ]),
      ],
    ]);
  }
  List<Widget> cloudArchiveActions(bool canUse)=>[
    FilledButton.icon(key:const ValueKey('open-cloud-backup'),onPressed:busy||!canUse?null:openCloudBackup,
      icon:const Icon(Icons.backup_outlined),label:const Text('备份')),
    TextButton(onPressed:busy||!canUse?null:restoreCloudArchive,child:const Text('恢复备份')),
  ];
  UpdateManifest? cachedUpdate;
  Future<void> loadUpdateCache()async{
    if(!AppUpdater.supported)return;
    try{final cached=await AppUpdater.cached();if(mounted)setState(()=>cachedUpdate=cached);}catch(_){/* optional cache */}
  }
  Future<void> checkUpdate() async => action(()async {
    final manifest=await AppUpdater.check();
    if(manifest==null||!manifest.newerThan(await AppUpdater.installedCode())){
      await loadUpdateCache();notice(manifest==null?'暂无可安装的新版本':'当前已是最新版本');return;
    }
    if(!mounted)return;
    setState(()=>updateProgress=0);
    await AppUpdater.cacheUpdate(manifest,onProgress:(value){if(mounted)setState(()=>updateProgress=value);});
    if(!mounted)return;
    setState(()=>cachedUpdate=manifest);
    final ok=await confirm('新版本 ${manifest.version} 已缓存',
      '安装包已通过 SHA-256 校验，以后可从「安装已缓存版本」继续安装，无需重新下载。建议先备份数据。');
    if(ok)await _installCached();
    else notice('更新包已缓存');
  });
  Future<void> _installCached()async{
    final status=await AppUpdater.installCached(shareOrigin:shareOrigin);
    if(status=='permission_required'){notice('请允许本应用安装未知应用，返回后点击安装已缓存版本');}
    else if(status=='installer_opened'){notice('已打开 Android 安装确认页面');}
    else if(status=='ios_shared'){notice('请在 SideStore 完成安装；不要卸载旧版');}
  }
  Future<void> installCached()=>action(_installCached);
  Future<void> clearUpdateCache()=>action(()async{
    await AppUpdater.clearCache();if(mounted)setState(()=>cachedUpdate=null);notice('已清除更新缓存');
  });
  double? updateProgress;

  @override
  Widget build(BuildContext context) {
    final theme=Theme.of(context);
    final dark=theme.brightness==Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:(dark?SystemUiOverlayStyle.light:SystemUiOverlayStyle.dark).copyWith(
        statusBarColor:Colors.transparent,systemNavigationBarColor:theme.scaffoldBackgroundColor,
        systemNavigationBarIconBrightness:dark?Brightness.light:Brightness.dark),
      child:GlassBackdrop(child:Scaffold(backgroundColor:Colors.transparent,
      body:CurrencyScope(code:data?.baseCurrency??'CNY',child:TotalsVisibility(hidden:hideTotals,child:SafeArea(bottom:false,child:data==null
        ? Center(child:error==null?const CircularProgressIndicator():Text('读取失败：$error'))
        : ScrollConfiguration(
            behavior:const _TabSwipeScrollBehavior(),
            child:NotificationListener<ScrollStartNotification>(
              onNotification:(notification){
                if(notification.depth==0&&_pageController.hasClients){
                  _dragStartPage=_pageController.page?.round()??page.index;
                }
                return false;
              },
              child:PageView(
                key:const ValueKey('home-page-view'),
                controller:_pageController,
                pageSnapping:false,
                physics:_TabPageScrollPhysics(dragStartPage:()=>_dragStartPage),
                onPageChanged:_onPageChanged,
                children:[
                  _KeepAlivePage(
                    key:const ValueKey('keep-alive-entry'),
                    child:ClipRect(key:const ValueKey('entry-tab-content'),child:Stack(fit:StackFit.expand,children:[
                      Listener(onPointerDown:(_)=>openEntryCue(),child:Editor(data!,LedgerService(widget.db),
                        key:ValueKey('entry-${widget.db.active}'),onSubmit:submitEntry,
                        feedback:(cue){openEntryCue();entryCue(cue);},
                        onSaveGesture:(){if(soundEnabled)widget.unlockAudio?.call();})),
                      if(page==_HomeTab.entry&&celebrating)Positioned.fill(child:Celebration(
                        key:ValueKey('celebration-$celebration'),reducedMotion:MediaQuery.of(context).disableAnimations,
                        onEnd:(){if(mounted)setState(()=>celebrating=false);},
                      )),
                    ])),
                  ),
                  _KeepAlivePage(
                    key:const ValueKey('keep-alive-records'),
                    child:RecordsPane(data!,key:ValueKey(recordScope),initialType:recordType,initialCategory:recordCategory,initialPeriod:recordPeriod,
                      onEdit:edit,onDelete:delete,onToggleTotals:()=>toggleTotals(!hideTotals)),
                  ),
                  _KeepAlivePage(
                    key:const ValueKey('keep-alive-overview'),
                    child:overview(),
                  ),
                  _KeepAlivePage(
                    key:const ValueKey('keep-alive-other'),
                    child:OtherPane(data!,assetTotals:assetTotals,onAssets:busy?null:editAssets,
                      onProviders:busy?null:configureMarketProviders,
                      onRefresh:busy||(data!.holdings?.isEmpty??true)?null:refreshHoldings,
                      refreshingMarket:refreshingHoldings,
                      onSave:(b)=>action(()async{await widget.db.saveBudget(b);await _load();notice('预算已保存');}),
                      onDelete:(b)async{if(await confirm('删除预算？','仅移除预算，不影响账单。'))await action(()async{
                        await widget.db.removeBudget(b.month,b.category);await _load();notice('预算已删除');});},
                      onSaveAnnual:(b)=>action(()async{await widget.db.saveAnnualBudget(b);await _load();notice('预算已保存');}),
                      onDeleteAnnual:(b)async{if(await confirm('删除预算？','仅移除预算，不影响账单。'))await action(()async{
                        await widget.db.removeAnnualBudget(b.year,b.category);await _load();notice('预算已删除');});}),
                  ),
                  _KeepAlivePage(
                    key:const ValueKey('keep-alive-settings'),
                    child:settings(),
                  ),
                ],
              ),
            ),
          )))),
      bottomNavigationBar:GlassPanel(margin:const EdgeInsets.fromLTRB(8,0,8,3),radius:28,
        child:BookeeBottomNav(
          selectedIndex:page.index,
          pageController:_pageController,
          onSelected:(v)=>selectTab(_HomeTab.values[v]),
        )),
      )));
  }

  Future<void> editAssets(AssetProject? initial) async {
    final ledger=data!;
    final project=initial??await _pickAssetProject(context);
    if(!mounted||project==null)return;
    final next=await showGlassDialog<_AssetChange>(context:context,builder:(_)=>_AssetEntryDialog(
      assetTotals,ledger.holdings??[],ledger.baseCurrency,project:project,
      refresh:(symbol,base)=>(widget.previewMarket??(s,b)=>MarketPrices.refresh(s,b,store:widget.db,secrets:_mdpSecrets))(symbol,base),
    ));
    if(next==null||!mounted)return;
    await action(()async{
      if(next.totals case final totals?)await LedgerService(widget.db).saveAssetTotals(totals);
      if(next.holdings case final holdings?)await widget.db.saveHoldings(holdings);
      await _load();
      notice('资产已保存');
    });
  }

  Future<void> configureMarketProviders() async {
    final preview=widget.previewMarket!=null;
    MdpSettings current=MdpSettings.defaults;
    var hasKey=false;
    try{
      current=await MarketPrices.loadPersonalSettings(widget.db,secrets:_mdpSecrets);
      hasKey=await MarketPrices.hasEodhdKey(secrets:_mdpSecrets);
    }catch(_){notice('无法读取本机行情配置');return;}
    if(!mounted)return;
    final result=await showGlassDialog<(CryptoQuotes,String?)>(context:context,builder:(_)=>
      _MarketProvidersDialog(current.cryptoProvider,hasKey:hasKey,preview:preview,
        onClearKey:()=>MarketPrices.clearEodhdKey(secrets:_mdpSecrets)));
    if(result==null||!mounted)return;
    await action(()async{
      await MarketPrices.savePersonalSettings(widget.db,MdpSettings(cryptoProvider:result.$1),secrets:_mdpSecrets);
      if(result.$2 case final key?)await MarketPrices.setEodhdKey(key,secrets:_mdpSecrets);
      await _load();
    });
  }

  bool refreshingHoldings=false;

  Future<void> refreshHoldings() => action(()async{
    final ledger=data!;
    final holdings=ledger.holdings??<MarketHolding>[];
    if(holdings.isEmpty)return;
    setState(()=>refreshingHoldings=true);
    final refreshed=<MarketHolding>[];
    var updated=0,missingKey=0,older=0,failed=0;
    try{
      final fetch=widget.previewMarket??(MarketSymbol s,String b)=>MarketPrices.refresh(s,b,store:widget.db,secrets:_mdpSecrets);
      final canFetchUsQuotes=widget.previewMarket!=null||!holdings.any((item)=>item.symbol.usesEodhd)||await MarketPrices.hasEodhdKey(secrets:_mdpSecrets);
      for(final item in holdings){
        if(item.symbol.usesEodhd&&!canFetchUsQuotes){
          refreshed.add(item);missingKey++;continue;
        }
        try{
          final mark=await fetch(item.symbol,ledger.baseCurrency);
          if(item.mark!=null&&mark.quote.asOf.isBefore(item.mark!.quote.asOf)){
            refreshed.add(item);older++;continue;
          }
          refreshed.add(MarketHolding(item.symbol,item.quantity,mark:mark));
          updated++;
        }catch(_){
          refreshed.add(item);failed++;
        }
      }
      if(!mounted)return;
      await widget.db.saveHoldings(refreshed);
      await _load();
      if(updated==holdings.length){
        notice('已更新 $updated 项行情');
      }else if(missingKey>0&&updated==0&&failed==0&&older==0){
        notice('请在 MDP 配置 EODHD 密钥以更新美股行情');
      }else if(failed>0&&updated==0&&older==0){
        notice('报价更新失败，已保留原有估值');
      }else{
        final parts=<String>[
          if(updated>0)'已更新 $updated 项',
          if(missingKey>0)'$missingKey 项需配置 EODHD 密钥',
          if(older>0)'$older 项保留较新报价',
          if(failed>0)'$failed 项更新失败',
        ];
        notice(parts.join('，'));
      }
    }finally{if(mounted)setState(()=>refreshingHoldings=false);}
  });

  void openBill(LedgerPeriod p){
    recordCategory='';recordType='';recordPeriod=p;recordScope++;
    selectTab(_HomeTab.records);
  }

  void setDailyMonth(DateTime nextMonth,LedgerSnapshot s){
    final normalized=DateTime(nextMonth.year,nextMonth.month);
    if(normalized.year<1900||normalized.year>2200)return;
    setState((){
      dailyMonth=normalized;
      if(dayAnalysisDate.year!=normalized.year||dayAnalysisDate.month!=normalized.month){
        final now=DateTime.now();
        if(now.year==normalized.year&&now.month==normalized.month){
          dayAnalysisDate=DateTime(now.year,now.month,now.day);
        }else{
          final prefix=monthKey(normalized);
          final matching=s.entries.where((e)=>e.date.startsWith('$prefix-')).map((e)=>e.date).toList()..sort();
          dayAnalysisDate=matching.isNotEmpty?DateTime.parse(matching.last):DateTime(normalized.year,normalized.month,1);
        }
      }
    });
  }

  void setMonthBillYear(int nextYear,LedgerSnapshot s){
    if(nextYear<1900||nextYear>2200)return;
    setState((){
      monthBillYear=nextYear;
      if(monthAnalysisDate.year!=nextYear){
        final now=DateTime.now();
        if(now.year==nextYear){
          monthAnalysisDate=DateTime(now.year,now.month,1);
        }else{
          final rows=monthBills(s,nextYear);
          monthAnalysisDate=rows.isNotEmpty
            ? DateTime(nextYear,rows.first.period.anchor.month,1)
            : DateTime(nextYear,monthAnalysisDate.month,1);
        }
      }
    });
  }

  void shiftOverviewPeriod(int delta){
    setState((){
      if(billMode=='day'){
        final next=DateTime(dayAnalysisDate.year,dayAnalysisDate.month,dayAnalysisDate.day+delta);
        if(next.year<1900||next.year>2200)return;
        dayAnalysisDate=next;
        dailyMonth=DateTime(next.year,next.month);
      }else if(billMode=='month'){
        final next=DateTime(monthAnalysisDate.year,monthAnalysisDate.month+delta,1);
        if(next.year<1900||next.year>2200)return;
        monthAnalysisDate=next;
        monthBillYear=next.year;
      }else{
        annualBillYear=(annualBillYear+delta).clamp(1900,2200);
      }
    });
  }

  Widget billContent(LedgerSnapshot s){
    final now=DateTime.now();
    final datedYears=s.entries.map((e)=>DateTime.parse(e.date).year).toSet();
    List<int> choices(int selected)=><int>{now.year,selected,...datedYears}.toList()..sort((a,b)=>b.compareTo(a));
    if(billMode=='day'){
      final date=dailyMonth;
      return Column(key:const ValueKey('daily-bills'),crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          IconButton(tooltip:'日账单上一月',onPressed:date.year==1900&&date.month==1?null:()=>setDailyMonth(DateTime(date.year,date.month-1),s),icon:const Icon(Icons.chevron_left)),
          Flexible(child:CompactChoice<int>(value:date.year,values:choices(date.year),label:(v)=>'$v年',onChange:(v)=>setDailyMonth(DateTime(v,date.month),s))),
          const SizedBox(width:5),
          Flexible(child:CompactChoice<int>(value:date.month,values:List.generate(12,(i)=>i+1),label:(v)=>'$v月',onChange:(v)=>setDailyMonth(DateTime(date.year,v),s))),
          IconButton(tooltip:'日账单下一月',onPressed:date.year==2200&&date.month==12?null:()=>setDailyMonth(DateTime(date.year,date.month+1),s),icon:const Icon(Icons.chevron_right)),
        ]),
        const SizedBox(height:6),
        DailyBillCalendar(s,month:date,onSelect:openBill),
      ]);
    }
    if(billMode=='month'){
      final year=monthBillYear;
      final rows=monthBills(s,year);
      return Column(key:const ValueKey('monthly-bills'),crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          IconButton(tooltip:'月账单上一年',onPressed:year>1900?()=>setMonthBillYear(year-1,s):null,icon:const Icon(Icons.chevron_left)),
          CompactChoice<int>(key:const ValueKey('bill-year'),value:year,values:<int>{...choices(year),...billYears(s)}.toList()..sort((a,b)=>b.compareTo(a)),
            label:(v)=>'$v年',onChange:(v)=>setMonthBillYear(v,s)),
          IconButton(tooltip:'月账单下一年',onPressed:year<2200?()=>setMonthBillYear(year+1,s):null,icon:const Icon(Icons.chevron_right)),
        ]),
        const SizedBox(height:6),
        BillTable(annual:false,rows:rows,onSelect:openBill),
      ]);
    }
    final year=annualBillYear;
    final years=<int>{now.year,year,...billYears(s)}.toList()..sort((a,b)=>b.compareTo(a));
    return Column(key:const ValueKey('annual-bills'),crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      BillBalanceCard(year:year,years:years,onYearChanged:(v)=>setState(()=>annualBillYear=v),
        flow:cashFlowForPeriod(s,LedgerPeriod('年',DateTime(year))),undated:undatedExpenseForYear(s,year)),
      const SizedBox(height:12),
      BillTable(annual:true,rows:yearBills(s),onSelect:openBill),
    ]);
  }

  Widget overview(){
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,6,16,0),child:SegmentedButton<String>(
        key:const ValueKey('overview-period-selector'),segments:const [
        ButtonSegment(value:'day',label:Text('日账单')),
        ButtonSegment(value:'month',label:Text('月账单')),
        ButtonSegment(value:'year',label:Text('年账单')),
      ],selected:{billMode},showSelectedIcon:false,onSelectionChanged:(v)=>setState(()=>billMode=v.first))),
      Expanded(child:overviewContent(data!)),
    ]);
  }

  Widget overviewContent(LedgerSnapshot s){
    final activePeriod=activeOverviewPeriod;
    final sums=totalsFor(s,activePeriod,type);
    final rows=sums.entries.toList()..sort((a,b)=>b.value.compareTo(a.value));
    final total=rows.fold<int>(0,(n,e)=>n+e.value);
    final other=s.history.any((h)=>h.year==activePeriod.anchor.year);
    final canPrev=switch(billMode){
      'day'=>!(dayAnalysisDate.year==1900&&dayAnalysisDate.month==1&&dayAnalysisDate.day==1),
      'month'=>!(monthAnalysisDate.year==1900&&monthAnalysisDate.month==1),
      _=>annualBillYear>1900,
    };
    final canNext=switch(billMode){
      'day'=>!(dayAnalysisDate.year==2200&&dayAnalysisDate.month==12&&dayAnalysisDate.day==31),
      'month'=>!(monthAnalysisDate.year==2200&&monthAnalysisDate.month==12),
      _=>annualBillYear<2200,
    };
    String emptyTrend='暂无带日期的记录';
    String? trendFootnote;
    if(activePeriod.kind=='日'){
      final dayEntries=filterEntries(s.entries,type:type,period:activePeriod);
      final untimed=dayEntries.where((e)=>e.time==null).length;
      emptyTrend=untimed>0?'该日历史记录无整点时间':'本日暂无记录';
      if(untimed>0&&untimed<dayEntries.length){
        trendFootnote='未记录时间的历史明细不计入分时趋势';
      }
    }
    return ListView(key:ValueKey('overview-content-$billMode'),primary:false,
      padding:const EdgeInsets.fromLTRB(16,10,16,100),children:[
      billContent(s),
      const SizedBox(height:20),
      SegmentedButton<String>(segments:const [
        ButtonSegment(value:'expense',label:Text('支出')),
        ButtonSegment(value:'income',label:Text('收入'))],
        selected:{type},onSelectionChanged:(v)=>setState(()=>type=v.first),showSelectedIcon:false),
      Row(children:[
        IconButton(tooltip:'上一周期',onPressed:canPrev?()=>shiftOverviewPeriod(-1):null,icon:const Icon(Icons.chevron_left)),
        Expanded(child:Text(activePeriod.label,key:const ValueKey('overview-active-period'),textAlign:TextAlign.center,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600))),
        IconButton(tooltip:'下一周期',onPressed:canNext?()=>shiftOverviewPeriod(1):null,icon:const Icon(Icons.chevron_right)),
      ]),
      if(other&&type=='expense') Padding(padding:const EdgeInsets.fromLTRB(2,0,2,4),child:Text(
        activePeriod.kind=='年'?'趋势仅使用有日期的明细，分类统计包含历史汇总。':'原账本年度汇总不拆分到月份或单日。',
        style:const TextStyle(fontSize:12))),
      const SizedBox(height:12),
      Row(children:[
        for(final v in [false,true])Expanded(child:TextButton(
          style:TextButton.styleFrom(backgroundColor:showDistribution==v?Theme.of(context).colorScheme.primaryContainer:Colors.transparent),
          onPressed:()=>setState(()=>showDistribution=v),child:Text(v?'占比':'趋势',
            style:TextStyle(fontWeight:showDistribution==v?FontWeight.w700:FontWeight.w400)))),
      ]),
      if(showDistribution&&total>0)DistributionRing(rows,total),
      if(showDistribution&&total==0)const Empty(icon:Icons.donut_large,text:'本周期没有可展示的分类数据'),
      if(!showDistribution)TrendBars(trendFor(s,activePeriod,type),emptyMessage:emptyTrend,footnote:trendFootnote),
      Padding(padding:const EdgeInsets.fromLTRB(2,20,2,10),child:Row(children:[
        const Expanded(child:Text('分类统计',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
        Text('按金额排序',style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:12)),
      ])),
      if(rows.isEmpty) const Empty(icon:Icons.bar_chart_rounded,text:'本周期还没有记录。可在设置页导入 Excel 或直接记一笔。'),
      for(final row in rows) InkWell(onTap:(){
        recordCategory=row.key;recordType=type;recordPeriod=activePeriod;recordScope++;
        selectTab(_HomeTab.records);
      },borderRadius:BorderRadius.circular(16),child:CategoryRow(name:row.key,icon:s.icon(type,row.key),cents:row.value,percent:row.value/total*100,max:rows.first.value)),
    ]);
  }

  static const iosSource='https://github.com/Flo-Ari/bookee/releases/latest/download/sidestore.json';
  Future<void> openIOSLink(Uri uri)async{
    try {
      if(!await launchUrl(uri,mode:LaunchMode.externalApplication))notice('未能打开，请手动打开对应应用');
    }catch(_){notice('未能打开，请手动打开对应应用');}
  }
  Future<void> renewalGuide()async{
    await showGlassDialog<void>(context:context,builder:(dialog)=>AlertDialog(
      title:const Text('续签与更新'),
      content:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        const Text('每日自动续签',style:TextStyle(fontWeight:FontWeight.w700)),
        const SizedBox(height:6),
        const Text('快捷指令 → 自动化 → 每天固定时间，选立即运行。连接 LocalDevVPN、等待 5 秒、执行 SideStore 的 Refresh All Apps。建议先在 Wi-Fi 环境手动测试。'),
        const SizedBox(height:12),
        const Text('失败提醒',style:TextStyle(fontWeight:FontWeight.w700)),
        const SizedBox(height:6),
        const Text('开启快捷指令与 SideStore 通知。续签动作后添加成功通知，并设置独立的每日检查提醒；如果没有成功通知，到 SideStore 查看剩余天数。失败时检查 Wi-Fi、VPN 后手动刷新全部。SideStore 若已过期，用电脑重新安装，不要删除账本。'),
        const SizedBox(height:12),
        const Text('bookee 无法直接读取签名有效期或替其他应用续签。请以 SideStore 显示的状态为准。',style:TextStyle(fontSize:12)),
        const SizedBox(height:8),
        TextButton.icon(onPressed:()=>openIOSLink(Uri.parse('shortcuts://')),icon:const Icon(Icons.auto_awesome_outlined),label:const Text('打开快捷指令')),
        TextButton.icon(onPressed:()async{
          await Clipboard.setData(const ClipboardData(text:iosSource));
          notice('已复制软件源，可在 SideStore 的 Sources 中添加');
        },icon:const Icon(Icons.copy),label:const Text('复制 bookee 软件源')),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('关闭'))]));
  }

  Future<void> manageBooks()async{
    if(data==null||busy)return;
    final selected=await showGlassSheet<String>(context:context,showDragHandle:true,isScrollControlled:true,
      builder:(sheet)=>SafeArea(child:BookPicker(books,widget.db.active,onName:(b)=>Navigator.pop(sheet,'rename:${b.id}'),onDelete:(b)=>Navigator.pop(sheet,'delete:${b.id}'))));
    if(selected==null||!mounted)return;
    if(selected=='create'||selected.startsWith('rename:')){
      final id=selected=='create'?null:selected.substring(7);
      BookTemplate? template;
      if(id==null){
        template=await showGlassSheet<BookTemplate>(context:context,showDragHandle:true,isScrollControlled:true,
          builder:(_)=>const SafeArea(child:BookTemplatePicker()));
        if(template==null||!mounted)return;
      }
      final existing=id==null?null:books.firstWhere((b)=>b.id==id).name;
      final name=await showGlassDialog<String>(context:context,builder:(_)=>BookNameDialog(existing,
        suggested:template?.id=='custom'?null:template?.name));

      if(name==null)return;
      await action(()async{if(id==null){await widget.db.create(name,template:template);}else{await widget.db.rename(id,name);}recordScope++;await _load();});
    }else if(selected.startsWith('delete:')){
      final id=selected.substring(7),book=books.firstWhere((b)=>b.id==id);
      if(await confirm('删除「${book.name}」？','将移除此账本及其全部明细、预算、资产和定时规则；请先备份。')){
        await action(()async{await widget.db.deleteBook(id);recordScope++;await _load();});
      }
    }else{
      await action(()async{await widget.db.select(selected);recordType='';recordCategory='';recordPeriod=null;recordScope++;await _load();});
    }
  }
  Future<void> manageRecurring() async {
    if(data==null||busy)return;
    await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>RecurringPage(widget.db)));
    await _load();
  }

  Future<void> chooseBaseCurrency()async{
    final snapshot=data;
    if(snapshot==null||busy)return;
    if(snapshot.hasMoneyData){notice('已有金额数据，不能更改基础货币。请新建账本后设置。');return;}
    final selected=await showGlassDialog<String>(context:context,builder:(_)=>CurrencyPicker(snapshot.baseCurrency));
    if(selected==null||selected==snapshot.baseCurrency||!mounted)return;
    await action(()async{await widget.db.setBaseCurrency(selected);await _load();});
  }
  late final _settingsFeedback=SettingsFeedback(widget.db,widget.feedbackTransport);
  bool _feedbackOpen=false;
  Future<void> openFeedback() async {
    if(_feedbackOpen)return;
    _feedbackOpen=true;
    try{
      await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FeedbackPage(_settingsFeedback)));
    }finally{
      _feedbackOpen=false;
    }
  }
  Widget settingsGroup(List<Widget> children)=>GlassPanel(padding:const EdgeInsets.fromLTRB(14,12,14,6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:children));
  Widget settings()=>ListView(key:const ValueKey('settings-list'),padding:const EdgeInsets.fromLTRB(18,10,18,30),children:[
    settingsGroup([const Text('外观',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
    ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.brightness_6_outlined),title:const Text('主题'),
      trailing:CompactChoice<ThemeMode>(value:widget.mode,values:ThemeMode.values,
        label:(v)=>switch(v){ThemeMode.system=>'跟随系统',ThemeMode.light=>'浅色',ThemeMode.dark=>'深色'},
        icon:(v)=>switch(v){ThemeMode.system=>Icons.brightness_auto,ThemeMode.light=>Icons.light_mode_outlined,ThemeMode.dark=>Icons.dark_mode_outlined},onChange:widget.onTheme)),
    SwitchListTile(contentPadding:EdgeInsets.zero,secondary:const Icon(Icons.visibility_off_outlined),title:const Text('隐藏总金额'),value:hideTotals,onChanged:toggleTotals),
    SwitchListTile(contentPadding:EdgeInsets.zero,secondary:const Icon(Icons.volume_up_outlined),title:const Text('记账音效'),
      subtitle:const Text('音量跟随设备媒体音量'),value:soundEnabled,onChanged:(v)=>action(()async{await widget.db.setPreference('entry_sound',v?'on':'off');if(mounted)setState(()=>soundEnabled=v);})),]),
    const SizedBox(height:12),
    settingsGroup([const Text('记账设置',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
      ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.notifications_outlined),title:const Text('定时提醒'),trailing:Row(mainAxisSize:MainAxisSize.min,children:[Text(reminderTime.isEmpty?'未开启':reminderTime),const Icon(Icons.chevron_right)]),onTap:busy?null:configureReminder),
      item(Icons.repeat,'定时记账',manageRecurring),
      item(Icons.book_outlined,'账本管理',manageBooks),
      ListTile(key:const ValueKey('base-currency-setting'),contentPadding:EdgeInsets.zero,leading:const Icon(Icons.currency_exchange),
        title:const Text('基础货币'),subtitle:Text(currencyTitle(data?.baseCurrency??'CNY')),
        trailing:const Icon(Icons.chevron_right),onTap:busy?null:chooseBaseCurrency),]),
    const SizedBox(height:12),
    settingsGroup([const Text('文件迁移',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
    item(Icons.file_upload_outlined,'导出数据',exportWorkbook),
    item(Icons.file_download_outlined,'导入数据',importWorkbook),]),
    const SizedBox(height:12),
    settingsGroup([item(Icons.feedback_outlined,'反馈',openFeedback)]),
    if(widget.previewArchive!=null)...[
      const SizedBox(height:12),settingsGroup([
        const Text('云备份 · 模拟数据',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
        if(cloudActivity[BackupProvider.cloudflare] case final status?)Text(status),
        Wrap(children:cloudArchiveActions(true)),
      ]),
    ],
    if(!kIsWeb&&widget.previewArchive==null)...[
      const SizedBox(height:12),settingsGroup([const Text('云备份',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
      Text(cloudLoaded?(cloudSelection.enabled.isEmpty?'未启用云备份':'已启用：${BackupProvider.values.where(cloudSelection.enabled.contains).map((p)=>p.label).join('、')}'):'正在读取配置',
        style:Theme.of(context).textTheme.bodySmall),
      for(final p in BackupProvider.values)cloudProviderRow(p),]),
      const SizedBox(height:12),settingsGroup([
      FutureBuilder<String>(future:AppUpdater.installedVersion(),builder:(c,s)=>Text('应用版本 ${s.data??''}',style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold))),
      item(Icons.system_update_alt,'检查更新',checkUpdate),
      if(cachedUpdate!=null)...[
        ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.download_done),title:const Text('安装已缓存版本'),
          subtitle:Text('v${cachedUpdate!.version} · ${(cachedUpdate!.size/1024/1024).toStringAsFixed(1)} MB'),
          trailing:const Icon(Icons.chevron_right),onTap:busy?null:installCached),
        item(Icons.delete_outline,'清除更新缓存',clearUpdateCache),
      ],
      if(AppUpdater.isIOS)item(Icons.autorenew,'续签与更新',renewalGuide),]),
    ],
    if(busy) LinearProgressIndicator(value:updateProgress),
  ]);
  Widget item(IconData icon,String title,VoidCallback f)=>ListTile(contentPadding:EdgeInsets.zero,
    leading:Icon(icon),title:Text(title),trailing:const Icon(Icons.chevron_right),onTap:busy?null:f);
}

class Empty extends StatelessWidget {
  final IconData icon;final String text;const Empty({super.key,required this.icon,required this.text});
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:35,horizontal:10),
    child:Column(children:[Icon(icon,size:38),const SizedBox(height:12),Text(text,textAlign:TextAlign.center,style:const TextStyle())]));
}

class CategoryRow extends StatelessWidget{
  final String name;final String? icon;final int cents,max;final double percent;
  const CategoryRow({super.key,required this.name,this.icon,required this.cents,required this.max,required this.percent});
  @override Widget build(BuildContext context)=>GlassPanel(blur:false,radius:16,margin:const EdgeInsets.only(bottom:7),
    padding:const EdgeInsets.fromLTRB(12,13,12,13),
    child:Row(children:[
      Container(width:43,height:43,decoration:BoxDecoration(color:Theme.of(context).colorScheme.primaryContainer,borderRadius:BorderRadius.circular(13)),
        child:Icon(iconFor(name,icon),color:Theme.of(context).colorScheme.onPrimaryContainer,size:23)),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Expanded(child:Text(name,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:15))),
          Text('${currencyMark(context)}${displayTotal(context,cents)}',style:const TextStyle(fontSize:15,fontWeight:FontWeight.w600))]),
        const SizedBox(height:8),Row(children:[Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(4),
          child:LinearProgressIndicator(minHeight:6,value:cents/max,backgroundColor:Theme.of(context).colorScheme.surfaceContainerHighest,color:Theme.of(context).colorScheme.primary))),
          const SizedBox(width:10),SizedBox(width:46,child:Text('${percent.toStringAsFixed(1)}%',textAlign:TextAlign.right,
            style:const TextStyle(fontSize:12)))]),
      ])),
    ]));
}

class BookeeBottomNav extends StatelessWidget {
  final int selectedIndex;
  final PageController pageController;
  final ValueChanged<int> onSelected;
  const BookeeBottomNav({
    super.key,
    required this.selectedIndex,
    required this.pageController,
    required this.onSelected,
  });

  static const _items = [
    (tab: _HomeTab.entry, icon: Icons.edit_note_outlined, selectedIcon: Icons.edit_note, label: '记账'),
    (tab: _HomeTab.records, icon: Icons.receipt_long_outlined, selectedIcon: Icons.receipt_long, label: '明细'),
    (tab: _HomeTab.overview, icon: Icons.insights_outlined, selectedIcon: Icons.insights, label: '概览'),
    (tab: _HomeTab.other, icon: Icons.widgets_outlined, selectedIcon: Icons.widgets, label: '其他'),
    (tab: _HomeTab.settings, icon: Icons.settings_outlined, selectedIcon: Icons.settings, label: '设置'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: AnimatedBuilder(
            animation: pageController,
            builder: (context, _) {
              final progress = (pageController.hasClients && pageController.position.hasContentDimensions
                      ? (pageController.page ?? selectedIndex.toDouble())
                      : selectedIndex.toDouble())
                  .clamp(0.0, (_items.length - 1).toDouble());
              return LayoutBuilder(
                builder: (context, constraints) {
                  final slotWidth = constraints.maxWidth / _items.length;
                  return Stack(
                    children: [
                      Positioned(
                        left: progress * slotWidth,
                        top: 0,
                        bottom: 0,
                        width: slotWidth,
                        child: DecoratedBox(
                          key: const ValueKey('bottom-nav-indicator'),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer.withValues(alpha: .72),
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < _items.length; i++)
                            Expanded(
                              child: Builder(builder: (context) {
                                final item = _items[i];
                                final t = (1.0 - (progress - i).abs()).clamp(0.0, 1.0);
                                final color = Color.lerp(scheme.onSurfaceVariant, scheme.onPrimaryContainer, t);
                                return Semantics(
                                  selected: i == selectedIndex,
                                  button: true,
                                  label: item.label,
                                  child: Material(
                                    type: MaterialType.transparency,
                                    child: InkWell(
                                      key: ValueKey('bottom-nav-tab-${item.tab.name}'),
                                      borderRadius: BorderRadius.circular(24),
                                      onTap: () => onSelected(i),
                                      child: Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(t > 0.5 ? item.selectedIcon : item.icon, size: 23, color: color),
                                            const SizedBox(height: 2),
                                            Text(
                                              item.label,
                                              maxLines: 1,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: t > 0.5 ? FontWeight.w700 : FontWeight.w500,
                                                color: color,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  final Widget child;
  const _KeepAlivePage({super.key, required this.child});
  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _TabSwipeScrollBehavior extends MaterialScrollBehavior {
  const _TabSwipeScrollBehavior();
  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class _TabPageScrollPhysics extends PageScrollPhysics {
  const _TabPageScrollPhysics({required this.dragStartPage, super.parent});
  final int Function() dragStartPage;

  @override
  _TabPageScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _TabPageScrollPhysics(dragStartPage: dragStartPage, parent: buildParent(ancestor));

  double _getPage(ScrollMetrics position) {
    if (position is PageMetrics) return position.page ?? 0.0;
    return position.viewportDimension > 0 ? position.pixels / position.viewportDimension : 0.0;
  }

  double _getPixels(ScrollMetrics position, double page) {
    if (position is PageMetrics) return page * position.viewportDimension * position.viewportFraction;
    return page * position.viewportDimension;
  }

  double _getTargetPixels(ScrollMetrics position, Tolerance tolerance, double velocity) {
    final currentPage = _getPage(position);
    final maxPage = position.viewportDimension > 0
        ? (position.maxScrollExtent / position.viewportDimension).roundToDouble()
        : 0.0;
    double target;
    if (velocity < -tolerance.velocity) {
      target = (currentPage - 0.5).roundToDouble();
    } else if (velocity > tolerance.velocity) {
      target = (currentPage + 0.5).roundToDouble();
    } else {
      final start = dragStartPage().toDouble();
      final delta = currentPage - start;
      if (delta >= 0.30) {
        target = delta >= 1.0 ? currentPage.roundToDouble() : start + 1.0;
      } else if (delta <= -0.30) {
        target = delta <= -1.0 ? currentPage.roundToDouble() : start - 1.0;
      } else {
        target = start;
      }
    }
    return _getPixels(position, target.clamp(0.0, maxPage));
  }

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final target = _getTargetPixels(position, tolerance, velocity);
    if (target != position.pixels) {
      return ScrollSpringSimulation(spring, position.pixels, target, velocity, tolerance: tolerance);
    }
    return null;
  }
}

