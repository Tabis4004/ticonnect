import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';

/// Tarifs de la plateforme : annonceurs auto (abonnements, « à la une »)
/// et Emplois (offre d'emploi, pass recruteur, Recruteur Pro).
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
          title: Text(isNew ? 'Nouveau tarif — ${_kindTitles[row?['kind'] ?? kind] ?? ''}' : 'Modifier le tarif'),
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
                title: const Text('Proposé à la vente'),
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
              'kind': kind ?? 'vehicle_boost',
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
    List<Map<String, dynamic>> of(String kind) => _rows.where((r) => r['kind'] == kind).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tarifs'),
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
                const _Group('Véhicules'),
                _section(_kindTitles['dealer_plan']!, of('dealer_plan'), 'dealer_plan'),
                const SizedBox(height: 20),
                _section(_kindTitles['vehicle_boost']!, of('vehicle_boost'), 'vehicle_boost'),
                const SizedBox(height: 8),
                const Text(
                  'Le nombre de véhicules gratuits se règle dans Réglages → Véhicules → Quota gratuit.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 28),
                const _Group('Emplois'),
                _section(_kindTitles['job_offer']!, of('job_offer'), 'job_offer'),
                const SizedBox(height: 20),
                _section(_kindTitles['recruiter_pass']!, of('recruiter_pass'), 'recruiter_pass'),
                const SizedBox(height: 20),
                _section(_kindTitles['recruiter_pro']!, of('recruiter_pro'), 'recruiter_pro'),
                const SizedBox(height: 8),
                const Text(
                  'Première offre gratuite, publication payante et durée d\'une offre : '
                  'Réglages → Emplois.',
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

const _kindTitles = <String, String>{
  'dealer_plan': 'Abonnements annonceurs',
  'vehicle_boost': 'À la une',
  'job_offer': 'Offre d\'emploi',
  'recruiter_pass': 'Pass recruteur',
  'recruiter_pro': 'Recruteur Pro',
};

class _Group extends StatelessWidget {
  const _Group(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(title.toUpperCase(),
            style: const TextStyle(fontSize: 12, letterSpacing: 1.2, color: Colors.black45, fontWeight: FontWeight.w700)),
      );
}
