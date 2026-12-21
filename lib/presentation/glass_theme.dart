part of 'ledger_app.dart';

// Cool translucent glass: frosted surfaces with enough density to protect text.
Color glassBase(Brightness brightness)=>brightness==Brightness.dark?const Color(0xFF18263A):const Color(0xFFE9F5FF);
ThemeData bookeeTheme(Brightness brightness) {
  final dark=brightness==Brightness.dark;
  final scheme=ColorScheme.fromSeed(seedColor:const Color(0xFF579AD0),brightness:brightness).copyWith(
    primary:dark?const Color(0xFF9CD6FF):const Color(0xFF2866A4),
    onPrimary:dark?const Color(0xFF13273C):Colors.white,
    primaryContainer:dark?const Color(0xFF365C80):const Color(0xFFDAEDFF),
    onPrimaryContainer:dark?Colors.white:const Color(0xFF13273C),
    secondary:dark?const Color(0xFFC1E0F4):const Color(0xFF38647D),
    onSecondary:dark?Colors.black:Colors.white,
    secondaryContainer:dark?const Color(0xFF2D465F):const Color(0xFFD9EAF6),
    onSecondaryContainer:dark?Colors.white:Colors.black,
    tertiary:dark?const Color(0xFFBAE3DE):const Color(0xFF347A76),
    tertiaryContainer:dark?const Color(0xFF335C65):const Color(0xFFD7F3EE),
    onTertiaryContainer:dark?Colors.white:Colors.black,
    surface:dark?Colors.black:Colors.white,
    surfaceTint:Colors.transparent,
    surfaceContainerLowest:dark?const Color(0xFF13273C):const Color(0xFFF5FAFF),
    surfaceContainerLow:dark?const Color(0xFF263B54):const Color(0xFFEDF6FD),
    surfaceContainer:dark?const Color(0xFF31465F):const Color(0xFFF0F6FB),
    surfaceContainerHigh:dark?const Color(0xFF405770):const Color(0xFFE1EDF8),
    surfaceContainerHighest:dark?const Color(0xFF4D6581):const Color(0xFFD4E7F6),
    onSurface:dark?const Color(0xFFF4FAFF):const Color(0xFF18324B),
    onSurfaceVariant:dark?const Color(0xFFD0E3F1):const Color(0xFF2D465F),
    outline:dark?const Color(0xFF839BB2):const Color(0xFF6285A2),
    outlineVariant:dark?const Color(0xFF59728B):const Color(0xFFB7D2E7),
  );
  final edge=BorderSide(color:Colors.white.withValues(alpha:dark ? .55: .92),width:1);
  final rounded=RoundedRectangleBorder(borderRadius:BorderRadius.circular(24),side:edge);
  final glass=glassOverlayColor(dark);
  return ThemeData(useMaterial3:true,colorScheme:scheme,scaffoldBackgroundColor:glassBase(brightness),
    dividerColor:scheme.outlineVariant.withValues(alpha:.38),
    navigationBarTheme:NavigationBarThemeData(backgroundColor:Colors.transparent,indicatorColor:scheme.primaryContainer.withValues(alpha:.66),elevation:0,height:64),
    appBarTheme:AppBarTheme(backgroundColor:Colors.transparent,foregroundColor:scheme.onSurface,elevation:0,scrolledUnderElevation:0,centerTitle:true),
    inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:glassTileColorFor(dark),
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:edge),
      enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:edge),
      focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide(color:scheme.primary))),
    cardTheme:CardThemeData(color:glass,elevation:0,shape:rounded),
    dialogTheme:DialogThemeData(backgroundColor:glass,surfaceTintColor:Colors.transparent,shape:rounded,elevation:8),
    bottomSheetTheme:BottomSheetThemeData(backgroundColor:glass,surfaceTintColor:Colors.transparent,
      shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(28)))),
    popupMenuTheme:PopupMenuThemeData(color:glass,surfaceTintColor:Colors.transparent,shape:rounded,elevation:8),
    dropdownMenuTheme:DropdownMenuThemeData(menuStyle:MenuStyle(backgroundColor:WidgetStatePropertyAll(glass),surfaceTintColor:const WidgetStatePropertyAll(Colors.transparent),shape:WidgetStatePropertyAll(rounded))),
    outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
      backgroundColor:glassTileColorFor(dark),shape:const StadiumBorder(),side:edge)),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(shape:const StadiumBorder())),
    segmentedButtonTheme:SegmentedButtonThemeData(style:ButtonStyle(
      side:const WidgetStatePropertyAll(BorderSide.none),
      backgroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.selected)?scheme.primaryContainer.withValues(alpha:.74):glassTileColorFor(dark)),
      foregroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.selected)?scheme.onPrimaryContainer:scheme.onSurfaceVariant),
      shape:const WidgetStatePropertyAll(StadiumBorder()))),
    floatingActionButtonTheme:FloatingActionButtonThemeData(backgroundColor:scheme.primaryContainer,
      foregroundColor:scheme.onPrimaryContainer,shape:StadiumBorder(side:edge),elevation:0),
  );
}

// Always give floating surfaces a real tint, even on the web or without blur.
Color glassOverlayColor(bool dark)=>dark?const Color(0xE62D4865):const Color(0xF5F1F9FF);
Color glassTileColorFor(bool dark)=>dark?const Color(0xB84C6983):const Color(0xE6FFFFFF);
Color glassTileColor(BuildContext context,{bool selected=false}) {
  final scheme=Theme.of(context).colorScheme;
  return selected?scheme.primaryContainer.withValues(alpha:.80):glassTileColorFor(scheme.brightness==Brightness.dark);
}

BoxDecoration glassDecoration(BuildContext context,{double radius=24,bool selected=false,bool elevated=false}) {
  final scheme=Theme.of(context).colorScheme;
  final dark=scheme.brightness==Brightness.dark;
  final colors=selected
    ? (dark?const [Color(0xE868A4C9),Color(0xE83B6085)]:const [Color(0xFFF3FAFF),Color(0xE6D7EAFA)])
    : elevated
      ? (dark?const [Color(0xEB456789),Color(0xE62D4865)]:const [Color(0xF8FFFFFF),Color(0xF2E5F4FF)])
      : (dark?const [Color(0xB8496685),Color(0xB32D445F)]:const [Color(0xDFFFFFFF),Color(0xBBD9ECF9)]);
  return BoxDecoration(
    borderRadius:BorderRadius.circular(radius),
    gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:colors),
    border:Border.all(color:Colors.white.withValues(alpha:dark ? .58: .92),width:1),
  );
}

class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding,margin;
  final double radius;
  final bool blur,elevated;
  const GlassPanel({super.key,required this.child,this.padding=EdgeInsets.zero,this.margin=EdgeInsets.zero,this.radius=24,this.blur=true,this.elevated=false});
  @override Widget build(BuildContext context) {
    final content=DecoratedBox(decoration:glassDecoration(context,radius:radius,elevated:elevated),
      child:Material(type:MaterialType.transparency,child:Padding(padding:padding,child:child)));
    return Padding(padding:margin,child:ClipRRect(borderRadius:BorderRadius.circular(radius),
      child:blur?BackdropFilter(filter:ImageFilter.blur(sigmaX:22,sigmaY:22),child:content):content));
  }
}

// A modal uses the blue graphite regular material and white labels in both app themes.
// BackdropFilter blurs the underlying screen; the tinted surface is independently legible.
Future<T?> showGlassDialog<T>({required BuildContext context,required WidgetBuilder builder}) =>
  showDialog<T>(context:context,barrierColor:const Color(0x66000000),
    builder:(routeContext)=>BackdropFilter(filter:ImageFilter.blur(sigmaX:14,sigmaY:14),
      child:Theme(data:bookeeTheme(Brightness.dark),child:Builder(builder:builder))));

Future<T?> showGlassSheet<T>({required BuildContext context,required WidgetBuilder builder,
  bool showDragHandle=false,bool isScrollControlled=false}) =>
  showModalBottomSheet<T>(context:context,showDragHandle:false,isScrollControlled:isScrollControlled,
    backgroundColor:Colors.transparent,barrierColor:const Color(0x66000000),
    builder:(_)=>Theme(data:bookeeTheme(Brightness.dark),child:GlassPanel(radius:28,elevated:true,
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        if(showDragHandle)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Container(width:34,height:4,
          decoration:BoxDecoration(color:Colors.white54,borderRadius:BorderRadius.circular(3)))),
        Flexible(child:Builder(builder:builder)),
      ]))));

class GlassBackdrop extends StatelessWidget {
  final Widget child;
  const GlassBackdrop({super.key,required this.child});
  @override Widget build(BuildContext context)=>Stack(fit:StackFit.expand,children:[
    Positioned.fill(child:IgnorePointer(child:RepaintBoundary(child:CustomPaint(
      painter:_WaterLightPainter(Theme.of(context).brightness==Brightness.dark))))),
    child,
  ]);
}

class _WaterLightPainter extends CustomPainter {
  final bool dark;
  const _WaterLightPainter(this.dark);
  @override void paint(Canvas canvas,Size size) {
    final rect=Offset.zero&size;
    final colors=dark?const [Color(0xFF365773),Color(0xFF16243A),Color(0xFF263D5D)]:
      const [Color(0xFFF8FCFF),Color(0xFFD9F0FF),Color(0xFFEAF7F6)];
    canvas.drawRect(rect,Paint()..shader=LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors:colors,stops:const [0,.55,1]).createShader(rect));
    // Very soft neutral highlights; no opaque white wedges between widgets.
    final halo=Rect.fromCircle(center:Offset(size.width*.18,size.height*.22),radius:size.height*.58);
    canvas.drawRect(rect,Paint()..shader=RadialGradient(colors:[
      Colors.white.withValues(alpha:dark ? .09:.30),Colors.white.withValues(alpha:0),
    ]).createShader(halo));
  }
  @override bool shouldRepaint(covariant _WaterLightPainter oldDelegate)=>oldDelegate.dark!=dark;
}

/// Hides aggregate amounts without touching storage or the original transactions.
class TotalsVisibility extends InheritedWidget {
  final bool hidden;
  const TotalsVisibility({super.key,required this.hidden,required super.child});
  static bool of(BuildContext context)=>context.dependOnInheritedWidgetOfExactType<TotalsVisibility>()?.hidden??false;
  @override bool updateShouldNotify(TotalsVisibility oldWidget)=>hidden!=oldWidget.hidden;
}
String displayTotal(BuildContext context,int cents)=>TotalsVisibility.of(context)?'••••':money(cents);
