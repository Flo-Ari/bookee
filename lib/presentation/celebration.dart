part of 'ledger_app.dart';

/// A brief, non-interactive paper confetti burst after a successful new entry.
class Celebration extends StatelessWidget {
  final VoidCallback onEnd;
  const Celebration({super.key,required this.onEnd});
  @override Widget build(BuildContext context)=>IgnorePointer(child:RepaintBoundary(
    child:TweenAnimationBuilder<double>(
      tween:Tween(begin:0,end:1),duration:const Duration(milliseconds:1150),
      onEnd:onEnd,builder:(_,t,__)=>CustomPaint(painter:_ConfettiPainter(t)),
    ),
  ));
}

class _ConfettiPainter extends CustomPainter {
  final double t;
  const _ConfettiPainter(this.t);
  static const colors=[Color(0xFFE95973),Color(0xFFEFA74A),Color(0xFFF4D458),
    Color(0xFF53B6AD),Color(0xFF80A4F0),Color(0xFFA38BE0)];
  @override void paint(Canvas canvas,Size size){
    final random=Random(241);
    final origin=Offset(size.width*.5,size.height*.78);
    final opacity=((1-t)/.24).clamp(0.0,1.0).toDouble();
    for(var i=0;i<48;i++){
      final angle=-pi*(.14+random.nextDouble()*.72);
      final speed=size.height*(.45+random.nextDouble()*.62);
      final vx=cos(angle)*speed,vy=sin(angle)*speed;
      final position=origin+Offset(vx*t,vy*t+size.height*.62*t*t);
      final spin=(random.nextDouble()-.5)*12;
      final w=4+random.nextDouble()*5,h=7+random.nextDouble()*7;
      canvas.save();canvas.translate(position.dx,position.dy);
      canvas.rotate(angle+spin*t);
      canvas.scale(.38+.62*cos(t*7+i).abs(),1);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center:Offset.zero,width:w,height:h),const Radius.circular(1)),
        Paint()..color=colors[i%colors.length].withValues(alpha:opacity));
      canvas.restore();
    }
  }
  @override bool shouldRepaint(covariant _ConfettiPainter oldDelegate)=>oldDelegate.t!=t;
}
