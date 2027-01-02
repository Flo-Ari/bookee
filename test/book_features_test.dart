@TestOn('vm')
library;

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:bookee/application/book_store.dart';
import 'package:bookee/application/ledger_service.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/infrastructure/database_native.dart';
import 'package:bookee/infrastructure/workbook.dart';

void main(){
  ffi.sqfliteFfiInit(); databaseFactory=ffi.databaseFactoryFfi;
  test('isolated ledgers, labels, monthly end dates, no duplicate or resurrection, XLSX restore',() async{
    final dir=await Directory.systemTemp.createTemp('bookee-books');
    final path='${dir.path}/test.db';
    final root=LedgerDatabase(databasePath:path);
    await root.open();
    try{
      final store=BookStore(root);await store.initialize();
      await store.save(const LedgerEntry(id:'legacy',type:'expense',category:'餐饮',note:'原始备注',date:'2026-01-01',cents:123,tags:['家用']));
      await store.create('旅行');
      final book=store.active;
      expect((await store.snapshot()).entries,isEmpty);
      await store.saveRule(const RecurringRule(id:'rent',type:'expense',category:'住房',note:'房租',firstDate:'2026-01-31',nextDate:'2026-01-31',frequency:'month',cents:50000,tags:['房租']));
      await store.catchUp(DateTime(2026,3,31));
      await store.catchUp(DateTime(2026,3,31));
      final before=await store.snapshot();
      expect(before.entries.map((e)=>e.date).toSet(),{'2026-01-31','2026-02-28','2026-03-31'});
      expect(before.rules!.single.nextDate,'2026-04-30');
      await store.remove('recurring:rent:2026-02-28');
      await store.catchUp(DateTime(2026,3,31));
      expect((await store.snapshot()).entries.length,2);
      await LedgerService(store).editCategory('expense','住房','房屋','home');
      expect((await store.snapshot()).rules!.single.category,'房屋');
      await store.saveBudget(const LedgerBudget('2026-03','',70000));
      await LedgerService(store).saveAssetTotals(const AssetTotals(300,100));
      await store.select('default');
      expect((await store.snapshot()).entries.single.tags,['家用']);
      expect((await store.snapshot()).budgets,isEmpty);
      final backup=LedgerWorkbook.decode(LedgerWorkbook.encode(await store.fullSnapshot()));
      expect(backup.entries.single.note,'原始备注');
      expect(backup.books!.single.data.rules!.single.nextDate,'2026-04-30');
      expect(backup.books!.single.data.entries.every((e)=>e.tags.single=='房租'),true);
      await store.deleteBook(book);
      await store.restoreLibrary(backup);
      await store.select(book);
      expect((await store.snapshot()).entries.length,2);
      expect((await store.snapshot()).budgets.single.cents,70000);
      expect((await store.snapshot()).assetTotals!.netCents,200);
      await root.db.close();
      final reopened=LedgerDatabase(databasePath:path);await reopened.open();
      final again=BookStore(reopened);await again.initialize();
      expect(again.active,book);
      expect((await again.snapshot()).entries.length,2);
      await reopened.db.close();
    }finally{await dir.delete(recursive:true);}
  });
}
