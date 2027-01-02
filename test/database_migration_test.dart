@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:bookee/database_native.dart';
import 'package:bookee/models.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/domain/market_holdings.dart';
import 'package:bookee/application/ledger_service.dart';
import 'package:bookee/application/book_store.dart';
import 'package:bookee/infrastructure/market_prices.dart';
import 'package:bookee/workbook.dart';

void main(){
  ffi.sqfliteFfiInit();
  databaseFactory=ffi.databaseFactoryFfi;
  test('持仓和手动金额在原 SQLite schema 上独立保存及恢复',()async{
    final dir=await Directory.systemTemp.createTemp('bookee-holdings');
    addTearDown(()=>dir.delete(recursive:true));
    final path='${dir.path}/test.db';
    final db=LedgerDatabase(databasePath:path);await db.open();
    final store=BookStore(db);await store.initialize();
    await LedgerService(store).saveAssetTotals(const AssetTotals(1000,200));
    await store.saveHoldings([MarketHolding(MarketSymbol.spy,'0.125')]);
    final bytes=LedgerWorkbook.encode(await store.fullSnapshot());
    await db.db.close();
    final reopened=LedgerDatabase(databasePath:path);await reopened.open();
    addTearDown(reopened.db.close);
    expect((await reopened.snapshot()).holdings!.single.quantity,'0.125');
    final restored=BookStore(reopened);await restored.initialize();
    await restored.saveHoldings([]);
    await restored.restoreLibrary(LedgerWorkbook.decode(bytes));
    expect((await restored.snapshot()).holdings!.single.symbol,MarketSymbol.spy);
    expect((await restored.snapshot()).assetTotals!.netCents,800);
  });
  test('旧手动合计与 USDT 项目分别保存，XLSX v9 恢复默认和独立账本',()async{
    final dir=await Directory.systemTemp.createTemp('bookee-asset-items');
    addTearDown(()=>dir.delete(recursive:true));
    final path='${dir.path}/test.db';
    final db=LedgerDatabase(databasePath:path);await db.open();
    await db.setPreference(AssetTotals.preferenceKey,'{"assets":1000,"liabilities":200}');
    final store=BookStore(db);await store.initialize();
    final legacy=(await store.snapshot()).assetTotals!;
    expect(legacy.balances,{ManualAsset.otherAsset:1000,ManualAsset.otherDebt:200});
    expect((await store.snapshot()).holdings,isNull);
    await LedgerService(store).saveAssetTotals(AssetTotals.fromItems({...legacy.balances,ManualAsset.liquid:500}));
    await store.saveHoldings([MarketHolding(MarketSymbol.usdt,'1.25')]);
    await store.create('独立项目');
    final book=store.active;
    await LedgerService(store).saveAssetTotals(AssetTotals.fromItems({ManualAsset.property:3000}));
    final bytes=LedgerWorkbook.encode(await store.fullSnapshot());
    await db.db.close();
    final reopened=LedgerDatabase(databasePath:path);await reopened.open();
    addTearDown(reopened.db.close);
    final next=BookStore(reopened);await next.initialize();
    expect(next.active,book);
    expect((await next.snapshot()).assetTotals!.items,{ManualAsset.property:3000});
    await next.restoreLibrary(LedgerWorkbook.decode(bytes));
    final root=await next.snapshot();
    expect(root.assetTotals!.netCents,1300);
    expect(root.assetTotals!.items![ManualAsset.liquid],500);
    expect(root.holdings!.single.quantity,'1.25');
    expect(root.books!.single.data.assetTotals!.items,{ManualAsset.property:3000});
  });
  test('账本基础货币跨 SQLite 重启，旧金额保持不变',()async{
    final dir=await Directory.systemTemp.createTemp('bookee-currency');
    try{
      final path='${dir.path}/test.db',db=LedgerDatabase(databasePath:path);
      await db.open();
      final store=BookStore(db);await store.initialize();
      await store.create('外币');await store.setBaseCurrency('USDC');
      final id=store.active;
      await store.save(const LedgerEntry(id:'stable',type:'expense',category:'餐饮',date:'2026-12-01',note:'',cents:1050));
      await db.db.close();
      final reopened=LedgerDatabase(databasePath:path);await reopened.open();
      final next=BookStore(reopened);await next.initialize();
      expect(next.active,id);expect((await next.snapshot()).baseCurrency,'USDC');
      expect((await next.snapshot()).entries.single.cents,1050);
      final backup=LedgerWorkbook.decode(LedgerWorkbook.encode(await next.fullSnapshot()));
      expect(backup.books!.single.data.baseCurrency,'USDC');
      await next.select('default');expect((await next.snapshot()).baseCurrency,'CNY');
      await reopened.db.close();
    }finally{await dir.delete(recursive:true);}
  });
  test('旧版 SQLite 升级保留交易和分类，预算跨重启保存和完整恢复',() async{
    final dir=await Directory.systemTemp.createTemp('pocket-ledger-migration');
    final path='${dir.path}/test.db';
    try{
      final old=await openDatabase(path,version:1,onCreate:(d,_)async{
        await d.execute("CREATE TABLE entries(id TEXT PRIMARY KEY,type TEXT NOT NULL,category TEXT NOT NULL,cents INTEGER NOT NULL,date TEXT NOT NULL,note TEXT NOT NULL)");
        await d.execute('CREATE TABLE history(year INTEGER NOT NULL,category TEXT NOT NULL,cents INTEGER NOT NULL,PRIMARY KEY(year,category))');
        await d.execute('CREATE TABLE categories(type TEXT NOT NULL,name TEXT NOT NULL,PRIMARY KEY(type,name))');
        await d.insert('entries',{'id':'legacy','type':'expense','category':'餐饮','cents':1234,'date':'2026-12-01','note':'旧账单'});
        await d.insert('history',{'year':2025,'category':'旅行','cents':11111});
        await d.insert('categories',{'type':'expense','name':'餐饮'});
      });
      await old.close();
      final db=LedgerDatabase(databasePath:path);
      await db.open();
      final initial=await db.snapshot();
      expect(await db.db.getVersion(),6);
      expect(initial.entries.single.note,'旧账单');
      expect(initial.entries.single.time,isNull);
      expect(initial.history.single.cents,11111);
      expect(initial.budgets,isEmpty);
      await db.saveBudget(const LedgerBudget('2026-12','',50000));
      await db.saveBudget(const LedgerBudget('2026-12','餐饮',10000));
      await db.saveAnnualBudget(const AnnualBudget(2026,'餐饮',200000));
      await LedgerService(db).saveAssetTotals(const AssetTotals(32500,4500));
      await db.db.close();
      final reopened=LedgerDatabase(databasePath:path);
      await reopened.open();
      final all=await reopened.snapshot();
      expect((await LedgerService(reopened).loadAssetTotals()).netCents,28000);
      expect(all.budgets.length,2);
      expect(all.annualBudgets!.single.cents,200000);
      expect(annualBudgetSpent(all,all.annualBudgets!.single),1234);
      expect(budgetSpent(all,all.budgets.first),1234);
      await reopened.removeBudget('2026-12','餐饮');
      expect((await reopened.snapshot()).budgets.length,1);
      await reopened.replace(all);
      expect((await reopened.snapshot()).budgets.length,2);
      expect((await reopened.snapshot()).entries.single.id,'legacy');
      final before=await reopened.snapshot();
      final order=before.categories['expense']!.reversed.toList();
      await reopened.reorderCategories('expense',order);
      await expectLater(reopened.reorderCategories('expense',['不存在']),throwsStateError);
      await reopened.db.close();
      final sorted=LedgerDatabase(databasePath:path);
      await sorted.open();
      final after=await sorted.snapshot();
      expect(after.categories['expense'],order);
      expect(after.entries.map((e)=>e.toMap()),before.entries.map((e)=>e.toMap()));
      expect(after.history.map((e)=>e.toMap()),before.history.map((e)=>e.toMap()));
      expect(after.budgets.map((e)=>e.toMap()),before.budgets.map((e)=>e.toMap()));
      expect(after.categoryIcons,before.categoryIcons);
      expect((await LedgerService(sorted).loadAssetTotals()).netCents,28000);
      final backup=LedgerWorkbook.decode(LedgerWorkbook.encode(after));
      await LedgerService(sorted).saveAssetTotals(AssetTotals.zero);
      await sorted.removeAnnualBudget(2026,'餐饮');
      await sorted.replace(backup);
      expect((await sorted.snapshot()).annualBudgets!.single.cents,200000);
      expect((await LedgerService(sorted).loadAssetTotals()).netCents,28000);
      await sorted.replace(LedgerSnapshot(after.history,after.entries,after.categories,budgets:after.budgets,categoryIcons:after.categoryIcons));
      expect((await LedgerService(sorted).loadAssetTotals()).netCents,28000);
      expect((await sorted.snapshot()).annualBudgets!.single.cents,200000);
      await sorted.db.close();
    }finally{await dir.delete(recursive:true);}
  });

  test('SQLite v5 preserves legacy rows, tags and preferences through v6 and reopen',()async{
    final dir=await Directory.systemTemp.createTemp('bookee-v5');
    addTearDown(()=>dir.delete(recursive:true));
    final path='${dir.path}/test.db';
    final old=await openDatabase(path,version:5,onCreate:(d,_)async{
      await d.execute("CREATE TABLE entries(id TEXT PRIMARY KEY,type TEXT NOT NULL,category TEXT NOT NULL,cents INTEGER NOT NULL,date TEXT NOT NULL,note TEXT NOT NULL,tags TEXT NOT NULL DEFAULT '[]')");
      await d.execute('CREATE TABLE history(year INTEGER NOT NULL,category TEXT NOT NULL,cents INTEGER NOT NULL,PRIMARY KEY(year,category))');
      await d.execute("CREATE TABLE categories(type TEXT NOT NULL,name TEXT NOT NULL,icon TEXT NOT NULL DEFAULT '',PRIMARY KEY(type,name))");
      await d.execute('CREATE TABLE preferences(key TEXT PRIMARY KEY,value TEXT NOT NULL)');
      await LedgerDatabase.createBudgets(d);
      await LedgerDatabase.createAnnualBudgets(d);
      await d.insert('entries',{'id':'legacy','type':'expense','category':'餐饮','date':'2026-12-01',
        'note':'保留','cents':1234,'tags':'["常用"]'});
      await d.insert('categories',{'type':'expense','name':'餐饮','icon':'meal'});
      await d.insert('preferences',{'key':'local_setting','value':'keep'});
    });
    final originalPreferences=await old.query('preferences');
    await old.close();

    final db=LedgerDatabase(databasePath:path);
    await db.open();
    expect(await db.db.getVersion(),6);
    final before=await db.snapshot();
    expect(before.entries.single.time,isNull);
    expect(before.entries.single.tags,['常用']);
    expect(before.entries.single.cents,1234);
    expect(before.icon('expense','餐饮'),'meal');
    expect(await db.db.query('preferences'),originalPreferences);

    final secrets=MemoryMdpSecretStore();
    await MarketPrices.setCryptoProvider(CryptoQuotes.coinbase,secrets:secrets);
    const settings=MdpSettings(cryptoProvider:CryptoQuotes.coinbase);
    expect(await MarketPrices.loadPersonalSettings(db,secrets:secrets),settings);
    expect(await db.preference(MdpSettings.preferenceKey),settings.encode());
    await db.save(const LedgerEntry(id:'timed',type:'expense',category:'餐饮',date:'2026-12-01',
      note:'新账单',cents:900,time:'09:17:28'));
    await db.db.close();

    final reopened=LedgerDatabase(databasePath:path);
    await reopened.open();
    addTearDown(reopened.db.close);
    final after=await reopened.snapshot();
    expect(after.entries.map((e)=>(e.id,e.time)),[('timed','09:17:28'),('legacy',null)]);
    expect(after.mdpSettings,settings);
    expect(await reopened.preference('local_setting'),'keep');
    await MarketPrices.setCryptoProvider(CryptoQuotes.coinMetrics,secrets:secrets);
    expect(await MarketPrices.loadPersonalSettings(reopened,secrets:secrets),settings);
  });

  test('XLSX v11 restores entry times and personal settings while v1–v10 preserve local settings',()async{
    final dir=await Directory.systemTemp.createTemp('bookee-v11');
    addTearDown(()=>dir.delete(recursive:true));
    final db=LedgerDatabase(databasePath:'${dir.path}/test.db');
    await db.open();
    addTearDown(db.db.close);
    final store=BookStore(db);
    final secrets=MemoryMdpSecretStore();
    const token='fixture-eodhd-secret-12345';
    const settings=MdpSettings(cryptoProvider:CryptoQuotes.coinbase);
    final legacy=await store.fullSnapshot();

    await MarketPrices.setEodhdKey(token,secrets:secrets);
    await MarketPrices.savePersonalSettings(store,settings,secrets:secrets);
    await store.save(const LedgerEntry(id:'root-timed',type:'expense',category:'餐饮',date:'2026-12-01',
      note:'',cents:100,time:'12:09:01',tags:['午餐']));
    await store.save(const LedgerEntry(id:'root-legacy',type:'expense',category:'交通',date:'2026-12-01',
      note:'',cents:200));
    await store.create('旅行账本');
    final secondary=store.active;
    await store.save(const LedgerEntry(id:'extra-timed',type:'expense',category:'餐饮',date:'2026-12-01',
      note:'',cents:300,time:'00:00:00'));
    await store.save(const LedgerEntry(id:'extra-legacy',type:'expense',category:'交通',date:'2026-12-01',
      note:'',cents:400));
    final bytes=LedgerWorkbook.encode(await store.fullSnapshot());
    final excel=Excel.decodeBytes(bytes);
    expect(excel['Meta'].rows[1][1]!.value.toString(),'11');
    expect(excel['Transactions'].rows.first.map((c)=>c!.value.toString()),
      ['id','type','category','amount_base','date','note','time']);
    expect(latin1.decode(bytes),isNot(contains(token)));
    for(final sheet in excel.tables.values){
      for(final row in sheet.rows){
        expect(row.map((c)=>c?.value.toString()).join(' '),isNot(contains(token)));
      }
    }
    final preferences=await db.db.query('preferences');
    expect(jsonEncode(preferences),isNot(contains(token)));
    expect(await secrets.read('personal_eodhd_key'),token);

    final decoded=LedgerWorkbook.decode(bytes);
    expect(decoded.mdpSettings,settings);
    expect({for(final e in decoded.entries)e.id:e.time},{'root-timed':'12:09:01','root-legacy':null});
    expect(decoded.entries.firstWhere((e)=>e.id=='root-timed').tags,['午餐']);
    expect({for(final e in decoded.books!.single.data.entries)e.id:e.time},
      {'extra-timed':'00:00:00','extra-legacy':null});
    await MarketPrices.savePersonalSettings(store,MdpSettings.defaults,secrets:secrets);
    await store.restoreLibrary(decoded);
    expect((await store.fullSnapshot()).mdpSettings,settings);
    await store.select(secondary);
    expect((await store.snapshot()).entries.firstWhere((e)=>e.id=='extra-timed').time,'00:00:00');
    expect(await MarketPrices.loadPersonalSettings(store,secrets:secrets),settings);

    final olderFiles=[
      for(var version=1;version<=5;version++)
        Excel.decodeBytes(LedgerWorkbook.encode(legacy))
          ..['Meta'].cell(CellIndex.indexByString('B2')).value=IntCellValue(version),
      Excel.decodeBytes(LedgerWorkbook.encode(copySnapshot(legacy,bookName:'原账本'))),
      Excel.decodeBytes(LedgerWorkbook.encode(copySnapshot(legacy,books:[
        LedgerBook('usd','美元账本',copySnapshot(legacy,baseCurrency:'USD')),
      ]))),
      for(final symbol in [MarketSymbol.spy,MarketSymbol.usdt,MarketSymbol.nvda])
        Excel.decodeBytes(LedgerWorkbook.encode(copySnapshot(legacy,holdings:[MarketHolding(symbol,'1')]))),
    ];
    for(final (index,file) in olderFiles.indexed){
      expect(file['Meta'].rows[1][1]!.value.toString(),'${index+1}');
      final older=LedgerWorkbook.decode(Uint8List.fromList(file.encode()!));
      expect(older.mdpSettings,isNull);
      await store.restoreLibrary(older);
      expect(await db.preference(MdpSettings.preferenceKey),settings.encode());
    }
    expect(await secrets.read('personal_eodhd_key'),token);
  });
}
