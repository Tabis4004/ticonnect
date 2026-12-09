import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';

/// Tarifs des annonceurs : abonnements et mises « à la une ».
///
/// Lus par `create-payment` au moment du paiement : une modification
/// s'applique au prochain achat, sans republier l'application. Le tarif
/// `XX` vaut pour tous les pays qui n'ont pas le leur.
///
/// L'écriture est réservée au superadministrateur par la politique RLS de
/// `vehicle_offers` ; les autres administrateurs voient les tarifs en
/// lecture seule.
class AdminVehicleOffersPage extends StatefulWidget {
  const AdminVehicleOffersPage({super.key});

  @override
  State<AdminVehicleOffersPage> createState() => _AdminVehicleOffersPageState();
}

class _AdminVehicleOffersPageState extends State<AdminVehicleOffersPage> {
  List<Map<String, dynamic>> _rows = [];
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
      _rows = List<Map<String, dynamic>>.from(await db
          .from('vehicle_offers')
          .select()
          .order('sort_order')
          .order('country_code'));
      try {
        _isSuper = (await db.rpc('admin_role')) == 'superadmin';
      } catch (_) {
        _isSuper = false;
      }
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _edit(Map<String, dynamic>? row, {String? kind}) async {
    final isNew = row == null;
    final keyCode = '${row?['code'] ?? ''}';
    final keyCountry = '${row?['country_code'] ?? ''}';
    final isPlan = (row?['kind'] ?? kind) == 'dealer_plan';
    final code = TextEditingController(text: '${row?['code'] ?? ''}');
    final country = TextEditingController(text: '${row?['country_code'] ?? 'XX'}');
    final label = TextEditingController(text: '${row?['label'] ?? ''}');
    final description = TextEditingController(text: '${row?['description'] ?? ''}');
    final amount = TextEditingController(text: row == null ? '' : '${(row['amount'] as num?)?.round() ?? ''}');
    final currency = TextEditingController(text: '${row?['currency'] ?? 'XOF'}');
    final days = TextEditingController(text: '${row?['duration_days'] ?? 30}');
    final quota = TextEditingController(text: row?['vehicle_quota'] == null ? '' : '${row!['vehicle_quota']}');
    var active = row?['is_active'] != false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(isNew
              ? (isPlan ? 'Nouvel abonnement' : 'Nouvelle mise à la une')
              : 'Modifier le tarif'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (isNew) ...[
                TextField(
                  controller: code,
                  decoration: const InputDecoration(
                    labelText: 'Code',
                    helperText: 'Ex. : annonceur_starter, une_15j (sans espace)',
                  ),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: country,
                enabled: isNew,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Pays',
                  helperText: 'XX = tous les pays sans tarif propre ; TG, CI, BJ…',
                ),
              ),
              const SizedBox(height: 8),
              TextField(controller: label, decoration: const InputDecoration(labelText: 'Nom affiché')),
              const SizedBox(height: 8),
              TextField(
                controller: description,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Prix'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: currency,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Devise'),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              TextField(
                controller: days,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Durée', suffixText: 'jours'),
              ),
              if (isPlan) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: quota,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Véhicules en ligne',
                    helperText: 'Vide = illimité',
                  ),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Proposée aux annonceurs'),
                value: active,
                onChanged: (v) => setS(() => active = v),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enregistrer')),
          ],
        ),
      ),
    );

    if (ok == true) {
      final price = num.tryParse(amount.text.replaceAll(RegExp(r'\s'), ''));
      final duration = int.tryParse(days.text.trim());
      final cleanCode = code.text.trim().toLowerCase();
      final cc = country.text.trim().toUpperCase();
      String? error;
      if (price == null || price <= 0) error = 'Indique un prix supérieur à zéro.';
      if (duration == null || duration < 1 || duration > 366) error = 'Durée entre 1 et 366 jours.';
      if (label.text.trim().isEmpty) error = 'Indique un nom.';
      if (isNew && !RegExp(r'^[a-z0-9_]{3,40}$').hasMatch(cleanCode)) {
        error = 'Code : lettres minuscules, chiffres et _ uniquement.';
      }
      if (cc.length != 2) error = 'Pays : deux lettres (XX pour tous).';

      if (error != null) {
        if (mounted) showError(context, error);
      } else {
        final values = <String, dynamic>{
          'label': label.text.trim(),
          'description': description.text.trim().isEmpty ? null : description.text.trim(),
          'amount': price,
          'currency': currency.text.trim().isEmpty ? 'XOF' : currency.text.trim().toUpperCase(),
          'duration_days': duration,
          'vehicle_quota': isPlan ? int.tryParse(quota.text.trim()) : null,
          'is_active': active,
        };
        try {
          if (isNew) {
            await db.from('vehicle_offers').insert({
              ...values,
              'code': cleanCode,
              'country_code': cc,
              'kind': isPlan ? 'dealer_plan' : 'vehicle_boost',
              'sort_order': _rows.length * 10 + 10,
            });
          } else {
            await db
                .from('vehicle_offers')
                .update(values)
                .eq('code', keyCode)
                .eq('country_code', keyCountry);
          }
          if (mounted) showOk(context, 'Tarif enregistré');
          await _load();
        } catch (e) {
          if (mounted) showError(context, VehiclesService.error(e));
        }
      }
    }
    for (final c in [code, country, label, description, amount, currency, days, quota]) {
      c.dispose();
    }
  }

  Future<void> _addFor(String kind) => _edit(null, kind: kind);

  @override
  Widget build(BuildContext context) {
    final plans = _rows.where((r) => r['kind'] == 'dealer_plan').toList();
    final boosts = _rows.where((r) => r['kind'] == 'vehicle_boost').toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tarifs des annonceurs'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Loading()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                Text(
                  _isSuper
                      ? 'Un changement s\'applique au prochain paiement, sans republier l\'application. '
                          'Pour un prix propre à un pays, ajoute un tarif avec le même code et ce pays.'
                      : 'Lecture seule : seul le superadministrateur modifie les tarifs.',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 16),
                _section('Abonnements', plans, 'dealer_plan'),
                const SizedBox(height: 20),
                _section('À la une', boosts, 'vehicle_boost'),
                const SizedBox(height: 16),
                const Text(
                  'Le nombre de véhicules gratuits se règle dans Réglages → Véhicules → Quota gratuit.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ]),
            ),
    );
  }

  Widget _section(String title, List<Map<String, dynamic>> rows, String kind) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Text(title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primary)),
        ),
        if (_isSuper)
          TextButton.icon(
            onPressed: () => _addFor(kind),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Ajouter'),
          ),
      ]),
      for (final r in rows)
        Card(
          child: ListTile(
            onTap: _isSuper ? () => _edit(r) : null,
            title: Text('${r['label']}${r['country_code'] == 'XX' ? '' : ' — ${r['country_code']}'}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: r['is_active'] == false ? Colors.black38 : null,
                )),
            subtitle: Text(
              [
                '${r['duration_days']} jours',
                if (r['kind'] == 'dealer_plan')
                  r['vehicle_quota'] == null ? 'illimité' : '${r['vehicle_quota']} véhicules',
                if (r['is_active'] == false) 'désactivé',
                '${r['code']}',
              ].join(' · '),
              style: const TextStyle(fontSize: 12),
            ),
            trailing: Text(
              Fmt.money(r['amount'] as num?, '${r['currency']}'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
    ]);
  }
}
