part of 'ledger_app.dart';

class BookPicker extends StatelessWidget {
  final List<LedgerBook> books;
  final String active;
  final ValueChanged<LedgerBook> onName,onDelete;
  const BookPicker(this.books,this.active,{super.key,required this.onName,required this.onDelete});
  @override Widget build(BuildContext context)=>ConstrainedBox(
    constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.7),
    child:ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(16,0,16,16),children:[
      Text('账本',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      for(final b in books)ListTile(
        leading:Icon(b.id==active?Icons.check_circle:Icons.book_outlined,color:Theme.of(context).colorScheme.primary),
        title:Text(b.name),subtitle:Text('${b.data.entries.length} 笔账单'),
        onTap:()=>Navigator.pop(context,b.id),
        trailing:Row(mainAxisSize:MainAxisSize.min,children:[
          IconButton(tooltip:'重命名 ${b.name}',onPressed:()=>onName(b),icon:const Icon(Icons.edit_outlined,size:20)),
          if(b.id!='default')IconButton(tooltip:'删除 ${b.name}',onPressed:()=>onDelete(b),icon:const Icon(Icons.delete_outline,size:20)),
        ])),
      FilledButton.icon(onPressed:()=>Navigator.pop(context,'create'),icon:const Icon(Icons.add),label:const Text('新建账本')),
    ]));
}
class BookTemplatePicker extends StatelessWidget{
  const BookTemplatePicker({super.key});
  IconData icon(String id)=>switch(id){
    'business'=>Icons.storefront_outlined,'reimburse'=>Icons.receipt_long_outlined,
    'company'=>Icons.business_center_outlined,'team'=>Icons.groups_outlined,
    'retail'=>Icons.shopping_bag_outlined,_=>Icons.auto_awesome_outlined,
  };
  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    return ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.80),
      child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(16,0,16,22),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
          Text('选择账本模板',style:Theme.of(context).textTheme.titleLarge),
          const SizedBox(height:14),
          GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,
            crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.15,children:[
            for(final t in BookTemplate.presets)GlassPanel(radius:20,blur:false,child:InkWell(
              key:ValueKey('book-template-${t.id}'),borderRadius:BorderRadius.circular(20),
              onTap:()=>Navigator.pop(context,t),child:Padding(padding:const EdgeInsets.all(12),child:Column(
                crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[
                  Icon(icon(t.id),color:scheme.primary,size:25),const SizedBox(height:6),
                  Text(t.name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600)),
                  const SizedBox(height:3),
                  Text(t.description,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:11,color:scheme.onSurfaceVariant)),
                ])))),
          ]),
        ])));
  }
}
class BookNameDialog extends StatefulWidget {
  final String? initial,suggested;
  const BookNameDialog(this.initial,{super.key,this.suggested});
  @override State<BookNameDialog> createState()=>_BookNameDialogState();
}
class _BookNameDialogState extends State<BookNameDialog>{
  late final name=TextEditingController(text:widget.initial??widget.suggested??'');
  @override void dispose(){name.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.initial==null?'新建账本':'重命名账本'),
    content:TextField(controller:name,maxLength:30,autofocus:true,decoration:const InputDecoration(hintText:'账本名称')),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:()=>Navigator.pop(context,name.text.trim()),child:const Text('保存'))]);
}

class TagDialog extends StatefulWidget {
  final List<String> initial,existing;
  const TagDialog(this.initial,this.existing,{super.key});
  @override State<TagDialog> createState()=>_TagDialogState();
}
class _TagDialogState extends State<TagDialog>{
  late final tags=List<String>.of(widget.initial);
  final input=TextEditingController();
  String? error;
  @override void dispose(){input.dispose();super.dispose();}
  void add(){
    try{final result=normalizedTags([...tags,input.text]);setState((){tags..clear()..addAll(result);input.clear();error=null;});}
    catch(e){setState(()=>error='最多12个标签，每个不超过30字');}
  }
  @override Widget build(BuildContext context)=>AlertDialog(title:const Text('标签备注'),
    content:SizedBox(width:300,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Row(children:[Expanded(child:TextField(controller:input,maxLength:30,decoration:InputDecoration(hintText:'新标签',counterText:'',errorText:error),onSubmitted:(_)=>add())),
        IconButton(tooltip:'添加新标签',onPressed:add,icon:const Icon(Icons.add_circle_outline))]),
      const SizedBox(height:10),
      Wrap(spacing:6,runSpacing:4,children:[
        for(final tag in <String>{...widget.existing,...tags})FilterChip(label:Text('#$tag'),selected:tags.contains(tag),
          onSelected:(v){if(v&&tags.length>=12){setState(()=>error='最多12个标签');return;}setState((){if(v){tags.add(tag);}else{tags.remove(tag);}error=null;});}),
      ]),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:(){add();if(error==null)Navigator.pop(context,List<String>.of(tags));},child:const Text('完成'))]);
}

String frequencyLabel(String f)=>switch(f){'day'=>'每天','week'=>'每周','month'=>'每月','year'=>'每年',_=>f};
class RecurringPage extends StatefulWidget{
  final BookStore store;
  const RecurringPage(this.store,{super.key});
  @override State<RecurringPage> createState()=>_RecurringPageState();
}
class _RecurringPageState extends State<RecurringPage>{
  LedgerSnapshot? data;
  bool busy=false;
  @override void initState(){super.initState();load();}
  Future<void> load()async{final s=await widget.store.snapshot();if(mounted)setState(()=>data=s);}
  Future<void> action(Future<void> Function() task)async{
    if(busy)return;setState(()=>busy=true);
    try{await task();await widget.store.catchUp(DateTime.now());await load();}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('操作失败：$e')));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> edit([RecurringRule? rule])async{
    if(data==null||busy)return;
    final suggestions=await widget.store.suggestedTags();if(!mounted)return;
    final next=await showGlassDialog<RecurringRule>(context:context,builder:(_)=>RuleDialog(data!,rule,suggestions:suggestions));
    if(next!=null)await action(()=>widget.store.saveRule(next));
  }
  Future<void> remove(RecurringRule rule)async{
    final ok=await showGlassDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('删除定时规则？'),content:const Text('已生成的账单将保留。'),actions:[
      TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),
      FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('删除'))]));
    if(ok==true)await action(()=>widget.store.removeRule(rule.id));
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('定时记账')),
    body:GlassBackdrop(child:SafeArea(child:data==null?const Center(child:CircularProgressIndicator()):
      ListView(padding:const EdgeInsets.all(16),children:[
        const Text('按周期自动补记收支；关闭应用期间的到期账单将在下次打开时生成。'),
        const SizedBox(height:10),
        for(final r in data!.rules??<RecurringRule>[])GlassPanel(margin:const EdgeInsets.only(bottom:8),padding:const EdgeInsets.all(12),child:Column(children:[
          Row(children:[Icon(iconFor(r.category,data!.icon(r.type,r.category))),const SizedBox(width:10),Expanded(child:Text(r.category,style:const TextStyle(fontWeight:FontWeight.w600))),Text('${currencyPrefix(data!.baseCurrency)}${money(r.cents)}'),
            Switch(value:r.enabled,onChanged:busy?null:(v)=>action(()=>widget.store.saveRule(r.copy(enabled:v))))]),
          Row(children:[Expanded(child:Text('${frequencyLabel(r.frequency)} · 下次 ${r.nextDate}',style:Theme.of(context).textTheme.bodySmall)),IconButton(tooltip:'编辑规则',onPressed:busy?null:()=>edit(r),icon:const Icon(Icons.edit_outlined)),IconButton(tooltip:'删除规则',onPressed:busy?null:()=>remove(r),icon:const Icon(Icons.delete_outline))]),
          if(r.note.isNotEmpty)Align(alignment:Alignment.centerLeft,child:Text(r.note)),
        ])),
        FilledButton.icon(onPressed:busy?null:()=>edit(),icon:const Icon(Icons.add),label:const Text('添加定时记账')),
      ]))));
}
class RuleDialog extends StatefulWidget{
  final LedgerSnapshot data;
  final RecurringRule? initial;
  final List<String> suggestions;
  const RuleDialog(this.data,this.initial,{super.key,this.suggestions=const []});
  @override State<RuleDialog> createState()=>_RuleDialogState();
}
class _RuleDialogState extends State<RuleDialog>{
  late String type=widget.initial?.type??'expense';
  late String category=widget.initial?.category??(widget.data.categories[type]??['其他']).first;
  late String frequency=widget.initial?.frequency??'month';
  late DateTime first=widget.initial==null?DateTime.now():DateTime.parse(widget.initial!.firstDate);
  late List<String> tags=List.of(widget.initial?.tags??[]);
  late final amount=TextEditingController(text:widget.initial==null?'':money(widget.initial!.cents));
  late final note=TextEditingController(text:widget.initial?.note??'');
  String? error;
  @override void dispose(){amount.dispose();note.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(title:Text(widget.initial==null?'添加定时记账':'编辑定时记账'),
    content:SizedBox(width:320,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      SegmentedButton<String>(segments:const [ButtonSegment(value:'expense',label:Text('支出')),ButtonSegment(value:'income',label:Text('收入'))],selected:{type},showSelectedIcon:false,onSelectionChanged:(v)=>setState((){type=v.first;category=(widget.data.categories[type]??['其他']).first;})),
      const SizedBox(height:8),
      CategoryGridChoice(value:category,values:widget.data.categories[type]??['其他'],label:(v)=>v,icon:(v)=>iconFor(v,widget.data.icon(type,v)),onChange:(v)=>setState(()=>category=v)),
      const SizedBox(height:8),
      TextField(controller:amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:'金额',prefixText:currencyPrefix(widget.data.baseCurrency),errorText:error)),
      const SizedBox(height:8),
      TextField(controller:note,maxLength:200,decoration:const InputDecoration(labelText:'备注',counterText:'')),
      TextButton.icon(onPressed:()async{final result=await showGlassDialog<List<String>>(context:context,builder:(_)=>TagDialog(tags,widget.suggestions));if(result!=null&&mounted)setState(()=>tags=result);},icon:const Icon(Icons.label_outline),label:Text(tags.isEmpty?'添加标签':tags.map((t)=>'#$t').join(' '))),
      OutlinedButton.icon(onPressed:()async{final d=await showDatePicker(context:context,initialDate:first,firstDate:DateTime(1900),lastDate:DateTime(2200,12,31));if(d!=null&&mounted)setState(()=>first=d);},icon:const Icon(Icons.calendar_today_outlined),label:Text('首次 ${dateKey(first)}')),
      Row(children:[const Expanded(child:Text('重复周期')),CompactChoice<String>(value:frequency,values:const ['day','week','month','year'],label:frequencyLabel,onChange:(v)=>setState(()=>frequency=v))]),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:(){
        final cents=parseMoney(amount.text);
        if(cents==null){setState(()=>error='请输入有效金额');return;}
        final old=widget.initial,start=dateKey(first);
        // Preserve the cursor for edits to amount/note/category. A new
        // starting date or frequency resets the explicitly requested schedule.
        final next=old!=null&&old.firstDate==start&&old.frequency==frequency?old.nextDate:start;
        Navigator.pop(context,RecurringRule(id:old?.id??BookStore.newId(),type:type,category:category,note:note.text.trim(),firstDate:start,nextDate:next,
          frequency:frequency,cents:cents,tags:tags,enabled:old?.enabled??true));
      },child:const Text('完成'))]);
}
