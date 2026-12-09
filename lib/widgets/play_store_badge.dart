import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Lien de la fiche Ticonnect sur Google Play.
const kPlayStoreUrl = 'https://play.google.com/store/apps/details?id=com.ticonnect.app';

Future<void> openPlayStore() =>
    launchUrl(Uri.parse(kPlayStoreUrl), mode: LaunchMode.externalApplication);

/// Badge « Disponible sur Google Play » (fond noir, logo Play en couleurs),
/// dessiné en Flutter pour ne rien télécharger.
class PlayStoreBadge extends StatelessWidget {
  const PlayStoreBadge({super.key, this.height = 52});
  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      link: true,
      label: 'Disponible sur Google Play',
      child: Material(
        color: Colors.black,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(height * 0.16),
          side: const BorderSide(color: Color(0xFFA6A6A6), width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: openPlayStore,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: height * 0.28),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                CustomPaint(
                  size: Size(height * 0.5, height * 0.55),
                  painter: _PlayLogoPainter(),
                ),
                SizedBox(width: height * 0.22),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('DISPONIBLE SUR',
                        style: TextStyle(
                            color: Colors.white, fontSize: height * 0.19, letterSpacing: 0.6, height: 1)),
                    SizedBox(height: height * 0.04),
                    Text('Google Play',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: height * 0.38,
                            fontWeight: FontWeight.w600,
                            height: 1)),
                  ],
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Le triangle Play en quatre couleurs.
class _PlayLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    const left = Offset.zero;
    final right = Offset(w, h / 2), bottom = Offset(0, h);
    final center = Offset(w * 0.56, h / 2);
    final pin = Offset(w * 0.06, h / 2);

    void tri(List<Offset> pts, Color c) {
      final path = Path()..moveTo(pts[0].dx, pts[0].dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      path.close();
      canvas.drawPath(path, Paint()..color = c);
    }

    // Bleu (gauche), vert (haut), rouge (bas), jaune (pointe droite).
    tri([left, center, bottom, pin], const Color(0xFF00A0FF));
    tri([left, Offset(w * 0.76, h * 0.32), center], const Color(0xFF00D46A));
    tri([bottom, center, Offset(w * 0.76, h * 0.68)], const Color(0xFFF33B4B));
    tri([Offset(w * 0.76, h * 0.32), right, Offset(w * 0.76, h * 0.68), center], const Color(0xFFFFC107));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
