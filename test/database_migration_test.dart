import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:bookee/database_native.dart';
import 'package:bookee/models.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/domain/market_holdings.dart';
import 'package:bookee/application/ledger_service.dart';
import 'package:bookee/application/book_store.dart';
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
      expect(initial.entries.single.note,'旧账单');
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
}
