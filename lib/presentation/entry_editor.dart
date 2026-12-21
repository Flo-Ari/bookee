part of 'ledger_app.dart';

class Editor extends StatefulWidget {
  final LedgerSnapshot data;
  final LedgerService service;
  final LedgerEntry? initial;
  final DateTime? initialDate;
  final EntryFeedback feedback;
  final QuoteFetcher fetchQuote;
  const Editor(this.data,this.service,{super.key,this.initial,this.initialDate,this.feedback=silentEntryFeedback,this.fetchQuote=ExchangeRates.fetch});
  @override State<Editor> createState()=>_EditorState();
}

class _EditorState extends State<Editor>{
  late LedgerSnapshot data=widget.data;
  late String type;
  String? category;
  late DateTime date;
  late bool explicitDate;
  late AmountDraft amount;
  bool replaceInitialAmount=false;
  bool foreignMode=false,choosingSource=false,quoteLoading=false;
  String? foreignSource,quoteError;
  ExchangeQuote? foreignQuote;
  AmountDraft? ordinaryAmount;
  bool ordinaryReplace=false;
  int quoteGeneration=0;
  int? get convertedCents {
    final cents=amount.validCents,q=foreignQuote;
    if(cents==null||q==null||q.from!=foreignSource||q.to!=data.baseCurrency)return null;
    try{return q.convert(cents);}catch(_){return null;}
  }
  late TextEditingController note;
  List<String> tags=[];
  bool editing=false,changing=false;
  String? error;
  final random=Random.secure();
  final gridScroll=ScrollController();
  final gridViewport=GlobalKey();
  Timer? dragScroll;
  int scrollDirection=0;
  String? draggingCategory;
  List<String>? dragOrder;
  Offset? dragPosition;
  double dragTileSize=0;
  bool get dragActive=>draggingCategory!=null;
  void beginDrag(String c,List<String> order,double size){
    setState((){draggingCategory=c;dragOrder=List.of(order);dragTileSize=size;dragPosition=null;});
  }
  void previewDrag(Offset position){
    final source=draggingCategory,order=dragOrder;
    final view=gridViewport.currentContext?.findRenderObject();
    if(source==null||order==null||view is! RenderBox||!gridScroll.hasClients)return;
    final point=view.globalToLocal(position);
    if(point.dx<0||point.dx>view.size.width||point.dy<0||point.dy>view.size.height)return;
    final stride=dragTileSize+8;
    final col=((point.dx-14+4)/stride).floor().clamp(0,3).toInt();
    final row=max(0,((point.dy+gridScroll.offset-4+4)/stride).floor());
    final target=(row*4+col).clamp(0,order.length-1).toInt();
    final from=order.indexOf(source);
    if(from==target||from<0)return;
    setState((){
      order.removeAt(from);
      order.insert(target,source);
    });
  }
  void updateDrag(DragUpdateDetails details){
    dragPosition=details.globalPosition;
    previewDrag(details.globalPosition);
    scrollWhileDragging(details);
  }
  void stopDragScroll(){dragScroll?.cancel();dragScroll=null;scrollDirection=0;}
  void scrollWhileDragging(DragUpdateDetails details){
    final render=gridViewport.currentContext?.findRenderObject();
    if(render is! RenderBox||!gridScroll.hasClients)return;
    final local=render.globalToLocal(details.globalPosition);
    if(local.dx<0||local.dx>render.size.width||local.dy<0||local.dy>render.size.height){stopDragScroll();return;}
    final dir=local.dy<36?-1:local.dy>render.size.height-36?1:0;
    if(dir==scrollDirection)return;
    stopDragScroll();scrollDirection=dir;
    if(dir!=0)dragScroll=Timer.periodic(const Duration(milliseconds:50),(_){
      if(!mounted||!gridScroll.hasClients){stopDragScroll();return;}
      final p=gridScroll.position;
      final next=(p.pixels+dir*12).clamp(p.minScrollExtent,p.maxScrollExtent).toDouble();
      if(next!=p.pixels){gridScroll.jumpTo(next);if(dragPosition!=null)previewDrag(dragPosition!);}
    });
  }
  void finishDrag(DraggableDetails details){
    stopDragScroll();
    if(!mounted)return;
    final source=draggingCategory,order=dragOrder;
    final original=categories.toList();
    final newIndex=source==null||order==null?-1:order.indexOf(source);
    final target=details.wasAccepted&&newIndex>=0&&newIndex<original.length?original[newIndex]:null;
    setState((){draggingCategory=null;dragOrder=null;dragPosition=null;});
    if(source!=null&&target!=null&&source!=target)reorderCategory(source,target);
  }
  List<String> get categories=>data.categories[type]??[];

  @override void initState(){
    super.initState();
    final e=widget.initial;
    type=e?.type??'expense';
    category=e?.category;
    date=e==null?(widget.initialDate??DateTime.now()):DateTime.parse(e.date);
    explicitDate=e!=null||dateKey(date)!=dateKey(DateTime.now());
    amount=e==null?const AmountDraft():AmountDraft(money(e.cents));
    replaceInitialAmount=e!=null;
    note=TextEditingController(text:e?.note??'');tags=List.of(e?.tags??[]);
  }

  @override void dispose(){stopDragScroll();gridScroll.dispose();note.dispose();super.dispose();}

  Future<void> change(Future<void> Function() fn)async{
    if(changing)return;
    setState(()=>changing=true);
    try{await fn();}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}
    finally{if(mounted)setState(()=>changing=false);}
  }

  Future<void> custom([String? old])=>change(()async{
    FocusScope.of(context).unfocus();
    final result=await showGlassDialog<CategoryEditResult>(context:context,builder:(c)=>CategoryDialog(
      name:old,icon:old==null?'category':data.icon(type,old)??defaultIcon(old),existing:categories));
    if(result==null||!mounted)return;
    if(result.deleted){if(old!=null)await removeCategory(old);return;}
    final next=await widget.service.editCategory(type,old,result.name!,result.icon!);
    if(mounted)setState((){data=next;if(old==null||category==old)category=result.name;});
  });

  Future<void> removeCategory(String name)async{
    FocusScope.of(context).unfocus();
    final choices=categories.where((c)=>c!=name).toList();
    if(choices.isEmpty)throw StateError('至少保留一个分类');
    final used=CategoryRules.used(data,type,name);
    String? target;
    if(used){
      target=await showGlassDialog<String>(context:context,builder:(c)=>SimpleDialog(title:Text('迁移「$name」的数据？'),children:[
        const Padding(padding:EdgeInsets.fromLTRB(20,0,20,8),child:Text('账单、历史金额和预算将合并到目标分类。')),
        for(final v in choices)SimpleDialogOption(onPressed:()=>Navigator.pop(c,v),
          child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[Icon(iconFor(v,data.icon(type,v))),const SizedBox(width:8),Text(v)])),
        SimpleDialogOption(onPressed:()=>Navigator.pop(c),child:const Center(child:Text('取消'))),
      ]));
      if(target==null)return;
    }else{
      final yes=await showGlassDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text('删除「$name」？'),actions:[
        TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('删除'))]));
      if(yes!=true)return;
    }
    final next=await widget.service.removeCategory(type,name,target:target);
    if(mounted)setState((){data=next;if(category==name)category=target;});
  }

  Future<void> reorderCategory(String from,String to)=>change(()async{
    if(from==to)return;
    final next=await widget.service.reorderCategory(type,from,to);
    if(mounted)setState(()=>data=next);
  });

  Future<void> chooseDate() async{
    FocusScope.of(context).unfocus();
    final d=await showDatePicker(context:context,initialDate:date,firstDate:DateTime(1900),lastDate:DateTime(2200,12,31));
    if(d!=null&&mounted)setState((){date=d;explicitDate=true;});
  }

  void save(){
    if(category==null||changing)return;
    final cents=foreignMode?convertedCents:amount.validCents;
    if(cents==null){
      setState(()=>error=foreignMode?'请选择原币种、获取汇率并输入有效金额':'请输入有效的正金额（最多两位小数）');
      return;
    }
    FocusScope.of(context).unfocus();
    final id=widget.initial?.id??List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    Navigator.pop(context,LedgerEntry(id:id,type:type,category:category!,note:note.text.trim(),date:dateKey(date),cents:cents,tags:tags));
  }

  void pressAmount(String key){
    widget.feedback(EntryCue.amount);
    setState((){
      // Preserve the original until the first keypad input. A digit or
      // decimal starts a replacement; operators and backspace edit normally.
      if(replaceInitialAmount&&(key=='.'||RegExp(r'^\d$').hasMatch(key)))amount=const AmountDraft();
      replaceInitialAmount=false;
      amount=amount.press(key);error=null;
    });
  }

  Widget categoryGrid(ColorScheme scheme){
    final cats=<String>{...categories,if(category!=null)category!}.toList();
    Widget tile(String c,{bool highlighted=false,bool feedback=false}){
      final selected=c==category&&!editing;
      return Material(
        color:glassTileColor(context,selected:highlighted||selected),
        elevation:feedback?4:0,
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14),side:BorderSide(
          color:highlighted||selected?scheme.primary:scheme.outlineVariant.withValues(alpha:editing?1:.65))),
        clipBehavior:Clip.antiAlias,
        child:InkWell(key:feedback?null:ValueKey('choose-category-$c'),onTap:feedback||changing||dragActive?null:(){
          if(editing){custom(c);}
          else{widget.feedback(EntryCue.category);FocusScope.of(context).unfocus();setState((){category=c;error=null;});}
        },child:Stack(children:[
          Center(child:Padding(padding:const EdgeInsets.all(5),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
            Icon(iconFor(c,data.icon(type,c)),color:selected?scheme.onPrimaryContainer:scheme.onSurfaceVariant,size:27),
            const SizedBox(height:6),
            Text(c,maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
              style:TextStyle(color:selected?scheme.onPrimaryContainer:scheme.onSurface,fontSize:12,
                fontWeight:selected?FontWeight.w600:FontWeight.w400)),
          ]))),
          if(editing)Positioned(top:5,right:5,child:Icon(Icons.drag_indicator,size:13,color:scheme.outline)),
        ])));
    }
    if(!editing)return KeyedSubtree(key:gridViewport,child:GridView.builder(
      key:const ValueKey('category-grid'),controller:gridScroll,
      padding:const EdgeInsets.fromLTRB(14,4,14,12),
      gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount:4,childAspectRatio:1,crossAxisSpacing:8,mainAxisSpacing:8),
      itemCount:cats.length,itemBuilder:(context,index)=>tile(cats[index])));
    final order=dragOrder??cats;
    return KeyedSubtree(key:gridViewport,child:LayoutBuilder(builder:(context,box){
      final size=max(1.0,(box.maxWidth-28-24)/4),stride=size+8;
      final rows=(order.length+3)~/4;
      final height=4+rows*stride-8+12;
      return DragTarget<String>(onWillAcceptWithDetails:(d)=>!changing&&cats.contains(d.data),
        onAcceptWithDetails:(_){},builder:(context,candidates,rejected)=>SingleChildScrollView(
          key:const ValueKey('category-grid'),controller:gridScroll,
          child:SizedBox(width:box.maxWidth,height:max(16.0,height),child:Stack(children:[
            for(final c in order)AnimatedPositioned(
              key:ValueKey('drag-category-$c'),
              duration:const Duration(milliseconds:170),curve:Curves.easeOutCubic,
              left:14+(order.indexOf(c)%4)*stride,top:4+(order.indexOf(c)~/4)*stride,
              width:size,height:size,
              child:LongPressDraggable<String>(data:c,maxSimultaneousDrags:changing||dragActive?0:1,
                onDragStarted:()=>beginDrag(c,cats,size),onDragUpdate:updateDrag,onDragEnd:finishDrag,
                feedback:Material(color:Colors.transparent,child:SizedBox(width:size,height:size,child:tile(c,feedback:true))),
                childWhenDragging:DecoratedBox(decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),
                  color:scheme.primaryContainer.withValues(alpha:.35),border:Border.all(color:scheme.primary.withValues(alpha:.45)))),
                child:tile(c),
              )),
          ]))));
    }));
  }

  void convertAmount(){
    FocusScope.of(context).unfocus();
    setState((){
      ordinaryAmount=amount;ordinaryReplace=replaceInitialAmount;
      foreignMode=true;choosingSource=true;foreignSource=null;
      foreignQuote=null;quoteError=null;error=null;
      amount=const AmountDraft();replaceInitialAmount=false;
    });
  }
  void exitConversion(){
    quoteGeneration++;
    setState((){
      foreignMode=false;choosingSource=false;quoteLoading=false;foreignQuote=null;
      foreignSource=null;quoteError=null;error=null;
      amount=ordinaryAmount??const AmountDraft();replaceInitialAmount=ordinaryReplace;
    });
  }
  Future<void> selectSource(String code)async{
    setState(()=>choosingSource=false);
    if(foreignSource==code&&foreignQuote!=null)return;
    setState((){foreignSource=code;foreignQuote=null;quoteError=null;error=null;});
    await refreshQuote();
  }
  Future<void> refreshQuote()async{
    final source=foreignSource;
    if(source==null)return;
    final token=++quoteGeneration;
    setState((){quoteLoading=true;quoteError=null;foreignQuote=null;error=null;});
    try{
      final q=await widget.fetchQuote(source,data.baseCurrency);
      if(q.from!=source||q.to!=data.baseCurrency)throw const FormatException('报价币种不匹配');
      if(mounted&&token==quoteGeneration&&foreignMode)setState(()=>foreignQuote=q);
    }catch(e){
      if(mounted&&token==quoteGeneration&&foreignMode)setState(()=>quoteError='汇率暂不可用，点击重试');
    }finally{
      if(mounted&&token==quoteGeneration&&foreignMode)setState(()=>quoteLoading=false);
    }
  }

  Widget foreignBody(ColorScheme scheme,double keyHeight,bool keyboardOpen){
    final q=foreignQuote,result=convertedCents;
    final source=foreignSource;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.symmetric(horizontal:14),child:Row(children:[
        TextButton.icon(onPressed:exitConversion,icon:const Icon(Icons.arrow_back,size:18),label:const Text('普通记账')),
        const Spacer(),Text(category??'',style:TextStyle(color:scheme.onSurfaceVariant)),
      ])),
      if(!keyboardOpen)Expanded(child:GlassPanel(radius:26,margin:const EdgeInsets.fromLTRB(12,4,12,6),padding:const EdgeInsets.all(12),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            Expanded(child:TextButton.icon(key:const ValueKey('choose-source-currency'),
              onPressed:()=>setState(()=>choosingSource=!choosingSource),
              icon:const Icon(Icons.currency_exchange,size:21),
              label:Text(source==null?'选择原币种':currencyTitle(source),overflow:TextOverflow.ellipsis))),
            IconButton(tooltip:'选择原币种',onPressed:()=>setState(()=>choosingSource=!choosingSource),icon:Icon(choosingSource?Icons.expand_less:Icons.expand_more)),
          ]),
          const Divider(height:1),
          Expanded(child:choosingSource?ListView(key:const ValueKey('inline-currency-list'),children:[
            for(final code in orderedCurrencies.where((c)=>c!=data.baseCurrency))ListTile(
              key:ValueKey('currency-option-$code'),dense:true,
              leading:CircleAvatar(backgroundColor:scheme.primaryContainer,child:Text(code.length<=3?code:code.substring(0,3),style:TextStyle(fontSize:10,color:scheme.onPrimaryContainer))),
              title:Text(currencyTitle(code)),trailing:source==code?Icon(Icons.check,color:scheme.primary):null,
              onTap:()=>selectSource(code)),
          ]):Center(child:FittedBox(fit:BoxFit.scaleDown,child:Text(amount.expression.isEmpty?'0':amount.expression,
            key:const ValueKey('foreign-amount-display'),style:TextStyle(fontSize:56,fontWeight:FontWeight.w600,color:scheme.onSurface))))),
        ]))),
      GlassPanel(radius:20,margin:const EdgeInsets.fromLTRB(12,0,12,4),padding:const EdgeInsets.fromLTRB(14,6,8,6),
        child:Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('入账 · ${currencyTitle(data.baseCurrency)}',style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12)),
            Text(result==null?'—':'${currencyPrefix(data.baseCurrency)}${money(result)}',key:const ValueKey('converted-amount'),style:const TextStyle(fontSize:26,fontWeight:FontWeight.w600)),
            if(q!=null)Text('1 ${q.from} ≈ ${q.rateText} ${q.to} · ${q.fetchedAt.toLocal().toString().substring(11,16)}',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:11,color:scheme.onSurfaceVariant)),
            if(quoteError!=null)Text(quoteError!,style:TextStyle(fontSize:11,color:scheme.error)),
            if(error!=null)Text(error!,style:TextStyle(fontSize:11,color:scheme.error)),
          ])),
          if(quoteLoading)const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2))
          else IconButton(key:const ValueKey('refresh-exchange-rate'),tooltip:'刷新汇率',onPressed:source==null?null:refreshQuote,icon:const Icon(Icons.refresh)),
        ])),
      if(!choosingSource)Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:2),child:TextField(
        key:const ValueKey('foreign-note'),controller:note,maxLines:1,maxLength:200,textInputAction:TextInputAction.done,
        onTap:()=>widget.feedback(EntryCue.note),onChanged:(_)=>widget.feedback(EntryCue.note),
        onSubmitted:(_)=>FocusScope.of(context).unfocus(),decoration:const InputDecoration(hintText:'备注（选填）',counterText:'',isDense:true,contentPadding:EdgeInsets.symmetric(horizontal:12,vertical:8)))),
      if(!keyboardOpen&&!choosingSource)Padding(padding:const EdgeInsets.fromLTRB(9,0,9,4),child:keypad(keyHeight,scheme))
      else if(keyboardOpen) TextButton(onPressed:()=>FocusScope.of(context).unfocus(),child:const Text('返回数字键盘')),
    ]);
  }

  Widget keypad(double keyHeight,ColorScheme scheme){
    const keys=[['7','8','9','+'],['4','5','6','-'],['1','2','3','clear'],['.','0','backspace','done']];
    return Column(key:const ValueKey('amount-keypad'),children:[
      if(!foreignMode) Align(alignment:Alignment.centerRight,child:SizedBox(height:32,child:TextButton.icon(key:const ValueKey('amount-key-convert'),
        onPressed:changing?null:convertAmount,icon:const Icon(Icons.currency_exchange,size:17),label:Text('换算 · ${data.baseCurrency}')))),
      for(final row in keys) Row(children:[
        for(final key in row) Expanded(child:Padding(padding:const EdgeInsets.all(3),
          child:SizedBox(height:keyHeight,child:Material(
            color:key=='done'?scheme.primary:key=='+'||key=='-'||key=='clear'||key=='backspace'?scheme.secondaryContainer:glassTileColor(context),
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12),side:BorderSide(color:key=='done'?scheme.primary:scheme.outlineVariant)),clipBehavior:Clip.antiAlias,
            child:InkWell(key:ValueKey('amount-key-$key'),onTap:changing||(foreignMode&&(choosingSource||foreignSource==null))?null:()=>key=='done'?save():pressAmount(key),
              child:Center(child:key=='backspace'?Icon(Icons.backspace_outlined,color:scheme.onSecondaryContainer,size:22):
                Text(key=='done'?'完成':key=='clear'?'清空':key=='-'?'−':key,
                  style:TextStyle(fontSize:key=='done'||key=='clear'?15:22,fontWeight:FontWeight.w600,
                    color:key=='done'?scheme.onPrimary:scheme.onSurface)))))))),
      ]),
    ]);
  }

  Widget amountPanel(ColorScheme scheme,double keyHeight,bool keyboardOpen){
    final notes=recentNotes(data.entries,type,category!);
    final total=amount.evaluatedCents;
    return GlassPanel(radius:24,margin:const EdgeInsets.fromLTRB(8,0,8,4),padding:const EdgeInsets.fromLTRB(8,8,8,8),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Text(category!,style:TextStyle(color:scheme.onSurfaceVariant,fontSize:13),maxLines:1,overflow:TextOverflow.ellipsis)),
          const SizedBox(width:12),
          Expanded(flex:3,child:Semantics(label:'金额',child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerRight,
            child:Text('${currencyPrefix(data.baseCurrency)}${amount.expression.isEmpty?'0.00':amount.expression}',key:const ValueKey('amount-display'),
              style:TextStyle(fontSize:30,fontWeight:FontWeight.w700,color:scheme.onSurface))))),
        ]),
        if(amount.hasOperation&&total!=null)
          Text('= ${currencyPrefix(data.baseCurrency)}${money(total)}',textAlign:TextAlign.right,style:TextStyle(color:scheme.onSurfaceVariant,fontSize:13)),
        if(error!=null)Text(error!,style:TextStyle(color:scheme.error,fontSize:12)),
        const SizedBox(height:6),
        Row(children:[Expanded(child:TextField(key:const ValueKey('entry-note'),controller:note,maxLength:200,maxLines:1,
          textInputAction:TextInputAction.done,onTap:()=>widget.feedback(EntryCue.note),onChanged:(_)=>widget.feedback(EntryCue.note),onSubmitted:(_)=>FocusScope.of(context).unfocus(),
          onTapOutside:(_)=>FocusScope.of(context).unfocus(),
          decoration:const InputDecoration(hintText:'备注（选填）',counterText:'',isDense:true,
            contentPadding:EdgeInsets.symmetric(horizontal:12,vertical:12)))),
          IconButton(tooltip:tags.isEmpty?'添加标签':'编辑标签（${tags.length}）',icon:Icon(tags.isEmpty?Icons.label_outline:Icons.label,color:scheme.primary),onPressed:()async{
            FocusScope.of(context).unfocus();
            final store=widget.service.store;
            final suggestions=store is BookStore?await store.suggestedTags():<String>[];
            if(!mounted)return;
            final picked=await showGlassDialog<List<String>>(context:context,builder:(_)=>TagDialog(tags,suggestions));
            if(picked!=null&&mounted)setState(()=>tags=picked);
          }),
        ]),
        if(tags.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:Text(tags.map((t)=>'#$t').join('  '),maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:scheme.primary,fontSize:12))),
        if(notes.isNotEmpty&&!keyboardOpen)SizedBox(height:40,child:ListView(scrollDirection:Axis.horizontal,padding:EdgeInsets.zero,children:[
          for(final n in notes)Padding(padding:const EdgeInsets.only(right:6),
            child:ActionChip(label:Text(n,maxLines:1,overflow:TextOverflow.ellipsis),onPressed:(){widget.feedback(EntryCue.note);setState(()=>note.text=n);})),
        ])),
        const SizedBox(height:4),
        if(!keyboardOpen)keypad(keyHeight,scheme)else
          FilledButton(onPressed:()=>FocusScope.of(context).unfocus(),child:const Text('返回数字键盘')),
      ]));
  }

  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final keyboardOpen=MediaQuery.of(context).viewInsets.bottom>0;
    return PopScope(canPop:!changing&&!dragActive,child:Scaffold(
      appBar:AppBar(title:Text(widget.initial==null?'记一笔':'编辑账单'),
        leading:IconButton(tooltip:'取消',onPressed:changing||dragActive?null:()=>Navigator.pop(context),icon:const Icon(Icons.close))),
      body:GlassBackdrop(child:SafeArea(child:LayoutBuilder(builder:(context,constraints){
        final keyHeight=(constraints.maxHeight*.075).clamp(30.0,54.0).toDouble();
        if(foreignMode)return foreignBody(scheme,keyHeight,keyboardOpen);
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Padding(padding:const EdgeInsets.fromLTRB(14,2,14,5),child:Row(children:[
            Expanded(child:SegmentedButton<String>(segments:const [ButtonSegment(value:'expense',label:Text('支出')),
              ButtonSegment(value:'income',label:Text('收入'))],selected:{type},showSelectedIcon:false,
              onSelectionChanged:changing||dragActive?null:(v){FocusScope.of(context).unfocus();setState((){type=v.first;category=null;error=null;});})),
            const SizedBox(width:10),
            OutlinedButton.icon(key:const ValueKey('entry-date'),onPressed:changing||dragActive?null:chooseDate,
              icon:const Icon(Icons.calendar_today_outlined,size:17),label:Text(explicitDate?dateKey(date):'今天',
                style:const TextStyle(fontSize:12))),
          ])),
          Padding(padding:const EdgeInsets.symmetric(horizontal:14),child:Row(children:[
            Expanded(child:Text(editing?'长按排序 · 点击编辑':category==null?'选择分类':'已选 · $category',
              maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:13,color:scheme.onSurfaceVariant))),
            TextButton(onPressed:changing||dragActive?null:(){FocusScope.of(context).unfocus();setState(()=>editing=!editing);},
              child:Text(editing?'完成':'设置')),
            TextButton.icon(onPressed:changing||dragActive?null:()=>custom(),icon:const Icon(Icons.add,size:18),label:const Text('自定义')),
          ])),
          Expanded(child:categoryGrid(scheme)),
          if(category!=null&&!editing)amountPanel(scheme,keyHeight,keyboardOpen),
        ]);
      }))),
    ));
  }
}
