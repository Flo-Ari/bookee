part of 'ledger_app.dart';

const categoryIcons=<String,IconData>{
  'category':Icons.category_outlined,'food':Icons.restaurant,'travel':Icons.flight,'music':Icons.music_note,
  'bus':Icons.directions_bus,'bag':Icons.shopping_bag_outlined,'fitness':Icons.fitness_center,'medical':Icons.medical_services_outlined,
  'heart':Icons.favorite_outline,'snack':Icons.icecream_outlined,'ai':Icons.smart_toy_outlined,'chair':Icons.chair_outlined,
  'clothes':Icons.checkroom,'clean':Icons.cleaning_services_outlined,'invest':Icons.show_chart,'gift':Icons.card_giftcard,
  'devices':Icons.devices_other,'kitchen':Icons.soup_kitchen_outlined,'health':Icons.health_and_safety_outlined,'chat':Icons.forum_outlined,
  'service':Icons.support_agent,'school':Icons.school_outlined,'pet':Icons.pets,'hair':Icons.content_cut,'home':Icons.home_outlined,
  'camera':Icons.photo_camera_outlined,'book':Icons.menu_book,'beauty':Icons.face_retouching_natural,'delivery':Icons.local_shipping_outlined,
  'work':Icons.work_outline,'people':Icons.people_outline,'bank':Icons.account_balance_outlined,'percent':Icons.percent,
  'salary':Icons.payments_outlined,'coffee':Icons.coffee,'car':Icons.directions_car,'bicycle':Icons.pedal_bike,
  'game':Icons.sports_esports,'movie':Icons.movie_outlined,'phone':Icons.phone_android,'internet':Icons.wifi,
  'electric':Icons.bolt,'water':Icons.water_drop_outlined,'ticket':Icons.confirmation_number_outlined,'wallet':Icons.account_balance_wallet_outlined,
  'star':Icons.star_outline,'refund':Icons.replay,'bonus':Icons.emoji_events_outlined,'savings':Icons.savings_outlined,'plant':Icons.spa_outlined,
};
const defaultIcons={'旅行':'travel','餐饮':'food','娱乐':'music','交通':'bus','购物':'bag','健身':'fitness','医疗':'medical','对象':'heart',
  '零食':'snack','AI':'ai','居家':'chair','服饰':'clothes','日用':'clean','基金':'invest','礼':'gift','数码':'devices','厨房':'kitchen',
  '生理':'health','社交':'chat','服务':'service','学习':'school','宠物':'pet','发型':'hair','住房':'home','摄影':'camera','学业':'book',
  '美容':'beauty','快递':'delivery','工作':'work','亲友':'people','税':'bank','利息':'percent','工资':'salary','奖金':'bonus','退款':'refund','兼职':'work'};
String defaultIcon(String name)=>defaultIcons[name]??'category';
IconData iconFor(String name,[String? icon])=>categoryIcons[icon??defaultIcon(name)]??Icons.category_outlined;

class CategoryEditResult {
  final String? name,icon;
  const CategoryEditResult(this.name,this.icon);
  const CategoryEditResult.delete():name=null,icon=null;
  bool get deleted=>name==null;
}

class CategoryDialog extends StatefulWidget {
  final String? name;
  final String icon;
  final List<String> existing;
  const CategoryDialog({super.key,this.name,required this.icon,required this.existing});
  @override State<CategoryDialog> createState()=>_CategoryDialogState();
}
class _CategoryDialogState extends State<CategoryDialog>{
  late final TextEditingController controller=TextEditingController(text:widget.name??'');
  late String selected=categoryIcons.containsKey(widget.icon)?widget.icon:'category';
  String? error;
  @override void dispose(){controller.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.name==null?'自定义分类':'编辑分类'),
    content:SizedBox(width:320,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:controller,maxLength:30,decoration:InputDecoration(labelText:'分类名称',errorText:error)),
      SizedBox(height:220,child:GridView.count(crossAxisCount:5,mainAxisSpacing:5,crossAxisSpacing:5,children:[
        for(final e in categoryIcons.entries)Tooltip(message:e.key,child:InkWell(
          onTap:()=>setState(()=>selected=e.key),borderRadius:BorderRadius.circular(12),
          child:DecoratedBox(decoration:glassDecoration(context,radius:12,selected:selected==e.key),child:Icon(e.value,size:25))))
      ])),
    ]))),
    actions:[SizedBox(width:double.infinity,child:Row(children:[
      if(widget.name!=null)TextButton.icon(
        style:TextButton.styleFrom(foregroundColor:Theme.of(context).colorScheme.error,padding:const EdgeInsets.symmetric(horizontal:6)),
        onPressed:()=>Navigator.pop(context,const CategoryEditResult.delete()),
        icon:const Icon(Icons.delete_outline,size:18),label:const Text('删除')),
      const Spacer(),
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:(){
        final name=controller.text.trim();
        if(name.isEmpty||name.length>30){setState(()=>error='请输入 1–30 个字符');return;}
        if(name!=widget.name&&widget.existing.contains(name)){setState(()=>error='名称已存在');return;}
        Navigator.pop(context,CategoryEditResult(name,selected));
      },child:const Text('保存')),
    ]))],
  );
}

/// Popover opens beneath its trigger rather than expanding to a full-width dropdown.
class CompactChoice<T> extends StatelessWidget {
  final T value;
  final List<T> values;
  final String Function(T) label;
  final IconData? Function(T)? icon;
  final ValueChanged<T> onChange;
  final double maxMenuHeight;
  const CompactChoice({super.key,required this.value,required this.values,required this.label,required this.onChange,this.icon,this.maxMenuHeight=320});
  @override Widget build(BuildContext context)=>Builder(builder:(anchor)=>OutlinedButton(
    style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:10)),
    onPressed:()async{
      final box=anchor.findRenderObject() as RenderBox;
      final overlay=Overlay.of(anchor).context.findRenderObject() as RenderBox;
      final p=box.localToGlobal(Offset(0,box.size.height+6),ancestor:overlay);
      final style=Theme.of(anchor).textTheme.bodyMedium??const TextStyle(fontSize:14);
      final scaler=MediaQuery.textScalerOf(anchor);
      double textWidth(T v){
        final painter=TextPainter(text:TextSpan(text:label(v),style:style),
          textDirection:Directionality.of(anchor),textScaler:scaler)..layout();
        final width=painter.width;painter.dispose();return width;
      }
      double iconSpace(T v)=>(icon?.call(v)==null?0:26)+20;
      final available=max(48.0,overlay.size.width-24);
      final needed=values.fold<double>(0,(w,v)=>max(w,textWidth(v)+iconSpace(v)));
      final width=(needed+24).clamp(min(72.0,available),available).toDouble();
      double itemHeight(T v){
        final painter=TextPainter(text:TextSpan(text:label(v),style:style),
          textDirection:Directionality.of(anchor),textScaler:scaler,maxLines:2,ellipsis:'…')
          ..layout(maxWidth:max(1.0,width-24-iconSpace(v)));
        final height=max(44.0,painter.height+12);painter.dispose();return height;
      }
      final height=values.fold<double>(8,(h,v)=>h+itemHeight(v));
      final padding=MediaQuery.paddingOf(anchor);
      final below=overlay.size.height-p.dy-padding.bottom-12;
      final above=p.dy-box.size.height-6-padding.top-12;
      final openBelow=below>=min(height,120.0)||below>=above;
      final room=openBelow?below:above;
      final cap=min(maxMenuHeight,max(48.0,room));
      final menuHeight=min(height,cap);
      final left=(p.dx+(box.size.width-width)/2).clamp(12.0,max(12.0,overlay.size.width-width-12)).toDouble();
      final top=(openBelow?p.dy:p.dy-box.size.height-12-menuHeight)
        .clamp(padding.top+6,max(padding.top+6,overlay.size.height-padding.bottom-menuHeight-6)).toDouble();
      final picked=await showGeneralDialog<T>(context:anchor,
        barrierDismissible:true,barrierLabel:MaterialLocalizations.of(anchor).modalBarrierDismissLabel,
        barrierColor:const Color(0x22000000),transitionDuration:const Duration(milliseconds:140),
        pageBuilder:(route,_,__)=>Theme(data:bookeeTheme(Brightness.dark),
          child:Stack(children:[Positioned(left:left,top:top,width:width,height:menuHeight,
            child:GlassPanel(key:const ValueKey('glass-choice-menu'),radius:18,elevated:true,
              child:ListView(padding:const EdgeInsets.symmetric(vertical:4),children:[
                for(final v in values)Semantics(selected:v==value,button:true,
                  child:InkWell(onTap:()=>Navigator.pop(route,v),
                    child:Container(height:itemHeight(v),padding:const EdgeInsets.symmetric(horizontal:12),
                      color:v==value?Colors.white.withValues(alpha:.12):Colors.transparent,
                      child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                        if(icon?.call(v)!=null)...[Icon(icon!(v),size:18,color:Colors.white),const SizedBox(width:8)],
                        Flexible(child:Text(label(v),style:style.copyWith(color:Colors.white),
                          textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis)),
                        const SizedBox(width:4),
                        Icon(Icons.check,size:16,color:v==value?Colors.white:Colors.transparent),
                      ])))),
              ]))),
          ])));
      if(picked!=null&&anchor.mounted)onChange(picked);
    },child:Row(mainAxisSize:MainAxisSize.min,mainAxisAlignment:MainAxisAlignment.center,children:[
      if(icon?.call(value)!=null)...[Icon(icon!(value),size:18),const SizedBox(width:6)],
      Flexible(child:Text(label(value),maxLines:1,overflow:TextOverflow.ellipsis)),const Icon(Icons.arrow_drop_down),
    ])));
}

/// Shared read-only category picker using the same four-column tile layout as entry editing.
class CategoryGridChoice extends StatelessWidget {
  final String value;
  final List<String> values;
  final String Function(String) label;
  final IconData Function(String) icon;
  final ValueChanged<String> onChange;
  const CategoryGridChoice({super.key,required this.value,required this.values,required this.label,required this.icon,required this.onChange});
  @override Widget build(BuildContext context)=>OutlinedButton(
    style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:10)),
    onPressed:()async{
      FocusScope.of(context).unfocus();
      final picked=await showGlassSheet<String>(context:context,isScrollControlled:true,showDragHandle:true,
        builder:(sheet){
          final scheme=Theme.of(sheet).colorScheme;
          return SafeArea(child:LayoutBuilder(builder:(context,box){
            final width=min(box.maxWidth,480.0);
            final tile=(width-28-24)/4;
            final rows=(values.length+3)~/4;
            final height=min(MediaQuery.sizeOf(sheet).height*.59,rows*(tile+8)+12);
            return Center(heightFactor:1,child:SizedBox(width:width,height:height,child:GridView.builder(
              key:const ValueKey('category-choice-grid'),padding:const EdgeInsets.fromLTRB(14,4,14,8),
              gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:4,childAspectRatio:1,crossAxisSpacing:8,mainAxisSpacing:8),
              itemCount:values.length,itemBuilder:(context,index){
                final c=values[index],selected=c==value;
                return Semantics(selected:selected,button:true,child:Material(
                  color:glassTileColor(context,selected:selected),
                  shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14),side:BorderSide(color:selected?scheme.primary:scheme.outlineVariant)),
                  clipBehavior:Clip.antiAlias,child:InkWell(key:ValueKey('category-grid-choice-$c'),onTap:()=>Navigator.pop(sheet,c),
                    child:Center(child:Padding(padding:const EdgeInsets.all(5),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                      Icon(icon(c),size:27,color:selected?scheme.onPrimaryContainer:scheme.onSurfaceVariant),
                      const SizedBox(height:6),
                      Text(label(c),maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
                        style:TextStyle(fontSize:12,color:selected?scheme.onPrimaryContainer:scheme.onSurface,fontWeight:selected?FontWeight.w600:FontWeight.w400)),
                    ]))))));
              })));
          }));
        });
      if(picked!=null&&context.mounted)onChange(picked);
    },child:Row(mainAxisSize:MainAxisSize.min,mainAxisAlignment:MainAxisAlignment.center,children:[
      Icon(icon(value),size:18),const SizedBox(width:6),
      Flexible(child:Text(label(value),maxLines:1,overflow:TextOverflow.ellipsis)),const Icon(Icons.arrow_drop_down),
    ]));
}

class CloudConfigDialog extends StatefulWidget{
  final String url,token;
  const CloudConfigDialog(this.url,this.token,{super.key});
  @override State<CloudConfigDialog> createState()=>_CloudConfigDialogState();
}
class _CloudConfigDialogState extends State<CloudConfigDialog>{
  late final a=TextEditingController(text:widget.url),b=TextEditingController(text:widget.token);
  @override void dispose(){a.dispose();b.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Cloudflare'),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:a,decoration:const InputDecoration(labelText:'Worker 地址'),keyboardType:TextInputType.url),
      const SizedBox(height:12),TextField(controller:b,obscureText:true,decoration:const InputDecoration(labelText:'私有访问令牌')),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
      FilledButton(onPressed:()=>Navigator.pop(context,(a.text,b.text)),child:const Text('保存'))]);
}
