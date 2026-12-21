part of 'ledger_app.dart';

// Neutral translucent glass over one continuous graphite/silver backdrop.
Color glassBase(Brightness brightness)=>brightness==Brightness.dark?const Color(0xFF252629):const Color(0xFFDADBDD);
ThemeData bookeeTheme(Brightness brightness) {
  final dark=brightness==Brightness.dark;
  final scheme=ColorScheme.fromSeed(seedColor:const Color(0xFF767676),brightness:brightness).copyWith(
    primary:dark?const Color(0xFFE9E9E9):const Color(0xFF303030),
    onPrimary:dark?const Color(0xFF202020):Colors.white,
    primaryContainer:dark?const Color(0xFF535353):const Color(0xFFC7C7C7),
    onPrimaryContainer:dark?Colors.white:const Color(0xFF202020),
    secondary:dark?const Color(0xFFD2D2D2):const Color(0xFF505050),
    onSecondary:dark?Colors.black:Colors.white,
    secondaryContainer:dark?const Color(0xFF414141):const Color(0xFFD4D4D4),
    onSecondaryContainer:dark?Colors.white:Colors.black,
    tertiary:dark?const Color(0xFFCCCCCC):const Color(0xFF555555),
    tertiaryContainer:dark?const Color(0xFF464646):const Color(0xFFD8D8D8),
    onTertiaryContainer:dark?Colors.white:Colors.black,
    surface:dark?Colors.black:Colors.white,
    surfaceTint:Colors.transparent,
    surfaceContainerLowest:dark?const Color(0xFF202020):const Color(0xFFECECEC),
    surfaceContainerLow:dark?const Color(0xFF333333):const Color(0xFFE4E4E4),
    surfaceContainer:dark?const Color(0xFF3B3B3B):const Color(0xFFDCDCDC),
    surfaceContainerHigh:dark?const Color(0xFF454545):const Color(0xFFD0D0D0),
    surfaceContainerHighest:dark?const Color(0xFF515151):const Color(0xFFC5C5C5),
    onSurface:dark?const Color(0xFFF7F7F7):const Color(0xFF171717),
    onSurfaceVariant:dark?const Color(0xFFCECECE):const Color(0xFF414141),
    outline:dark?const Color(0xFF929292):const Color(0xFF797979),
    outlineVariant:dark?const Color(0xFF5C5C5C):const Color(0xFFB9B9B9),
  );
  final edge=BorderSide(color:dark?Colors.white.withValues(alpha:.18):Colors.white.withValues(alpha:.66),width:.8);
  final rounded=RoundedRectangleBorder(borderRadius:BorderRadius.circular(24),side:edge);
  final glass=dark?const Color(0xFF414141).withValues(alpha:.89):const Color(0xFFE6E6E6).withValues(alpha:.92);
  return ThemeData(useMaterial3:true,colorScheme:scheme,scaffoldBackgroundColor:glassBase(brightness),
    dividerColor:scheme.outlineVariant.withValues(alpha:.38),
    navigationBarTheme:NavigationBarThemeData(backgroundColor:Colors.transparent,indicatorColor:scheme.primaryContainer.withValues(alpha:.66),elevation:0,height:64),
    appBarTheme:AppBarTheme(backgroundColor:Colors.transparent,foregroundColor:scheme.onSurface,elevation:0,scrolledUnderElevation:0,centerTitle:true),
    inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:glassTileColorFor(dark),
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:edge),
      enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:edge),
      focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide(color:scheme.primary))),
    cardTheme:CardThemeData(color:glass,elevation:0,shape:rounded),
    dialogTheme:DialogThemeData(backgroundColor:glass,surfaceTintColor:Colors.transparent,shape:rounded),
    bottomSheetTheme:BottomSheetThemeData(backgroundColor:glass,surfaceTintColor:Colors.transparent,
      shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(28)))),
    popupMenuTheme:PopupMenuThemeData(color:glass,surfaceTintColor:Colors.transparent,shape:rounded),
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

Color glassTileColorFor(bool dark)=>Colors.white.withValues(alpha:dark ? .10:.35);
Color glassTileColor(BuildContext context,{bool selected=false}) {
  final scheme=Theme.of(context).colorScheme;
  return selected?scheme.primaryContainer.withValues(alpha:.80):glassTileColorFor(scheme.brightness==Brightness.dark);
}

BoxDecoration glassDecoration(BuildContext context,{double radius=24,bool selected=false}) {
  final scheme=Theme.of(context).colorScheme;
  final dark=scheme.brightness==Brightness.dark;
  return BoxDecoration(
    borderRadius:BorderRadius.circular(radius),
    gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[
      (selected?scheme.primaryContainer:Colors.white).withValues(alpha:dark ? .20:.55),
      Colors.white.withValues(alpha:dark ? .08:.16),
      Colors.white.withValues(alpha:dark ? .035:.04),
    ],stops:const [0,.52,1]),
    border:Border.all(color:Colors.white.withValues(alpha:dark ? .23:.64),width:.9),
  );
}

class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding,margin;
  final double radius;
  final bool blur;
  const GlassPanel({super.key,required this.child,this.padding=EdgeInsets.zero,this.margin=EdgeInsets.zero,this.radius=24,this.blur=true});
  @override Widget build(BuildContext context) {
    final content=DecoratedBox(decoration:glassDecoration(context,radius:radius),
      child:Material(type:MaterialType.transparency,child:Padding(padding:padding,child:child)));
    return Padding(padding:margin,child:ClipRRect(borderRadius:BorderRadius.circular(radius),
      child:blur?BackdropFilter(filter:ImageFilter.blur(sigmaX:16,sigmaY:16),child:content):content));
  }
}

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
    final colors=dark?const [Color(0xFF383838),Color(0xFF202020),Color(0xFF353535)]:
      const [Color(0xFFE5E5E5),Color(0xFFD0D0D0),Color(0xFFE1E1E1)];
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
