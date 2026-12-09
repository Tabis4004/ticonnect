import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/catalog_service.dart';
import '../../services/emplois_service.dart';
import '../../widgets/common.dart';
import '../../widgets/payment_flow.dart';

/// Couleur du module (bordeaux doux : distinct des missions en vert).
const kEmploisInk = Color(0xFF7A2E4A);
const kEmploisTint = Color(0xFFF5DDE6);

/// Métiers proposés dans les Emplois, regroupés par catégorie.
Future<List<(TradeCategory, List<Trade>)>> emploiTrades() async {
  final cats = await CatalogService.categories();
  final trades = await CatalogService.trades();
  return [
    for (final c in cats)
      if (kEmploiCategorySlugs.contains(c.slug))
        (c, trades.where((t) => t.categoryId == c.id).toList()),
  ];
}

String salaryLine(JobOffer o) {
  if (o.salaryMin == null && o.salaryMax == null) return 'Salaire à discuter';
  return '${Fmt.range(o.salaryMin, o.salaryMax, o.currency)} ${kSalaryPeriods[o.salaryPeriod] ?? ''}';
}

String placeLine(String city, String? neighborhood) =>
    [neighborhood, city].where((x) => x != null && x.isNotEmpty).join(', ');

String dayLabel(DateTime? d) {
  if (d == null) return '—';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

class EmploiPill extends StatelessWidget {
  const EmploiPill(this.label, {super.key, this.color = kEmploisInk, this.icon});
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
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 3)],
          Text(label, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
        ]),
      );
}

Color offerStatusColor(String s) => switch (s) {
      'publiee' => AppTheme.primary,
      'en_attente_paiement' => AppTheme.accent,
      'suspendue' => AppTheme.danger,
      _ => Colors.black54,
    };

Color applicationStatusColor(String s) => switch (s) {
      'retenue' => AppTheme.primary,
      'refusee' => AppTheme.danger,
      'envoyee' => AppTheme.accent,
      _ => Colors.black54,
    };

class JobOfferCard extends StatelessWidget {
  const JobOfferCard({super.key, required this.offer, this.onTap, this.showStatus = false});
  final JobOffer offer;
  final VoidCallback? onTap;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final o = offer;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(o.title,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              if (showStatus)
                EmploiPill(kOfferStatus[o.status] ?? o.status, color: offerStatusColor(o.status)),
            ]),
            const SizedBox(height: 4),
            Text(
              [o.tradeName, o.employerName ?? (o.isPro ? 'Entreprise' : 'Particulier')]
                  .whereType<String>()
                  .join(' · '),
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 8),
            Text(salaryLine(o),
                style: const TextStyle(color: kEmploisInk, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, children: [
              EmploiPill(kContractTypes[o.contractType] ?? o.contractType),
              if (o.housed) const EmploiPill('Logé', icon: Icons.bed_outlined),
              if (o.fed) const EmploiPill('Nourri', icon: Icons.restaurant_outlined),
              if (o.positions > 1) EmploiPill('${o.positions} postes'),
              if (o.city.isNotEmpty)
                EmploiPill(placeLine(o.city, o.neighborhood),
                    color: Colors.black54, icon: Icons.place_outlined),
            ]),
            if (showStatus || o.applications > 0) ...[
              const SizedBox(height: 8),
              Text(
                '${o.applications} candidature${o.applications > 1 ? 's' : ''}'
                '${o.publishedAt != null ? ' · publiée ${Fmt.ago(o.publishedAt)}' : ''}',
                style: const TextStyle(fontSize: 12, color: Colors.black45),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

class CandidateCard extends StatelessWidget {
  const CandidateCard({super.key, required this.candidate, this.onTap});
  final Candidate candidate;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = candidate;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: kEmploisTint,
              backgroundImage: c.avatarUrl != null ? NetworkImage(c.avatarUrl!) : null,
              child: c.avatarUrl == null
                  ? Text(c.firstName.isEmpty ? '?' : c.firstName[0].toUpperCase(),
                      style: const TextStyle(color: kEmploisInk, fontWeight: FontWeight.bold))
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.firstName.isEmpty ? 'Candidat' : c.firstName,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                if (c.headline.isNotEmpty)
                  Text(c.headline, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final t in c.tradeNames.take(3)) EmploiPill(t),
                  if (c.years != null && c.years! > 0)
                    EmploiPill('${c.years} an${c.years! > 1 ? 's' : ''} d\'expérience',
                        color: AppTheme.primary),
                  if (c.housedOk) const EmploiPill('Accepte d\'être logé', icon: Icons.bed_outlined),
                  if (c.city.isNotEmpty)
                    EmploiPill(placeLine(c.city, c.neighborhood),
                        color: Colors.black54, icon: Icons.place_outlined),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Paiement d'un tarif Emplois (offre, pass, Recruteur Pro).
Future<bool> payEmploi(BuildContext context, PlatformOffer offer, {String? jobOfferId}) =>
    runCheckout(
      context,
      label: offer.label,
      amount: offer.amount,
      currency: offer.currency,
      start: (provider) =>
          EmploisService.pay(offer: offer, jobOfferId: jobOfferId, provider: provider),
      errorText: EmploisService.error,
    );

/// Feuille « Contacter des candidats » : pass 7 jours ou Recruteur Pro.
/// Rend `true` si un achat a été confirmé.
Future<bool> showRecruiterPlans(BuildContext context, {String? reason}) async {
  List<PlatformOffer> offers;
  try {
    offers = await EmploisService.offersFor(['recruiter_pass', 'recruiter_pro']);
  } catch (e) {
    if (context.mounted) showError(context, EmploisService.error(e));
    return false;
  }
  if (!context.mounted) return false;
  final picked = await showModalBottomSheet<PlatformOffer>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Contacter les candidats',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            reason ??
                'La recherche est gratuite. Pour voir le numéro d\'un candidat qui ne t\'a pas '
                    'écrit, choisis une formule :',
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 12),
          if (offers.isEmpty) const Text('Aucune formule disponible pour le moment.'),
          for (final o in offers)
            Card(
              child: ListTile(
                leading: Icon(
                  o.kind == 'recruiter_pro' ? Icons.workspace_premium_outlined : Icons.key_outlined,
                  color: kEmploisInk,
                ),
                title: Text(o.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(o.description ??
                    (o.kind == 'recruiter_pro'
                        ? 'Offres et contacts illimités pendant ${o.days} jours'
                        : 'Contacts illimités pendant ${o.days} jours')),
                trailing: Text(Fmt.money(o.amount, o.currency),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(ctx, o),
              ),
            ),
          const SizedBox(height: 6),
          const Text(
            'Astuce : publier une offre est une autre façon d\'être contacté — les candidats '
            'qui postulent te laissent leur numéro.',
            style: TextStyle(fontSize: 12, color: Colors.black45),
          ),
        ]),
      ),
    ),
  );
  if (picked == null || !context.mounted) return false;
  return payEmploi(context, picked);
}

/// Sélecteur de métiers (puces), limité à [max].
class TradePicker extends StatefulWidget {
  const TradePicker({super.key, required this.selected, required this.onChanged, this.max = 1});
  final List<int> selected;
  final ValueChanged<List<int>> onChanged;
  final int max;

  @override
  State<TradePicker> createState() => _TradePickerState();
}

class _TradePickerState extends State<TradePicker> {
  late final Future<List<(TradeCategory, List<Trade>)>> _groups = emploiTrades();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<(TradeCategory, List<Trade>)>>(
      future: _groups,
      builder: (context, snap) {
        if (!snap.hasData) return const Padding(padding: EdgeInsets.all(12), child: Loading());
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (cat, trades) in snap.data!) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Text(cat.nameFr,
                  style: const TextStyle(fontSize: 13, color: Colors.black54, fontWeight: FontWeight.w600)),
            ),
            Wrap(spacing: 6, runSpacing: 2, children: [
              for (final t in trades)
                FilterChip(
                  label: Text(t.nameFr),
                  selected: widget.selected.contains(t.id),
                  onSelected: (on) {
                    final next = [...widget.selected];
                    if (on) {
                      if (widget.max == 1) {
                        next
                          ..clear()
                          ..add(t.id);
                      } else if (next.length < widget.max) {
                        next.add(t.id);
                      } else {
                        showError(context, 'Au plus ${widget.max} métiers.');
                        return;
                      }
                    } else {
                      next.remove(t.id);
                    }
                    widget.onChanged(next);
                  },
                ),
            ]),
          ],
        ]);
      },
    );
  }
}
