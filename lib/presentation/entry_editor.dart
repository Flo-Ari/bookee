part of 'ledger_app.dart';

class Editor extends StatefulWidget {
  final LedgerSnapshot data;
  final LedgerService service;
  final LedgerEntry? initial;
  final DateTime? initialDate;
  final EntryFeedback feedback;
  final VoidCallback? onSaveGesture;
  final Future<void> Function(LedgerEntry)? onSubmit;
  final QuoteFetcher fetchQuote;
  const Editor(this.data,this.service,{super.key,this.initial,this.initialDate,this.feedback=silentEntryFeedback,this.onSaveGesture,this.onSubmit,this.fetchQuote=ExchangeRates.fetch});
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
  bool foreignMode=false,quoteLoading=false;
  bool keypadCollapsed=false;
  String? foreignSource,quoteError;
  final sourceAnchor=LayerLink();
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

  @override void didUpdateWidget(covariant Editor oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.data!=widget.data)data=widget.data;
  }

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

  Future<void> save() async {
    if(category==null||changing)return;
    final cents=foreignMode?convertedCents:amount.validCents;
    if(cents==null){
      setState(()=>error=foreignMode?'请选择原币种、获取汇率并输入有效金额':'请输入有效的正金额（最多两位小数）');
      return;
    }
    widget.onSaveGesture?.call();
    FocusScope.of(context).unfocus();
    final id=widget.initial?.id??List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    final now=DateTime.now();
    final entryTime=widget.initial!=null?widget.initial!.time:(dateKey(date)==dateKey(now)?timeKey(now):null);
    final entry=LedgerEntry(id:id,type:type,category:category!,note:note.text.trim(),date:dateKey(date),cents:cents,tags:tags,time:entryTime);
    final submit=widget.onSubmit;
    if(submit==null){Navigator.pop(context,entry);return;}
    setState(()=>changing=true);
    try{
      await submit(entry);
      if(!mounted)return;
      note.clear();
      setState((){
        category=null;date=DateTime.now();explicitDate=false;tags=[];keypadCollapsed=false;
        amount=const AmountDraft();replaceInitialAmount=false;error=null;
        quoteGeneration++;foreignMode=false;foreignSource=null;foreignQuote=null;
        quoteLoading=false;quoteError=null;ordinaryAmount=null;ordinaryReplace=false;
      });
    }catch(_){
      if(mounted)setState(()=>error='保存失败，请重试');
    }finally{if(mounted)setState(()=>changing=false);}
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
          else{widget.feedback(EntryCue.category);FocusScope.of(context).unfocus();setState((){category=c;error=null;keypadCollapsed=false;});}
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
      foreignMode=true;foreignSource='USD';
      foreignQuote=null;quoteError=null;error=null;
      amount=const AmountDraft();replaceInitialAmount=false;
    });
    unawaited(refreshQuote());
  }
  void exitConversion(){
    quoteGeneration++;
    setState((){
      foreignMode=false;quoteLoading=false;foreignQuote=null;
      foreignSource=null;quoteError=null;error=null;
      amount=ordinaryAmount??const AmountDraft();replaceInitialAmount=ordinaryReplace;
    });
  }
  Future<void> chooseSource(BuildContext anchor) async {
    final card=anchor.findRenderObject()! as RenderBox;
    final size=card.size;
    final overlay=Navigator.of(anchor).overlay!.context.findRenderObject()! as RenderBox;
    final top=card.localToGlobal(Offset.zero,ancestor:overlay).dy;
    final below=overlay.size.height-top-size.height-8;
    final above=top-8;
    const rowHeight=44.0;
    const desiredHeight=rowHeight*4;
    final openAbove=below<rowHeight*3&&above>below;
    final height=min(desiredHeight,max(rowHeight,openAbove?above:below));
    final source=foreignSource!;
    final code=await showGeneralDialog<String>(context:anchor,useRootNavigator:false,
      barrierDismissible:true,barrierLabel:MaterialLocalizations.of(anchor).modalBarrierDismissLabel,
      barrierColor:Colors.transparent,transitionDuration:Duration.zero,
      pageBuilder:(_,__,___)=>Align(alignment:Alignment.topLeft,child:CompositedTransformFollower(
        link:sourceAnchor,showWhenUnlinked:false,
        targetAnchor:openAbove?Alignment.topLeft:Alignment.bottomLeft,
        followerAnchor:openAbove?Alignment.bottomLeft:Alignment.topLeft,offset:Offset(0,openAbove?-4:4),
        child:SizedBox(width:size.width,height:height,child:_SourceCurrencyMenu(source:source,
          codes:orderedCurrencies.where((code)=>code!=data.baseCurrency||code=="USD").toList(),
          rowHeight:rowHeight)),
      )),
    );
    if(!mounted||!foreignMode||code==null)return;
    if(foreignSource==code&&(foreignQuote!=null||quoteLoading))return;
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

  static const conversionRowHeight=48.0;

  Widget conversionRow(ColorScheme scheme){
    final quote=foreignQuote,result=convertedCents;
    final rate=quote==null?null:
      "1 ${quote.from} ≈ ${quote.rateText} ${quote.to} · ${quote.fetchedAt.toLocal().toString().substring(11,16)}";
    return SizedBox(height:conversionRowHeight,child:Row(children:[
      Expanded(child:CompositedTransformTarget(link:sourceAnchor,child:Builder(builder:(anchor)=>
        OutlinedButton(key:const ValueKey("choose-source-currency"),onPressed:()=>chooseSource(anchor),
          style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:10),
            minimumSize:const Size(0,conversionRowHeight),tapTargetSize:MaterialTapTargetSize.shrinkWrap),
          child:Row(children:[
            Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('原币种',style:TextStyle(fontSize:11)),
              Text(currencyTitle(foreignSource!),maxLines:1,overflow:TextOverflow.ellipsis),
            ])),
            const Icon(Icons.arrow_drop_down),
          ])),
      ))),
      const SizedBox(width:8),
      Expanded(child:Row(children:[
        Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            SizedBox(height:12,child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
              child:Text('入账 · ${data.baseCurrency}',style:TextStyle(fontSize:11,color:scheme.onSurfaceVariant)))),
            SizedBox(height:22,child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
              child:Text(result==null?'—':'${currencyPrefix(data.baseCurrency)}${money(result)}',
                key:const ValueKey('converted-amount'),style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600)))),
            if(rate!=null||quoteError!=null)SizedBox(height:12,child:FittedBox(fit:BoxFit.scaleDown,
              alignment:Alignment.centerLeft,child:Text(quoteError??rate!,style:TextStyle(fontSize:10,
                color:quoteError==null?scheme.onSurfaceVariant:scheme.error)))),
          ],
        )),
        if(quoteLoading)const Padding(padding:EdgeInsets.symmetric(horizontal:12),child:
          SizedBox.square(dimension:18,child:CircularProgressIndicator(strokeWidth:2)))
        else IconButton(key:const ValueKey("refresh-exchange-rate"),tooltip:"刷新汇率",
          onPressed:refreshQuote,icon:const Icon(Icons.refresh)),
      ])),
    ]));
  }

  Widget conversionToggle()=>Align(alignment:Alignment.centerRight,child:SizedBox(width:126,height:36,child:TextButton(
        key:const ValueKey('amount-key-convert'),onPressed:changing?null:(foreignMode?exitConversion:convertAmount),
        style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:12)),
        child:Row(children:[
          const Icon(Icons.currency_exchange,size:17),const SizedBox(width:8),
          Flexible(child:Text(foreignMode?'普通记账':'换算 · ${data.baseCurrency}',maxLines:1,overflow:TextOverflow.ellipsis)),
        ]),
      )));

  Widget keypad(double keyHeight,ColorScheme scheme){
    const keys=[['7','8','9','+'],['4','5','6','-'],['1','2','3','clear'],['.','0','backspace','done']];
    // Fund the conversion row from the digit grid so the toggle and controls above it stay put.
    final digitHeight=foreignMode?keyHeight-conversionRowHeight/keys.length:keyHeight;
    return Column(key:const ValueKey('amount-keypad'),children:[
      if(foreignMode) conversionRow(scheme),
      for(final row in keys) Row(children:[
        for(final key in row) Expanded(child:Padding(padding:const EdgeInsets.all(3),
          child:SizedBox(height:digitHeight,child:Material(
            color:key=='done'?scheme.primary:key=='+'||key=='-'||key=='clear'||key=='backspace'?scheme.secondaryContainer:glassTileColor(context),
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12),side:BorderSide(color:key=='done'?scheme.primary:scheme.outlineVariant)),clipBehavior:Clip.antiAlias,
            child:InkWell(key:ValueKey('amount-key-$key'),onTap:changing?null:()=>key=='done'?save():pressAmount(key),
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
        SizedBox(height:38,child:Row(children:[
          Expanded(flex:3,child:Align(alignment:Alignment.centerLeft,child:IconButton(
            key:const ValueKey('toggle-entry-keypad'),tooltip:keypadCollapsed?'显示数字键盘':'收起数字键盘',
            constraints:const BoxConstraints.tightFor(width:38,height:38),padding:EdgeInsets.zero,
            style:IconButton.styleFrom(backgroundColor:scheme.brightness==Brightness.dark?Colors.white:Colors.transparent),
            onPressed:changing?null:(){FocusScope.of(context).unfocus();setState(()=>keypadCollapsed=!keypadCollapsed);},
            icon:Icon(keypadCollapsed?Icons.arrow_drop_up:Icons.arrow_drop_down,color:Colors.black),
          ))),
          Expanded(flex:4,child:Text(category!,key:const ValueKey('amount-category'),textAlign:TextAlign.center,
            style:TextStyle(color:scheme.onSurfaceVariant,fontSize:13),maxLines:1,overflow:TextOverflow.ellipsis)),
          Expanded(flex:3,child:Semantics(label:"金额",child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerRight,
            child:Text("${currencyPrefix(foreignSource??data.baseCurrency)}${amount.expression.isEmpty?"0.00":amount.expression}",
              key:ValueKey(foreignMode?"foreign-amount-display":"amount-display"),
              style:TextStyle(fontSize:30,fontWeight:FontWeight.w700,color:scheme.onSurface))))),
        ])),
        SizedBox(height:18,child:Align(alignment:Alignment.centerRight,child:
          Text(error??(amount.hasOperation&&total!=null?"= ${currencyPrefix(foreignSource??data.baseCurrency)}${money(total)}":""),
            maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:error==null?scheme.onSurfaceVariant:scheme.error,fontSize:12)))),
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
        if(notes.isNotEmpty&&!keyboardOpen)SizedBox(height:40,child:ListView(key:const ValueKey('recent-entry-notes'),
          scrollDirection:Axis.horizontal,padding:EdgeInsets.zero,children:[
          for(final n in notes)Padding(padding:const EdgeInsets.only(right:6),
            child:ActionChip(label:Text(n,maxLines:1,overflow:TextOverflow.ellipsis),onPressed:(){widget.feedback(EntryCue.note);setState(()=>note.text=n);})),
        ])),
        const SizedBox(height:4),
        if(!keyboardOpen&&!keypadCollapsed)...[conversionToggle(),keypad(keyHeight,scheme)]
        else if(keyboardOpen&&!keypadCollapsed)
          FilledButton(onPressed:()=>FocusScope.of(context).unfocus(),child:const Text('返回数字键盘')),
      ]));
  }

  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final keyboardOpen=MediaQuery.of(context).viewInsets.bottom>0;
    final form=LayoutBuilder(builder:(context,constraints){
        final keyHeightFactor=widget.onSubmit==null ? .083 : .071;
        final keyHeight=(constraints.maxHeight*keyHeightFactor).clamp(32.0,56.0).toDouble();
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
              child:Text(editing?'完成':'分类设置')),
            TextButton.icon(onPressed:changing||dragActive?null:()=>custom(),icon:const Icon(Icons.add,size:18),label:const Text('自定义')),
          ])),
          Expanded(child:categoryGrid(scheme)),
          if(category!=null&&!editing)amountPanel(scheme,keyHeight,keyboardOpen),
        ]);
      });
    if(widget.onSubmit!=null)return form;
    return PopScope(canPop:!changing&&!dragActive,child:Scaffold(
      appBar:AppBar(title:Text(widget.initial==null?'记账':'编辑账单'),
        leading:IconButton(tooltip:'取消',onPressed:changing||dragActive?null:()=>Navigator.pop(context),icon:const Icon(Icons.close))),
      body:GlassBackdrop(child:SafeArea(child:form)),
    ));
  }
}
