import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../services/billing_service.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';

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
}) async {
  final provider = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
          child: Text('${offer.label} — ${Fmt.money(offer.amount, offer.currency)}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text('Comment veux-tu payer ?', style: TextStyle(color: Colors.black54)),
        ),
        ListTile(
          leading: const Icon(Icons.account_balance_wallet_outlined),
          title: const Text('Mobile Money et carte'),
          subtitle: const Text('Wave, Orange, MTN, Moov, carte bancaire'),
          onTap: () => Navigator.pop(ctx, 'geniuspay'),
        ),
        ListTile(
          leading: const Icon(Icons.phone_android_outlined),
          title: const Text('FedaPay'),
          subtitle: const Text('Flooz, Mixx, MTN, carte'),
          onTap: () => Navigator.pop(ctx, 'fedapay'),
        ),
        const SizedBox(height: 12),
      ]),
    ),
  );
  if (provider == null || !context.mounted) return false;

  final session = await _startPayment(context, offer, vehicleId, provider);
  if (session == null || !context.mounted) return false;

  var confirmed = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      () async {
        for (var i = 0; i < 40; i++) {
          await Future.delayed(const Duration(seconds: 3));
          String? status;
          try {
            status = await BillingService.paymentStatus(session.reference);
          } catch (_) {}
          if (status == 'success') {
            confirmed = true;
            break;
          }
          if (status == 'failed') break;
          if (!ctx.mounted) return;
        }
        if (ctx.mounted) Navigator.pop(ctx);
      }();
      return AlertDialog(
        title: const Text('Paiement en cours'),
        content: const Column(mainAxisSize: MainAxisSize.min, children: [
          Loading(),
          SizedBox(height: 14),
          Text(
            'Termine le paiement dans la fenêtre qui vient de s\'ouvrir. '
            'Cet écran se met à jour tout seul.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        ],
      );
    },
  );

  if (context.mounted) {
    if (confirmed) {
      showOk(context, 'Paiement confirmé. ${offer.label} activé.');
    } else {
      showError(context,
          'Paiement non confirmé pour l\'instant. S\'il a abouti, l\'offre s\'activera d\'elle-même.');
    }
  }
  return confirmed;
}

/// Crée le paiement et ouvre la page du fournisseur. Rend `null` en cas
/// d'échec, après l'avoir signalé.
Future<CheckoutSession?> _startPayment(
    BuildContext context, VehicleOffer offer, String? vehicleId, String provider) async {
  try {
    final session =
        await VehiclesService.pay(offer: offer, vehicleId: vehicleId, provider: provider);
    final opened = await launchUrl(Uri.parse(session.checkoutUrl),
        mode: LaunchMode.externalApplication);
    if (!opened) throw Exception('Impossible d\'ouvrir la page de paiement.');
    return session;
  } catch (e) {
    if (context.mounted) showError(context, VehiclesService.error(e));
    return null;
  }
}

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
