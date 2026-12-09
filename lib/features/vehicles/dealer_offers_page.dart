import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';
import 'vehicle_widgets.dart';

/// Ce que l'annonceur peut acheter : un abonnement (plus de véhicules en
/// ligne) et la mise « à la une » d'un véhicule. Les tarifs viennent de la
/// base, par pays ; le montant payé est relu côté serveur.
class DealerOffersPage extends StatefulWidget {
  const DealerOffersPage({super.key, this.boostVehicle});

  /// Ouvert depuis le menu d'un véhicule : seules les mises à la une
  /// s'affichent, pour ce véhicule.
  final Vehicle? boostVehicle;

  @override
  State<DealerOffersPage> createState() => _DealerOffersPageState();
}

class _DealerOffersPageState extends State<DealerOffersPage> {
  List<VehicleOffer> _offers = [];
  List<Vehicle> _online = [];
  VehicleDealer? _dealer;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _offers = await VehiclesService.offers();
      _dealer = await VehiclesService.myDealer();
      if (widget.boostVehicle == null) {
        _online = (await VehiclesService.myVehicles())
            .where((v) => v.status == 'publiee')
            .toList();
      }
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _buyPlan(VehicleOffer o) async {
    if (_dealer?.isValidated != true) {
      showError(context, 'Ton compte annonceur doit être validé avant de payer.');
      return;
    }
    final ok = await payVehicleOffer(context, offer: o);
    if (ok && mounted) await _load();
  }

  Future<void> _buyBoost(VehicleOffer o) async {
    var vehicle = widget.boostVehicle;
    if (vehicle == null) {
      if (_online.isEmpty) {
        showError(context, 'Aucun véhicule en ligne à mettre à la une.');
        return;
      }
      vehicle = await showModalBottomSheet<Vehicle>(
        context: context,
        builder: (ctx) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Quel véhicule ?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ),
            for (final v in _online)
              ListTile(
                leading: VehicleThumb(path: v.coverPath, size: 44),
                title: Text(v.title),
                subtitle: v.isBoosted && v.boostedUntil != null
                    ? Text('À la une jusqu\'au ${formatDay(v.boostedUntil)}')
                    : null,
                onTap: () => Navigator.pop(ctx, v),
              ),
          ]),
        ),
      );
    }
    if (vehicle == null || !mounted) return;
    final ok = await payVehicleOffer(context, offer: o, vehicleId: vehicle.id);
    if (ok && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final onlyBoosts = widget.boostVehicle != null;
    final plans = _offers.where((o) => o.isPlan).toList();
    final boosts = _offers.where((o) => !o.isPlan).toList();
    final d = _dealer;

    return Scaffold(
      appBar: AppBar(
        title: Text(onlyBoosts ? 'Mettre à la une' : 'Offres annonceur'),
      ),
      body: _loading
          ? const Loading()
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (onlyBoosts)
                Text(widget.boostVehicle!.title,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))
              else if (d != null) ...[
                Text(
                  d.quota == null
                      ? 'Véhicules en ligne : ${d.activeCount} (illimité)'
                      : 'Véhicules en ligne : ${d.activeCount} sur ${d.quota}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                const Text('Abonnements', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const Text(
                  'Plus de véhicules en ligne en même temps. Un renouvellement s\'ajoute à la suite.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 8),
                for (final o in plans) _offerCard(o, () => _buyPlan(o)),
                const SizedBox(height: 20),
              ],
              const Text('À la une', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const Text(
                'Le véhicule passe en tête des résultats, avec une étoile. Une nouvelle mise à la une '
                's\'ajoute à la durée restante.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 8),
              for (final o in boosts) _offerCard(o, () => _buyBoost(o)),
              if (_offers.isEmpty)
                const EmptyState(icon: Icons.sell_outlined, title: 'Aucune offre disponible'),
              const SizedBox(height: 16),
              const Text(
                'Paiement par Mobile Money ou carte. Tu peux aussi régler auprès de notre équipe : '
                'l\'offre sera alors activée par l\'administration.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ]),
    );
  }

  Widget _offerCard(VehicleOffer o, VoidCallback onBuy) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Icon(o.isPlan ? Icons.workspace_premium_outlined : Icons.star_rounded,
              color: o.isPlan ? AppTheme.primary : AppTheme.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o.label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              if (o.description != null)
                Text(o.description!, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ]),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: onBuy,
            child: Text(Fmt.money(o.amount, o.currency)),
          ),
        ]),
      ),
    );
  }
}
