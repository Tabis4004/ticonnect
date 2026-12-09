import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';
import '../../widgets/payment_flow.dart';

/// Prix principal d'un véhicule, tel qu'il s'affiche sur une carte.
String vehiclePriceLine(Vehicle v) {
  final parts = <String>[
    if (v.forSale && v.salePrice != null) Fmt.money(v.salePrice, v.currency),
    if (v.forRent && v.fromDayPrice != null)
      'dès ${Fmt.money(v.fromDayPrice, v.currency)}/jour',
  ];
  return parts.isEmpty ? '—' : parts.join(' · ');
}

/// Pastilles « Vente » / « Location » / « À la une ».
class VehicleDealChips extends StatelessWidget {
  const VehicleDealChips({super.key, required this.vehicle});
  final Vehicle vehicle;

  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: 6, runSpacing: 4, children: [
      if (vehicle.isBoosted)
        const _Chip(label: 'À la une', color: AppTheme.accent, icon: Icons.star_rounded),
      if (vehicle.forSale) const _Chip(label: 'Vente', color: AppTheme.primary),
      if (vehicle.forRent) const _Chip(label: 'Location', color: Color(0xFF1F4E79)),
    ]);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color, this.icon});
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 3),
          ],
          Text(label,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
        ]),
      );
}

/// Vignette d'un véhicule (première photo, ou pictogramme).
class VehicleThumb extends StatelessWidget {
  const VehicleThumb({super.key, this.path, this.size = 84});
  final String? path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size,
      height: size,
      color: const Color(0xFFE9EEEB),
      child: const Icon(Icons.directions_car_outlined, color: Colors.black38),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: path == null
          ? placeholder
          : Image.network(
              VehiclesService.photoUrl(path!),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder,
            ),
    );
  }
}

/// Carte d'un véhicule dans les listes.
class VehicleCard extends StatelessWidget {
  const VehicleCard({super.key, required this.vehicle, required this.onTap, this.trailing});
  final Vehicle vehicle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            VehicleThumb(path: v.coverPath),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 2),
                Text(v.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.black54)),
                const SizedBox(height: 6),
                Text(vehiclePriceLine(v),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, color: AppTheme.primary)),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(child: VehicleDealChips(vehicle: v)),
                  Text(v.city, style: const TextStyle(fontSize: 11, color: Colors.black45)),
                ]),
              ]),
            ),
            if (trailing != null) trailing!,
          ]),
        ),
      ),
    );
  }
}

/// Pastille de statut (véhicule ou demande).
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.color});
  final String label;
  final Color color;

  static Color forStatus(String s) => switch (s) {
        'publiee' || 'acceptee' || 'en_cours' || 'valide' => AppTheme.primary,
        'en_revue' || 'en_attente' || 'brouillon' => const Color(0xFF8A5A12),
        'refusee' || 'refuse' || 'suspendue' || 'suspendu' || 'annulee' => AppTheme.danger,
        _ => Colors.black54,
      };

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
      );
}

/// Ligne « libellé — valeur » des fiches.
class SpecRow extends StatelessWidget {
  const SpecRow(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 130,
            child: Text(label, style: const TextStyle(color: Colors.black54, fontSize: 13)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          ),
        ]),
      );
}

String formatDay(DateTime? d) {
  if (d == null) return '—';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Paiement d'une offre annonceur : choix du moyen, page de paiement
/// externe, puis attente de la confirmation du webhook.
///
/// Rend `true` si le paiement est confirmé. Le droit (abonnement ou mise
/// à la une) est posé par le serveur, jamais par l'application.
Future<bool> payVehicleOffer(
  BuildContext context, {
  required VehicleOffer offer,
  String? vehicleId,
}) =>
    runCheckout(
      context,
      label: offer.label,
      amount: offer.amount,
      currency: offer.currency,
      start: (provider) =>
          VehiclesService.pay(offer: offer, vehicleId: vehicleId, provider: provider),
      errorText: VehiclesService.error,
    );

/// Ouvre l'appel ou WhatsApp vers un numéro.
Future<void> callNumber(BuildContext context, String number, {bool whatsapp = false}) async {
  final uri = whatsapp
      ? Uri.parse('https://wa.me/${number.replaceAll(RegExp(r'[^0-9]'), '')}')
      : Uri.parse('tel:$number');
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    if (context.mounted) {
      showError(context, whatsapp ? "Impossible d'ouvrir WhatsApp." : "Impossible d'ouvrir le téléphone.");
    }
  }
}

/// Saisie d'un texte court dans une boîte de dialogue (motif, remarque…).
Future<String?> askText(BuildContext context,
    {required String title, String? hint, String ok = 'Valider', bool required = false}) async {
  final c = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        maxLines: 3,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        FilledButton(
          onPressed: () {
            if (required && c.text.trim().isEmpty) return;
            Navigator.pop(ctx, c.text.trim());
          },
          child: Text(ok),
        ),
      ],
    ),
  );
  c.dispose();
  return r;
}
