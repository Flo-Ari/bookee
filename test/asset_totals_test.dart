import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/workbook.dart';
import 'package:bookee/domain/asset_totals.dart';
import 'package:bookee/application/ledger_service.dart';
import 'package:bookee/database_preview.dart';

void main(){
  test('zero, fractional cents and negative net assets',(){
    expect(AssetTotals.parseAmount('0'),0);
    expect(AssetTotals.parseAmount('12.30'),1230);
    expect(AssetTotals.parseAmount('1.234'),isNull);
    expect(AssetTotals.parseAmount('-1'),isNull);
    expect(AssetTotals.parseAmount('10000000000'),isNull);
    expect(const AssetTotals(1000,2500).netCents,-1500);
    expect(AssetTotals.decode(const AssetTotals(0,50).encode()).liabilityCents,50);
    expect(()=>AssetTotals.decode('{"assets":-1,"liabilities":0}'),throwsFormatException);
  });
  test('balances are saved independently and do not affect ledger data',()async{
    final store=LedgerDatabase(seedTransactions:true);
    await store.open();
    final before=await store.snapshot();
    final service=LedgerService(store);
    expect((await service.loadAssetTotals()).netCents,0);
    await service.saveAssetTotals(const AssetTotals(50000,12345));
    expect((await LedgerService(store).loadAssetTotals()).netCents,37655);
    final after=await store.snapshot();
    expect(after.entries.map((e)=>e.toMap()),before.entries.map((e)=>e.toMap()));
    expect(after.budgets.map((e)=>e.toMap()),before.budgets.map((e)=>e.toMap()));
    expect(after.history.map((e)=>e.toMap()),before.history.map((e)=>e.toMap()));
    final restored=LedgerWorkbook.decode(LedgerWorkbook.encode(after));
    expect(restored.assetTotals!.assetCents,50000);
    expect(restored.assetTotals!.liabilityCents,12345);
    await service.saveAssetTotals(AssetTotals.zero);
    await store.replace(restored);
    expect((await service.loadAssetTotals()).netCents,37655);
    // An old backup has no asset fields: replacing the ledger cannot erase them.
    final untimed=copySnapshot(after,entries:[
      for(final entry in after.entries)LedgerEntry.fromMap(entry.toMap()..remove('time')),
    ]);
    final old=Excel.decodeBytes(LedgerWorkbook.encode(untimed));
    old.delete('Assets');
    old['Meta'].cell(CellIndex.indexByString('B2')).value=IntCellValue(3);
    final legacy=LedgerWorkbook.decode(Uint8List.fromList(old.encode()!));
    expect(legacy.assetTotals,isNull);
    await store.replace(legacy);
    expect((await service.loadAssetTotals()).netCents,37655);
  });
  test('v4 requires valid asset data, including explicit zero',(){
    const snap=LedgerSnapshot([],[],{'expense':['其他'],'income':['其他']},assetTotals:AssetTotals.zero);
    final bytes=LedgerWorkbook.encode(snap);
    expect(LedgerWorkbook.decode(bytes).assetTotals!.netCents,0);
    final invalid=Excel.decodeBytes(bytes);
    invalid['Assets'].cell(CellIndex.indexByString('A2')).value=IntCellValue(-1);
    expect(()=>LedgerWorkbook.decode(Uint8List.fromList(invalid.encode()!)),throwsFormatException);
    invalid.delete('Assets');
    expect(()=>LedgerWorkbook.decode(Uint8List.fromList(invalid.encode()!)),throwsFormatException);
  });
}

