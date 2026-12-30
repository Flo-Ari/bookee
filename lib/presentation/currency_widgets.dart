part of 'ledger_app.dart';

class CurrencyScope extends InheritedWidget{
  final String code;
  const CurrencyScope({super.key,required this.code,required super.child});
  static String of(BuildContext context)=>context.dependOnInheritedWidgetOfExactType<CurrencyScope>()?.code??'CNY';
  @override bool updateShouldNotify(CurrencyScope oldWidget)=>code!=oldWidget.code;
}
String currencyMark(BuildContext context)=>currencyPrefix(CurrencyScope.of(context));

const _frequentCurrencies=['CNY','USD','USDT','USDC','EUR','HKD','JPY'];
List<String> get orderedCurrencies=>[..._frequentCurrencies,...currencies.keys.where((code)=>!_frequentCurrencies.contains(code))];

class CurrencyPicker extends StatelessWidget{
  final String selected;
  final String? excluded;
  final String title;
  const CurrencyPicker(this.selected,{super.key,this.excluded,this.title='选择基础货币'});
  @override Widget build(BuildContext context){
    final codes=orderedCurrencies.where((code)=>code!=excluded).toList();
    final scheme=Theme.of(context).colorScheme;
    return AlertDialog(
      title:Text(title),
      contentPadding:const EdgeInsets.fromLTRB(12,12,12,0),
      content:SizedBox(width:300,height:min(360.0,MediaQuery.sizeOf(context).height*.48),
        child:Scrollbar(child:ListView.separated(primary:true,key:const ValueKey('currency-picker-list'),itemCount:codes.length,
          separatorBuilder:(_,index)=>const Divider(height:1),
          itemBuilder:(context,index){
            final code=codes[index],active=code==selected;
            return Semantics(selected:active,button:true,child:ListTile(
              key:ValueKey('currency-option-$code'),
              title:Text(currencies[code]!,style:TextStyle(color:scheme.onSurface,fontWeight:active?FontWeight.w600:FontWeight.w400)),
              leading:SizedBox(width:48,child:Text(code,style:TextStyle(color:scheme.onSurface,fontWeight:FontWeight.w600))),
              trailing:active?Icon(Icons.check,color:scheme.onSurface):null,
              onTap:()=>Navigator.pop(context,code)));
          }))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消'))],
    );
  }
}

class _SourceCurrencyMenu extends StatefulWidget {
  const _SourceCurrencyMenu({required this.source,required this.codes,required this.rowHeight});
  final String source;
  final List<String> codes;
  final double rowHeight;

  @override
  State<_SourceCurrencyMenu> createState()=>_SourceCurrencyMenuState();
}

class _SourceCurrencyMenuState extends State<_SourceCurrencyMenu> {
  late final ScrollController scroll=ScrollController(
    initialScrollOffset:max(0,widget.codes.indexOf(widget.source))*widget.rowHeight,
  );

  @override
  void dispose(){scroll.dispose();super.dispose();}

  @override
  Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    return Material(key:const ValueKey('source-currency-menu'),color:scheme.surfaceContainer,
      elevation:8,borderRadius:BorderRadius.circular(12),clipBehavior:Clip.antiAlias,
      child:Scrollbar(controller:scroll,thumbVisibility:true,child:ListView.builder(
        key:const ValueKey('inline-currency-list'),controller:scroll,padding:EdgeInsets.zero,
        itemExtent:widget.rowHeight,itemCount:widget.codes.length,itemBuilder:(context,index){
          final code=widget.codes[index],selected=code==widget.source;
          return Semantics(selected:selected,button:true,child:InkWell(
            key:ValueKey('currency-option-$code'),onTap:()=>Navigator.pop(context,code),
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
              Expanded(child:Text(currencyTitle(code),maxLines:1,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:scheme.onSurface))),
              if(selected)Icon(Icons.check,color:scheme.primary,size:17),
            ])),
          ));
        },
      )),
    );
  }
}

typedef QuoteFetcher=Future<ExchangeQuote> Function(String from,String to);
