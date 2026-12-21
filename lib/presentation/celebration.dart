part of 'ledger_app.dart';

/// A brief, non-interactive paper confetti burst after a successful new entry.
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
    controller=AnimationController(vsync:this,duration:const Duration(milliseconds:1850),animationBehavior:AnimationBehavior.preserve)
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
    final random=Random(241);
    final progress=reducedMotion ? .42 : t;
    final opacity=((1-t)/.24).clamp(0.0,1.0).toDouble();
    if(t<.62){
      final center=Offset(size.width*.5,size.height*.40);
      final a=((.62-t)/.15).clamp(0.0,1.0).toDouble();
      canvas.drawCircle(center,28,Paint()..color=const Color(0xFF47B8A3).withValues(alpha:a*.93));
      canvas.drawPath(Path()..moveTo(center.dx-12,center.dy)..lineTo(center.dx-3,center.dy+9)..lineTo(center.dx+13,center.dy-9),
        Paint()..color=Colors.white.withValues(alpha:a)..style=PaintingStyle.stroke..strokeWidth=3..strokeCap=StrokeCap.round..strokeJoin=StrokeJoin.round);
    }
    for(var i=0;i<100;i++){
      final origin=Offset(size.width*(i.isEven ? .16 : .84),size.height*.83);
      final angle=i.isEven?-pi*(.16+random.nextDouble()*.47):-pi*(.37+random.nextDouble()*.47);
      final speed=size.height*(.90+random.nextDouble()*.67);
      final vx=cos(angle)*speed,vy=sin(angle)*speed;
      final position=origin+Offset(vx*progress,vy*progress+size.height*.78*progress*progress);
      final spin=(random.nextDouble()-.5)*12;
      final w=5+random.nextDouble()*7,h=8+random.nextDouble()*9;
      canvas.save();canvas.translate(position.dx,position.dy);
      canvas.rotate(angle+spin*progress);
      canvas.scale(.38+.62*cos(progress*7+i).abs(),1);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center:Offset.zero,width:w,height:h),const Radius.circular(1)),
        Paint()..color=colors[i%colors.length].withValues(alpha:opacity));
      canvas.restore();
    }
  }
  @override bool shouldRepaint(covariant _ConfettiPainter oldDelegate)=>oldDelegate.t!=t;
}
