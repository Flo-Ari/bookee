import 'package:flutter_test/flutter_test.dart';
import 'package:bookee/domain/category_rules.dart';
import 'package:bookee/domain/market_holdings.dart';
import 'package:bookee/models.dart';
import 'package:bookee/workbook.dart';

void main(){
  const s=LedgerSnapshot([HistoricAmount(2026,'餐饮',1000),HistoricAmount(2026,'零食',2000)],
    [LedgerEntry(id:'id',type:'expense',category:'餐饮',note:'保留备注',date:'2026-12-17',cents:123,time:'11:42:30')],
    {'expense':['餐饮','零食'],'income':['工资']},
    budgets:[LedgerBudget('2026-12','餐饮',1000),LedgerBudget('2026-12','零食',2000)],
    annualBudgets:[AnnualBudget(2026,'餐饮',5000),AnnualBudget(2026,'零食',6000)],
    categoryIcons:{'expense':{'零食':'snack'}},
    mdpSettings:MdpSettings(cryptoProvider:CryptoQuotes.coinbase));
  test('rename, icons and migration keep data and merge budgets',(){
    final renamed=CategoryRules.edit(s,'expense','餐饮','用餐','food');
    expect(renamed.entries.single.id,'id');
    expect(renamed.entries.single.category,'用餐');
    expect(renamed.entries.single.time,'11:42:30');
    expect(renamed.mdpSettings,s.mdpSettings);
    expect(renamed.icon('expense','用餐'),'food');
    expect(()=>CategoryRules.remove(renamed,'expense','用餐'),throwsStateError);
    final migrated=CategoryRules.remove(renamed,'expense','用餐',target:'零食');
    expect(migrated.categories['expense'],['零食']);
    expect(migrated.entries.single.note,'保留备注');
    expect(migrated.entries.single.cents,123);
    expect(migrated.entries.single.time,'11:42:30');
    expect(migrated.mdpSettings,s.mdpSettings);
    expect(migrated.history.single.cents,3000);
    expect(migrated.budgets.single.cents,3000);
    expect(migrated.annualBudgets!.single.cents,11000);
    expect(annualBudgetSpent(migrated,migrated.annualBudgets!.single),3123);
    expect(migrated.icon('expense','零食'),'snack');
    final restored=LedgerWorkbook.decode(LedgerWorkbook.encode(migrated));
    expect(restored.icon('expense','零食'),'snack');
    expect(restored.entries.single.date,'2026-12-17');
  });
  test('reorder is a complete permutation and leaves the original snapshot untouched',(){
    final order=CategoryRules.reorder(s,'expense','餐饮','零食');
    expect(order,['零食','餐饮']);
    expect(s.categories['expense'],['餐饮','零食']);
    expect(()=>CategoryRules.validateOrder(s.categories['expense']!,order),returnsNormally);
    expect(()=>CategoryRules.validateOrder(s.categories['expense']!,['餐饮','餐饮']),throwsStateError);
    expect(()=>CategoryRules.reorder(s,'expense','不存在','零食'),throwsArgumentError);
  });
  test('reject duplicates and preserve other transaction direction',(){
    expect(()=>CategoryRules.edit(s,'expense',null,'餐饮','food'),throwsArgumentError);
    expect(()=>CategoryRules.remove(s,'income','工资'),throwsStateError);
  });
}
