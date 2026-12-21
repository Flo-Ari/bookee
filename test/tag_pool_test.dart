import 'package:flutter_test/flutter_test.dart';
import 'package:bookee/domain/tag_pool.dart';
import 'package:bookee/domain/models.dart';
import 'package:bookee/domain/book_templates.dart';
import 'package:bookee/application/book_store.dart';
import 'package:bookee/infrastructure/database_preview.dart';

void main(){
  test('frequency-first bounded cache retains popular tags, evicts oldest on ties',(){
    var pool=TagPool([]);
    for(var i=0;i<20;i++){pool=pool.record(['tag$i']);}
    pool=pool.record(['tag0','tag0']);
    expect(pool.names.first,'tag0');
    expect(pool.names.length,20);
    pool=pool.record(['new']);
    expect(pool.names.first,'tag0');
    expect(pool.names[1],'new');
    expect(pool.names, isNot(contains('tag1')));
    expect(pool.names.length,20);
    expect(TagPool.decode(pool.encode()).names,pool.names);
  });
  test('bootstrap ranks actual historical uses, not only most recent',(){
    final entries=List.generate(25,(i)=>LedgerEntry(id:'$i',type:'expense',category:'餐饮',note:'',date:'2026-01-01',cents:100,
      tags:['常用','标签$i']));
    final pool=TagPool.fromEntries(entries);
    expect(pool.names.length,20);expect(pool.names.first,'常用');expect(pool.items.first.count,25);
  });
  test('book templates are independent and usage persists even after deleting source entry',()async{
    final root=LedgerDatabase(seedTransactions:false);await root.open();
    final store=BookStore(root);await store.initialize();
    final template=BookTemplate.presets.first;
    await store.create('小店',template:template);
    final data=await store.snapshot();
    expect(data.categories['expense'],contains('进货'));
    expect(data.categories['income'],contains('销售收入'));
    expect(data.entries,isEmpty);
    await store.save(const LedgerEntry(id:'t',type:'expense',category:'进货',note:'',date:'2026-01-01',cents:100,tags:['月度']));
    await store.save(const LedgerEntry(id:'t',type:'expense',category:'进货',note:'改备注',date:'2026-01-01',cents:100,tags:['月度']));
    expect(TagPool.decode((await root.preference(TagPool.preferenceKey))!).items.single.count,1);
    await store.remove('t');await store.select('default');
    expect((await store.snapshot()).categories['expense'],isNot(contains('进货')));
    expect(await store.suggestedTags(),['月度']);
    final reopened=BookStore(root);await reopened.initialize();
    expect(await reopened.suggestedTags(),['月度']);
  });
}
