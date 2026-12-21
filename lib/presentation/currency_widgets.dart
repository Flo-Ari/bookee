part of 'ledger_app.dart';

class CurrencyScope extends InheritedWidget{
  final String code;
  const CurrencyScope({super.key,required this.code,required super.child});
  static String of(BuildContext context)=>context.dependOnInheritedWidgetOfExactType<CurrencyScope>()?.code??'CNY';
  @override bool updateShouldNotify(CurrencyScope oldWidget)=>code!=oldWidget.code;
}
String currencyMark(BuildContext context)=>currencyPrefix(CurrencyScope.of(context));

class CurrencyPicker extends StatelessWidget{
  final String selected;
  const CurrencyPicker(this.selected,{super.key});
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('选择基础货币'),
    content:SizedBox(width:300,height:360,child:ListView(children:[
      for(final code in currencies.keys)ListTile(title:Text(currencyTitle(code)),trailing:code==selected?const Icon(Icons.check):null,
        onTap:()=>Navigator.pop(context,code)),
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消'))],
  );
}

typedef QuoteFetcher=Future<ExchangeQuote> Function(String from,String to);
class CurrencyConversionDialog extends StatefulWidget{
  final String target;
  final int cents;
  final QuoteFetcher fetchQuote;
  const CurrencyConversionDialog({super.key,required this.target,required this.cents,this.fetchQuote=ExchangeRates.fetch});
  @override State<CurrencyConversionDialog> createState()=>_CurrencyConversionDialogState();
}
class _CurrencyConversionDialogState extends State<CurrencyConversionDialog>{
  late String source=widget.target=='USD'?'CNY':'USD';
  ExchangeQuote? quote;
  int? converted;
  bool loading=false;
  String? error;
  Future<void> fetch()async{
    if(loading)return;
    setState((){loading=true;error=null;quote=null;converted=null;});
    try{
      final q=await widget.fetchQuote(source,widget.target);
      if(q.from!=source||q.to!=widget.target)throw const FormatException('报价币种不匹配');
      final result=q.convert(widget.cents);
      if(mounted)setState((){quote=q;converted=result;});
    }catch(e){if(mounted)setState(()=>error='无法获取或使用汇率：$e');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override Widget build(BuildContext context){
    final q=quote,scheme=Theme.of(context).colorScheme;
    return AlertDialog(title:const Text('货币换算'),
      content:SizedBox(width:320,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('原金额',style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:6),
        Text(money(widget.cents),style:Theme.of(context).textTheme.headlineMedium),
        DropdownButtonFormField<String>(initialValue:source,isExpanded:true,
          decoration:const InputDecoration(labelText:'来源货币'),
          items:[for(final c in currencies.keys.where((c)=>c!=widget.target))DropdownMenuItem(value:c,child:Text(currencyTitle(c)))],
          onChanged:loading?null:(v)=>setState((){source=v!;quote=null;converted=null;error=null;})),
        const SizedBox(height:12),
        Text('记入 ${currencyTitle(widget.target)}'),
        if(converted!=null)Text('${currencyPrefix(widget.target)}${money(converted!)}',style:Theme.of(context).textTheme.headlineSmall),
        if(q!=null)...[
          Text('1 ${q.from} ≈ ${q.rateText} ${q.to}',style:Theme.of(context).textTheme.bodySmall),
          Text('Coinbase · 获取于 ${q.fetchedAt.toLocal().toString().substring(0,19)}',style:Theme.of(context).textTheme.bodySmall),
        ],
        if(error!=null)Text(error!,style:TextStyle(color:scheme.error)),
        const SizedBox(height:10),
        OutlinedButton.icon(onPressed:loading?null:fetch,icon:loading?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.refresh),
          label:Text(loading?'获取中…':'获取最新汇率')),
        Text('参考报价，实际成交价可能不同；稳定币不按固定 1 美元计算。',style:Theme.of(context).textTheme.bodySmall),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
        FilledButton(key:const ValueKey('apply-conversion'),onPressed:converted==null||loading?null:()=>Navigator.pop(context,converted),child:const Text('应用金额'))],
    );
  }
}
