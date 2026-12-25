import 'package:flutter/material.dart';

/// 欢迎、解锁和概览共用的文件夹。按逻辑尺寸绘制，适配不同显示缩放。
class VaultFolder extends StatelessWidget {
  const VaultFolder({this.width = 160, super.key});

  final double width;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(width, width * 0.85),
      painter: const _VaultPainter(),
    );
  }
}

class _VaultPainter extends CustomPainter {
  const _VaultPainter();

  static Paint _wash(Rect rect, List<Color> colors, {bool across = false}) {
    return Paint()
      ..shader = LinearGradient(
        begin: across ? Alignment.centerLeft : Alignment.topCenter,
        end: across ? Alignment.centerRight : Alignment.bottomCenter,
        colors: colors,
      ).createShader(rect);
  }

  static Paint _shadow(Color color, double sigma) => Paint()
    ..color = color
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 160);
    final back = Path()
      ..moveTo(11, 28)
      ..quadraticBezierTo(11, 15, 24, 15)
      ..lineTo(57, 15)
      ..cubicTo(66, 15, 65, 25, 76, 25)
      ..lineTo(126, 25)
      ..quadraticBezierTo(139, 25, 139, 38)
      ..lineTo(139, 99)
      ..lineTo(11, 99)
      ..close();
    canvas.drawOval(
      const Rect.fromLTWH(17, 109, 122, 11),
      _shadow(const Color(0x40155F98), 6),
    );
    canvas.drawPath(
      back,
      _wash(back.getBounds(), const [
        Color(0xFF53C5FA),
        Color(0xFF167BCC),
        Color(0xFF006DD6),
      ]),
    );
    // 内页露出两层，前盖的上沿留一道高光。
    for (final inset in [0.0, 4.0]) {
      final sheet = RRect.fromLTRBR(
        17 - inset / 2,
        32 + inset,
        133 + inset / 2,
        74,
        const Radius.circular(7),
      );
      canvas.drawRRect(
        sheet,
        _wash(sheet.outerRect, const [
          Color(0xFFFFFFFF),
          Color(0xFFB2DFF6),
          Color(0xFF66B1EC),
        ]),
      );
    }
    final face = Path()
      ..moveTo(7, 53)
      ..quadraticBezierTo(6, 41, 19, 41)
      ..lineTo(131, 41)
      ..quadraticBezierTo(144, 41, 143, 53)
      ..lineTo(139, 103)
      ..quadraticBezierTo(138, 116, 125, 116)
      ..lineTo(25, 116)
      ..quadraticBezierTo(12, 116, 11, 103)
      ..close();
    canvas.drawPath(
      face.shift(const Offset(0, -1.2)),
      Paint()..color = const Color(0xFFC8F4FF),
    );
    canvas.drawPath(
      face,
      _wash(face.getBounds(), const [
        Color(0xFF95E5FF),
        Color(0xFF58C1FE),
        Color(0xFF39A5FF),
        Color(0xFF2485F5),
      ]),
    );
    canvas.drawPath(
      face,
      _wash(face.getBounds(), const [
          Color(0x88FFFFFF),
          Color(0x00FFFFFF),
          Color(0x44387FDF),
        ])
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
    _drawLock(canvas);
  }

  void _drawLock(Canvas canvas) {
    final shackle = Path()
      ..moveTo(106, 90)
      ..lineTo(106, 78)
      ..cubicTo(106, 54, 141, 54, 141, 78)
      ..lineTo(141, 90);
    canvas.drawPath(
      shackle.shift(const Offset(0, 3)),
      _shadow(const Color(0x44204F8F), 3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9,
    );
    canvas.drawPath(
      shackle,
      _wash(shackle.getBounds().inflate(4), const [
          Color(0xFF989FAE),
          Color(0xFFF8FAFF),
          Color(0xFFC1CAD8),
          Color(0xFFF5FBFF),
          Color(0xFF939BA8),
        ], across: true)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8,
    );
    final body = RRect.fromLTRBR(96, 83, 151, 126, const Radius.circular(9));
    canvas.drawRRect(
      body.shift(const Offset(0, 3)),
      _shadow(const Color(0x44204B7E), 4),
    );
    canvas.drawRRect(
      body.shift(const Offset(0, 1)),
      Paint()..color = const Color(0xFFABBACD),
    );
    canvas.drawRRect(
      body,
      _wash(body.outerRect, const [
        Color(0xFFFFFFFF),
        Color(0xFFF2F6FB),
        Color(0xFFDCE4EF),
      ]),
    );
    canvas.drawRRect(
      body.deflate(0.6),
      Paint()
        ..color = const Color(0x99FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final keyhole = Path()
      ..addOval(Rect.fromCircle(center: const Offset(123.5, 101), radius: 5))
      ..addRRect(RRect.fromLTRBR(121, 102, 126, 114, const Radius.circular(3)));
    canvas.drawPath(
      keyhole.shift(const Offset(0, 1)),
      Paint()..color = Colors.white,
    );
    canvas.drawPath(
      keyhole,
      _wash(keyhole.getBounds(), const [Color(0xFF333E4C), Color(0xFF5D6C80)]),
    );
  }

  @override
  bool shouldRepaint(_VaultPainter oldDelegate) => false;
}
