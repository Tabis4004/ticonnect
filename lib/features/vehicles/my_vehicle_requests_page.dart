import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';
import 'vehicle_request_page.dart';
import 'vehicle_widgets.dart';

/// Demandes de location et d'achat envoyées par l'utilisateur.
class MyVehicleRequestsPage extends StatefulWidget {
  const MyVehicleRequestsPage({super.key});

  @override
  State<MyVehicleRequestsPage> createState() => _MyVehicleRequestsPageState();
}

class _MyVehicleRequestsPageState extends State<MyVehicleRequestsPage> {
  List<VehicleRequest> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _items = await VehiclesService.myRequests();
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mes demandes de véhicules')),
      body: _loading
          ? const Loading()
          : RefreshIndicator(
              onRefresh: _load,
              child: _items.isEmpty
                  ? ListView(children: const [
                      EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'Aucune demande',
                        subtitle: 'Tes demandes de location et d\'achat apparaîtront ici.',
                      ),
                    ])
                  : ListView(
                      padding: const EdgeInsets.all(12),
                      children: [for (final r in _items) RequestTile(request: r, onChanged: _load)],
                    ),
            ),
    );
  }
}

/// Ligne d'une demande, partagée entre le client et l'annonceur.
class RequestTile extends StatelessWidget {
  const RequestTile({super.key, required this.request, required this.onChanged, this.asDealer = false});
  final VehicleRequest request;
  final VoidCallback onChanged;
  final bool asDealer;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final who = asDealer
        ? '${r.client?['full_name'] ?? r.client?['username'] ?? 'Client'}'
        : null;
    final detail = r.isRental
        ? 'Location · ${formatDay(r.start)} → ${formatDay(r.end)} (${r.days} j)'
            '${r.withDriver ? ' · avec chauffeur' : ''}'
        : 'Achat${r.offer != null ? ' · offre ${Fmt.money(r.offer, r.currency)}' : ''}';
    return Card(
      child: ListTile(
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => VehicleRequestPage(requestId: r.id)),
          );
          onChanged();
        },
        title: Text(r.vehicleTitle, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          [if (who != null) who, detail, r.reference].join('\n'),
          style: const TextStyle(fontSize: 12),
        ),
        isThreeLine: true,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            StatusPill(
              label: kRequestStatus[r.status] ?? r.status,
              color: StatusPill.forStatus(r.status),
            ),
            if (r.extensionStatus == 'en_attente')
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Prolongation ?', style: TextStyle(fontSize: 11, color: Color(0xFF8A5A12))),
              ),
          ],
        ),
      ),
    );
  }
}
