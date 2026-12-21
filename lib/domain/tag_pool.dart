import 'dart:convert';
import 'models.dart';

class TagUse {
  final String name;
  final int count,last;
  const TagUse(this.name,this.count,this.last);
  Map<String,dynamic> toMap()=>{'name':name,'count':count,'last':last};
}
/// Bounded local LFU cache: newest use wins a tie. A new tag always enters
/// the cache by replacing the least-used/oldest existing member.
class TagPool {
  static const limit=20;
  static const preferenceKey='tag_pool_v1';
  final List<TagUse> items;
  TagPool(Iterable<TagUse> items):items=List.unmodifiable(_sorted(items).take(limit));
  static List<TagUse> _sorted(Iterable<TagUse> source)=>source.toList()..sort((a,b){
    final byCount=b.count.compareTo(a.count);if(byCount!=0)return byCount;
    final byLast=b.last.compareTo(a.last);return byLast!=0?byLast:a.name.compareTo(b.name);
  });
  List<String> get names=>items.map((e)=>e.name).toList();
  factory TagPool.fromEntries(Iterable<LedgerEntry> entries){
    final sorted=entries.toList()..sort((a,b){final d=a.date.compareTo(b.date);return d==0?a.id.compareTo(b.id):d;});
    final counts=<String,TagUse>{};
    var sequence=0;
    for(final e in sorted){for(final tag in normalizedTags(e.tags)){
      counts[tag]=TagUse(tag,(counts[tag]?.count??0)+1,++sequence);
    }}
    return TagPool(counts.values);
  }
  TagPool record(Iterable<String> tags){
    final pool={for(final t in items)t.name:t};
    var sequence=items.fold<int>(0,(n,t)=>t.last>n?t.last:n);
    for(final name in normalizedTags(tags)){
      final previous=pool[name];
      if(previous==null&&pool.length>=limit){pool.remove(_sorted(pool.values).last.name);}
      pool[name]=TagUse(name,(previous?.count??0)+1,++sequence);
    }
    return TagPool(pool.values);
  }
  String encode()=>jsonEncode(items.map((e)=>e.toMap()).toList());
  factory TagPool.decode(String raw){
    final data=jsonDecode(raw);if(data is! List||data.length>limit)throw const FormatException('标签缓存无效');
    final names=<String>{},items=<TagUse>[];
    for(final item in data){
      if(item is! Map||item['name'] is! String||item['count'] is! int||item['last'] is! int)throw const FormatException('标签缓存无效');
      final name=item['name'] as String,count=item['count'] as int,last=item['last'] as int;
      if(name.trim().isEmpty||name.length>30||name.trim()!=name||!names.add(name)||count<1||last<1)throw const FormatException('标签缓存无效');
      items.add(TagUse(name,count,last));
    }
    return TagPool(items);
  }
}
