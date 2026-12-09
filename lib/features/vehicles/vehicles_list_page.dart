import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/session.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';
import 'dealer_space_page.dart';
import 'my_vehicle_requests_page.dart';
import 'vehicle_page.dart';
import 'vehicle_widgets.dart';

/// Le catalogue : véhicules à vendre et à louer, dans le pays de
/// l'utilisateur par défaut. Les véhicules « à la une » remontent en tête
/// (ordre décidé côté base).
class VehiclesListPage extends StatefulWidget {
  const VehiclesListPage({super.key});

  @override
  State<VehiclesListPage> createState() => _VehiclesListPageState();
}

class _VehiclesListPageState extends State<VehiclesListPage> {
  final _search = TextEditingController();
  List<Vehicle> _items = [];
  bool _loading = true;
  String? _error;
  String? _deal;
  String? _type;
  bool _allCountries = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final country = context.read<AppSession>().profile?.countryCode;
      _items = await VehiclesService.browse(
        countryCode: _allCountries ? null : country,
        deal: _deal,
        type: _type,
        query: _search.text,
      );
    } catch (e) {
      _error = VehiclesService.error(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Widget _dealChip(String? value, String label) => ChoiceChip(
        label: Text(label),
        selected: _deal == value,
        onSelected: (_) {
          setState(() => _deal = value);
          _load();
        },
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Véhicules'),
        actions: [
          IconButton(
            tooltip: 'Mes demandes',
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MyVehicleRequestsPage()),
            ),
          ),
          IconButton(
            tooltip: 'Espace annonceur',
            icon: const Icon(Icons.storefront_outlined),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DealerSpacePage()),
              );
              if (mounted) _load();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              hintText: 'Marque, modèle…',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _load),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 4, children: [
            _dealChip(null, 'Tout'),
            _dealChip('vente', 'À vendre'),
            _dealChip('location', 'À louer'),
          ]),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  label: const Text('Tous types'),
                  selected: _type == null,
                  onSelected: (_) {
                    setState(() => _type = null);
                    _load();
                  },
                ),
              ),
              for (final e in kVehicleTypes.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(e.value),
                    selected: _type == e.key,
                    onSelected: (_) {
                      setState(() => _type = _type == e.key ? null : e.key);
                      _load();
                    },
                  ),
                ),
            ]),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Tous les pays'),
            value: _allCountries,
            onChanged: (v) {
              setState(() => _allCountries = v);
              _load();
            },
          ),
          if (_loading)
            const Loading()
          else if (_error != null)
            EmptyState(
              icon: Icons.error_outline,
              title: 'Chargement impossible',
              subtitle: _error,
              action: OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
            )
          else if (_items.isEmpty)
            EmptyState(
              icon: Icons.directions_car_outlined,
              title: 'Aucun véhicule pour le moment',
              subtitle: 'Tu vends ou loues des véhicules ? Publie-les depuis ton espace annonceur.',
              action: FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const DealerSpacePage()),
                ),
                icon: const Icon(Icons.storefront_outlined),
                label: const Text('Espace annonceur'),
              ),
            )
          else
            for (final v in _items)
              VehicleCard(
                vehicle: v,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => VehiclePage(vehicleId: v.id)),
                ),
              ),
        ]),
      ),
    );
  }
}
