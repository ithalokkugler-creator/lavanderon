import 'package:flutter/material.dart';

import '../dominio.dart';

/// Ícone da lavadora ou da secadora. As duas têm o mesmo corpo de máquina; a
/// secadora mostra ondas de ar quente no tambor (o Material só tem uma mão
/// para "secar", que ninguém lia como máquina).
///
/// Serve no lugar de um [Icon]: sem [tamanho] e [cor], segue o tema em volta.
class IconeTipo extends StatelessWidget {
  const IconeTipo(this.tipo, {super.key, this.tamanho, this.cor});
  final TipoMaquina tipo;
  final double? tamanho;
  final Color? cor;

  @override
  Widget build(BuildContext context) {
    if (tipo == TipoMaquina.lavadora) return Icon(Icons.local_laundry_service_rounded, size: tamanho, color: cor);
    final tema = IconTheme.of(context);
    return SizedBox.square(
      dimension: tamanho ?? tema.size ?? 24,
      child: CustomPaint(painter: _SecadoraPainter(cor ?? tema.color ?? const Color(0xFF14213D))),
    );
  }
}

/// Desenho em uma grade de 24×24, como os ícones do Material.
class _SecadoraPainter extends CustomPainter {
  const _SecadoraPainter(this.cor);
  final Color cor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final tinta = Paint()
      ..color = cor
      ..isAntiAlias = true;
    // Corpo com a porta e o botão do painel recortados.
    final corpo = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(4, 2, 20, 22), const Radius.circular(2.4)))
      ..addOval(Rect.fromCircle(center: const Offset(12, 13.6), radius: 5.8))
      ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(6.4, 4.2, 11.4, 5.8), const Radius.circular(0.8)))
      ..addOval(Rect.fromCircle(center: const Offset(16.6, 5), radius: 1.1));
    canvas.drawPath(corpo, tinta);

    // Ar quente: três ondas no tambor (duas quando o ícone é pequeno demais).
    final onda = Paint()
      ..color = cor
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = size.width < 20 ? 1.7 : 1.4;
    for (final x in size.width < 20 ? const [10.2, 13.8] : const [9.2, 12.0, 14.8]) {
      final alto = x == 12.0 ? 10.2 : 11.0, baixo = x == 12.0 ? 17.0 : 16.2, meio = (alto + baixo) / 2;
      canvas.drawPath(
        Path()
          ..moveTo(x, alto)
          ..quadraticBezierTo(x + 1.5, (alto + meio) / 2, x, meio)
          ..quadraticBezierTo(x - 1.5, (meio + baixo) / 2, x, baixo),
        onda,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SecadoraPainter old) => old.cor != cor;
}
