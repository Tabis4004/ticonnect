import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formatters.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';
import 'admin_vehicle_offers_page.dart';
import 'vehicle_page.dart';
import 'vehicle_widgets.dart';

/// Modération du module Véhicules : validation des annonceurs et des
/// véhicules, et activation manuelle d'une offre payée hors application.
///
/// Les droits sont vérifiés en base (`can_moderate`, `is_superadmin`) :
/// cet écran ne fait que proposer ce que la base acceptera.
class AdminVehiclesPage extends StatefulWidget {
  const AdminVehiclesPage({super.key});

  @override
  State<AdminVehiclesPage> createState() => _AdminVehiclesPageState();
}

class _AdminVehiclesPageState extends State<AdminVehiclesPage> {
  List<VehicleDealer> _dealers = [];
  List<Vehicle> _pending = [];
  List<VehicleOffer> _offers = [];
  bool _isSuper = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _dealers = await VehiclesService.adminDealers();
      _pending = await VehiclesService.adminPendingVehicles();
      try {
        _isSuper = (await db.rpc('admin_role')) == 'superadmin';
      } catch (_) {
        _isSuper = false;
      }
      if (_isSuper) {
        final rows = await db
            .from('vehicle_offers')
            .select()
            .eq('is_active', true)
            .inFilter('kind', ['dealer_plan', 'vehicle_boost'])
            .order('sort_order');
        final seen = <String>{};
        _offers = [
          for (final r in rows)
            if (seen.add('${r['code']}')) VehicleOffer(r),
        ];
      }
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _loading = false);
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

  Future<void> _openDoc(String path) async {
    try {
      final url = await VehiclesService.documentUrl(path);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
  }

  Future<void> _reviewDealer(VehicleDealer d, String status) async {
    String? notes;
    if (status != 'valide') {
      notes = await askText(context,
          title: status == 'refuse' ? 'Motif du refus' : 'Motif de la suspension',
          hint: 'Visible par l\'annonceur',
          ok: 'Confirmer',
          required: true);
      if (notes == null) return;
    }
    await _run(() => VehiclesService.adminReviewDealer(d.profileId, status, notes: notes),
        kDealerStatus[status] ?? 'Fait');
  }

  Future<void> _reviewVehicle(Vehicle v, bool approve) async {
    String? notes;
    if (!approve) {
      notes = await askText(context,
          title: 'Motif du refus', hint: 'Ex. : photos floues, prix manquant', ok: 'Refuser', required: true);
      if (notes == null) return;
    }
    await _run(() => VehiclesService.adminReviewVehicle(v.id, approve, notes: notes),
        approve ? 'Véhicule en ligne' : 'Véhicule refusé');
  }

  /// Offre réglée en espèces ou par Mobile Money direct.
  Future<void> _grant(VehicleDealer d) async {
    final offer = await showModalBottomSheet<VehicleOffer>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Offre pour ${d.businessName}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          for (final o in _offers)
            ListTile(
              title: Text(o.label),
              subtitle: Text(Fmt.money(o.amount, o.currency)),
              onTap: () => Navigator.pop(ctx, o),
            ),
        ]),
      ),
    );
    if (offer == null || !mounted) return;
    String? vehicleId;
    if (!offer.isPlan) {
      final online = (await VehiclesService.dealerVehiclesForAdmin(d.profileId))
          .where((v) => v.status == 'publiee')
          .toList();
      if (!mounted) return;
      if (online.isEmpty) {
        showError(context, 'Cet annonceur n\'a aucun véhicule en ligne.');
        return;
      }
      final v = await showModalBottomSheet<Vehicle>(
        context: context,
        builder: (ctx) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            for (final v in online)
              ListTile(title: Text(v.title), onTap: () => Navigator.pop(ctx, v)),
          ]),
        ),
      );
      if (v == null) return;
      vehicleId = v.id;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Activer l\'offre ?'),
        content: Text('${offer.label} pour ${d.businessName}. '
            'À utiliser uniquement si le paiement (${Fmt.money(offer.amount, offer.currency)}) '
            'a été reçu hors application.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Activer')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => VehiclesService.adminGrantOffer(d.profileId, offer.code, vehicleId: vehicleId),
        'Offre activée');
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _dealers.where((d) => d.status == 'en_attente').length;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Véhicules — modération'),
          actions: [
            IconButton(
              tooltip: 'Tarifs',
              icon: const Icon(Icons.sell_outlined),
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AdminVehicleOffersPage()),
                );
                if (mounted) await _load();
              },
            ),
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
          bottom: TabBar(tabs: [
            Tab(text: waiting > 0 ? 'Annonceurs ($waiting)' : 'Annonceurs'),
            Tab(text: _pending.isNotEmpty ? 'Véhicules (${_pending.length})' : 'Véhicules'),
          ]),
        ),
        body: _loading
            ? const Loading()
            : TabBarView(children: [
                RefreshIndicator(
                  onRefresh: _load,
                  child: _dealers.isEmpty
                      ? ListView(children: const [
                          EmptyState(icon: Icons.storefront_outlined, title: 'Aucun annonceur'),
                        ])
                      : ListView(
                          padding: const EdgeInsets.all(12),
                          children: [for (final d in _dealers) _dealerCard(d)],
                        ),
                ),
                RefreshIndicator(
                  onRefresh: _load,
                  child: _pending.isEmpty
                      ? ListView(children: const [
                          EmptyState(icon: Icons.task_alt, title: 'Aucun véhicule à valider'),
                        ])
                      : ListView(
                          padding: const EdgeInsets.all(12),
                          children: [for (final v in _pending) _vehicleCard(v)],
                        ),
                ),
              ]),
      ),
    );
  }

  Widget _dealerCard(VehicleDealer d) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(d.businessName,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            ),
            StatusPill(label: kDealerStatus[d.status] ?? d.status, color: StatusPill.forStatus(d.status)),
          ]),
          Text(
            '${kDealerKinds[d.kind] ?? d.kind} · ${d.city} · ${d.fullName ?? ''}\n'
            '${d.phone ?? ''}${d.address != null ? ' · ${d.address}' : ''}',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          Text(
            '${d.online} en ligne / ${d.vehiclesTotal} véhicule(s) · quota ${d.quota ?? '∞'}',
            style: const TextStyle(fontSize: 12),
          ),
          if (d.documents.isNotEmpty)
            Wrap(spacing: 6, children: [
              for (final doc in d.documents)
                ActionChip(
                  avatar: const Icon(Icons.description_outlined, size: 16),
                  label: Text('${doc['type']}'),
                  onPressed: () => _openDoc('${doc['path']}'),
                ),
            ])
          else
            const Text('Aucun justificatif', style: TextStyle(fontSize: 12, color: Colors.black45)),
          if (d.adminNotes != null)
            Text('Note : ${d.adminNotes}', style: const TextStyle(fontSize: 12, color: AppTheme.danger)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            if (d.status != 'valide')
              FilledButton(onPressed: () => _reviewDealer(d, 'valide'), child: const Text('Valider')),
            if (d.status == 'en_attente')
              OutlinedButton(onPressed: () => _reviewDealer(d, 'refuse'), child: const Text('Refuser')),
            if (d.status == 'valide')
              OutlinedButton(onPressed: () => _reviewDealer(d, 'suspendu'), child: const Text('Suspendre')),
            if (_isSuper && d.status == 'valide')
              TextButton.icon(
                onPressed: () => _grant(d),
                icon: const Icon(Icons.card_giftcard_outlined, size: 18),
                label: const Text('Activer une offre'),
              ),
          ]),
        ]),
      ),
    );
  }

  Widget _vehicleCard(Vehicle v) {
    return Column(children: [
      VehicleCard(
        vehicle: v,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => VehiclePage(vehicleId: v.id)),
        ),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        OutlinedButton(onPressed: () => _reviewVehicle(v, false), child: const Text('Refuser')),
        const SizedBox(width: 8),
        FilledButton(onPressed: () => _reviewVehicle(v, true), child: const Text('Mettre en ligne')),
        const SizedBox(width: 4),
      ]),
      const SizedBox(height: 10),
    ]);
  }
}
