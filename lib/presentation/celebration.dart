part of 'ledger_app.dart';

/// A brief, non-interactive paper confetti burst after a successful save.
class Celebration extends StatefulWidget {
  final VoidCallback onEnd;
  final bool reducedMotion;
  const Celebration({super.key,required this.onEnd,this.reducedMotion=false});
  @override State<Celebration> createState()=>_CelebrationState();
}
class _CelebrationState extends State<Celebration> with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  @override void initState(){
    super.initState();
    controller=AnimationController(vsync:this,
      duration:Duration(milliseconds:widget.reducedMotion?550:1750),animationBehavior:AnimationBehavior.preserve)
      ..addStatusListener((status){if(status==AnimationStatus.completed&&mounted)widget.onEnd();})
      ..forward();
  }
  @override void dispose(){controller.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>IgnorePointer(child:RepaintBoundary(
    child:AnimatedBuilder(animation:controller,builder:(_,child)=>CustomPaint(painter:_ConfettiPainter(controller.value,widget.reducedMotion))),
  ));
}

class _ConfettiPainter extends CustomPainter {
  final double t;
  final bool reducedMotion;
  const _ConfettiPainter(this.t,this.reducedMotion);
  static const colors=[Color(0xFFE95973),Color(0xFFEFA74A),Color(0xFFF4D458),
    Color(0xFF53B6AD),Color(0xFF80A4F0),Color(0xFFA38BE0)];
  @override void paint(Canvas canvas,Size size){
    if(reducedMotion){
      final center=Offset(size.width*.5,size.height*.40);
      final a=((1-t)/.25).clamp(0.0,1.0).toDouble();
      canvas.drawCircle(center,28,Paint()..color=const Color(0xFF47B8A3).withValues(alpha:a*.93));
      canvas.drawPath(Path()..moveTo(center.dx-12,center.dy)..lineTo(center.dx-3,center.dy+9)..lineTo(center.dx+13,center.dy-9),
        Paint()..color=Colors.white.withValues(alpha:a)..style=PaintingStyle.stroke..strokeWidth=3..strokeCap=StrokeCap.round..strokeJoin=StrokeJoin.round);
      return;
    }
    canvas.save();
    canvas.clipRect(Offset.zero&size);
    final random=Random(241);
    final paint=Paint();
    for(var i=0;i<76;i++){
      final direction=i.isEven?1:-1;
      final start=Offset(i.isEven?-8:size.width+8,size.height*(.60+random.nextDouble()*.16));
      final delay=random.nextDouble()*.10;
      final travel=size.width*(.38+random.nextDouble()*.76);
      final lift=size.height*(.34+random.nextDouble()*.87);
      final rotation=random.nextDouble()*pi;
      final spin=(random.nextDouble()-.5)*18;
      final w=3+random.nextDouble()*4,h=12+random.nextDouble()*13;
      final progress=(t-delay)/(1-delay);
      if(progress<=0)continue;
      final position=start+Offset(direction*travel*progress,
        -lift*progress+size.height*.94*progress*progress);
      final opacity=((1-t)/.27).clamp(0.0,1.0).toDouble();
      canvas.save();canvas.translate(position.dx,position.dy);
      canvas.rotate(rotation+spin*progress);
      canvas.scale(.24+.76*cos(progress*12+i).abs(),1);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center:Offset.zero,width:w,height:h),const Radius.circular(1)),
        paint..color=colors[(i+i~/2)%colors.length].withValues(alpha:opacity));
      canvas.restore();
    }
    canvas.restore();
  }
  @override bool shouldRepaint(covariant _ConfettiPainter oldDelegate)=>oldDelegate.t!=t||oldDelegate.reducedMotion!=reducedMotion;
}
