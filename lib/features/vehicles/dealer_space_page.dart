import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';
import 'dealer_form_page.dart';
import 'dealer_offers_page.dart';
import 'my_vehicle_requests_page.dart';
import 'vehicle_form_page.dart';
import 'vehicle_page.dart';
import 'vehicle_widgets.dart';

/// Espace annonceur : sa fiche, ses véhicules, les demandes reçues, et ce
/// qu'il peut acheter (abonnement, mise à la une).
class DealerSpacePage extends StatefulWidget {
  const DealerSpacePage({super.key});

  @override
  State<DealerSpacePage> createState() => _DealerSpacePageState();
}

class _DealerSpacePageState extends State<DealerSpacePage> {
  VehicleDealer? _dealer;
  List<Vehicle> _vehicles = [];
  List<VehicleRequest> _requests = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _dealer = await VehiclesService.myDealer();
      if (_dealer != null) {
        _vehicles = await VehiclesService.myVehicles();
        _requests = await VehiclesService.receivedRequests();
      }
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) await _load();
  }

  Future<void> _run(Future<void> Function() action, String ok) async {
    try {
      await action();
      if (mounted) showOk(context, ok);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) await _load();
  }

  Future<void> _vehicleMenu(Vehicle v) async {
    final canSubmit = ['brouillon', 'refusee', 'retiree', 'expiree'].contains(v.status);
    final online = v.status == 'publiee' || v.status == 'en_revue';
    final canDelete = ['brouillon', 'refusee', 'retiree', 'expiree'].contains(v.status);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(v.title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(kVehicleStatus[v.status] ?? v.status),
          ),
          ListTile(
            leading: const Icon(Icons.visibility_outlined),
            title: const Text('Voir la fiche'),
            onTap: () => Navigator.pop(ctx, 'view'),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Modifier'),
            onTap: () => Navigator.pop(ctx, 'edit'),
          ),
          if (canSubmit)
            ListTile(
              leading: const Icon(Icons.publish_outlined, color: AppTheme.primary),
              title: Text(v.status == 'brouillon' ? 'Publier' : 'Republier'),
              onTap: () => Navigator.pop(ctx, 'submit'),
            ),
          if (v.status == 'publiee')
            ListTile(
              leading: const Icon(Icons.star_outline_rounded, color: AppTheme.accent),
              title: const Text('Mettre à la une'),
              subtitle: const Text('En tête des résultats'),
              onTap: () => Navigator.pop(ctx, 'boost'),
            ),
          if (online && v.forSale)
            ListTile(
              leading: const Icon(Icons.handshake_outlined),
              title: const Text('Marquer comme vendu'),
              onTap: () => Navigator.pop(ctx, 'sold'),
            ),
          if (online)
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined),
              title: const Text('Retirer de la vente'),
              onTap: () => Navigator.pop(ctx, 'withdraw'),
            ),
          if (canDelete)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppTheme.danger),
              title: const Text('Supprimer', style: TextStyle(color: AppTheme.danger)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
        ]),
      ),
    );
    if (!mounted || action == null) return;

    switch (action) {
      case 'view':
        await _open(VehiclePage(vehicleId: v.id));
      case 'edit':
        await _open(VehicleFormPage(vehicleId: v.id));
      case 'submit':
        try {
          final st = await VehiclesService.submit(v.id);
          if (mounted) {
            showOk(context, st == 'publiee' ? 'Véhicule en ligne' : 'Envoyé en validation');
          }
        } catch (e) {
          if (mounted) showError(context, VehiclesService.error(e));
        }
        if (mounted) await _load();
      case 'boost':
        await _open(DealerOffersPage(boostVehicle: v));
      case 'sold':
        await _run(() => VehiclesService.setStatus(v.id, 'vendue'), 'Véhicule marqué vendu');
      case 'withdraw':
        await _run(() => VehiclesService.setStatus(v.id, 'retiree'), 'Véhicule retiré');
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Supprimer ce véhicule ?'),
            content: const Text('Il disparaîtra définitivement, avec ses photos.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
            ],
          ),
        );
        if (ok == true) {
          await _run(() => VehiclesService.deleteVehicle(v.id), 'Véhicule supprimé');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _dealer;
    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text('Espace annonceur')), body: const Loading());
    }
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Espace annonceur')),
        body: EmptyState(
          icon: Icons.storefront_outlined,
          title: 'Vends ou loue tes véhicules',
          subtitle: 'Particulier, concessionnaire ou agence de location : crée ta fiche, '
              'publie tes véhicules et reçois les demandes des clients. '
              'Les premiers véhicules sont gratuits.',
          action: FilledButton.icon(
            onPressed: () => _open(const DealerFormPage()),
            icon: const Icon(Icons.add_business_outlined),
            label: const Text('Créer mon espace'),
          ),
        ),
      );
    }

    final pending = _requests.where((r) => r.status == 'en_attente' || r.extensionStatus == 'en_attente').length;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(d.businessName),
          actions: [
            IconButton(
              tooltip: 'Ma fiche',
              icon: const Icon(Icons.edit_note),
              onPressed: () => _open(DealerFormPage(dealer: d)),
            ),
          ],
          bottom: TabBar(tabs: [
            Tab(text: 'Mes véhicules (${_vehicles.length})'),
            Tab(text: pending > 0 ? 'Demandes ($pending)' : 'Demandes'),
          ]),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _open(const VehicleFormPage()),
          icon: const Icon(Icons.add),
          label: const Text('Ajouter'),
        ),
        body: TabBarView(children: [
          RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
              _statusCard(d),
              const SizedBox(height: 8),
              if (_vehicles.isEmpty)
                const EmptyState(
                  icon: Icons.directions_car_outlined,
                  title: 'Aucun véhicule',
                  subtitle: 'Ajoute ton premier véhicule avec le bouton en bas.',
                )
              else
                for (final v in _vehicles)
                  VehicleCard(
                    vehicle: v,
                    onTap: () => _vehicleMenu(v),
                    trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      StatusPill(
                        label: kVehicleStatus[v.status] ?? v.status,
                        color: StatusPill.forStatus(v.status),
                      ),
                      const SizedBox(height: 6),
                      Text('${v.views} vues', style: const TextStyle(fontSize: 11, color: Colors.black45)),
                      Text('${v.contacts} contacts',
                          style: const TextStyle(fontSize: 11, color: Colors.black45)),
                    ]),
                  ),
            ]),
          ),
          RefreshIndicator(
            onRefresh: _load,
            child: _requests.isEmpty
                ? ListView(children: const [
                    EmptyState(
                      icon: Icons.inbox_outlined,
                      title: 'Aucune demande reçue',
                      subtitle: 'Les demandes de location et d\'achat de tes clients arriveront ici.',
                    ),
                  ])
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (final r in _requests) RequestTile(request: r, onChanged: _load, asDealer: true),
                    ],
                  ),
          ),
        ]),
      ),
    );
  }

  Widget _statusCard(VehicleDealer d) {
    final plan = d.plan;
    final quota = d.quota;
    final planEnd = plan == null ? null : DateTime.tryParse('${plan['expires_at']}')?.toLocal();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(kDealerKinds[d.kind] ?? d.kind, style: const TextStyle(color: Colors.black54)),
            const Spacer(),
            StatusPill(label: kDealerStatus[d.status] ?? d.status, color: StatusPill.forStatus(d.status)),
          ]),
          if (d.status == 'en_attente') ...[
            const SizedBox(height: 8),
            const Text(
              'Ton compte est en cours de validation. Tu peux déjà préparer tes véhicules ; '
              'ils seront publiés après validation.',
              style: TextStyle(fontSize: 13),
            ),
          ],
          if ((d.status == 'refuse' || d.status == 'suspendu') && d.adminNotes != null) ...[
            const SizedBox(height: 8),
            Text('Motif : ${d.adminNotes}', style: const TextStyle(fontSize: 13, color: AppTheme.danger)),
            if (d.status == 'refuse')
              const Text('Corrige ta fiche et enregistre-la pour une nouvelle validation.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
          ],
          const Divider(height: 22),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  quota == null ? '${d.activeCount} en ligne · illimité' : '${d.activeCount} / $quota en ligne',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                Text(
                  plan == null
                      ? 'Sans abonnement'
                      : 'Abonnement ${plan['label']}${planEnd != null ? ' jusqu\'au ${formatDay(planEnd)}' : ''}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ]),
            ),
            FilledButton.tonal(
              onPressed: () => _open(const DealerOffersPage()),
              child: const Text('Offres'),
            ),
          ]),
          const SizedBox(height: 6),
          const Text(
            'Mets un véhicule à la une depuis son menu : il passe en tête des résultats. '
            'Les ventes et locations se règlent directement avec tes clients — sans commission.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          if (d.pendingRequests > 0) ...[
            const SizedBox(height: 6),
            Text('${d.pendingRequests} demande(s) en attente de réponse',
                style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF8A5A12))),
          ],
        ]),
      ),
    );
  }
}
