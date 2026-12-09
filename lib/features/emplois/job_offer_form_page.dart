import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../services/emplois_service.dart';
import '../../services/session.dart';
import '../../widgets/common.dart';
import 'emplois_widgets.dart';

/// Création ou modification d'une offre d'emploi, puis publication.
///
/// La publication passe par le serveur : gratuite pour la première offre
/// ou avec Recruteur Pro, sinon l'offre attend son paiement.
class JobOfferFormPage extends StatefulWidget {
  const JobOfferFormPage({super.key, this.offer});
  final JobOffer? offer;

  @override
  State<JobOfferFormPage> createState() => _JobOfferFormPageState();
}

class _JobOfferFormPageState extends State<JobOfferFormPage> {
  final _form = GlobalKey<FormState>();
  JobOffer? get _o => widget.offer;
  late final _title = TextEditingController(text: _o?.title);
  late final _employer = TextEditingController(text: _o?.employerName);
  late final _description = TextEditingController(text: _o?.description);
  late final _salaryMin = TextEditingController(text: _o?.salaryMin?.round().toString());
  late final _salaryMax = TextEditingController(text: _o?.salaryMax?.round().toString());
  late final _schedule = TextEditingController(text: _o?.schedule);
  late final _city = TextEditingController(text: _o?.city);
  late final _neighborhood = TextEditingController(text: _o?.neighborhood);
  late final _positions = TextEditingController(text: '${_o?.positions ?? 1}');

  late String _kind = (_o?.isPro ?? false) ? 'professionnel' : 'particulier';
  late List<int> _trade = _o == null ? <int>[] : [_o!.tradeId];
  late String _contract = _o?.contractType ?? 'temps_plein';
  late String _period = _o?.salaryPeriod ?? 'mois';
  late bool _housed = _o?.housed ?? false;
  late bool _fed = _o?.fed ?? false;
  late DateTime? _start = _o?.startDate;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_o == null) {
      final p = context.read<AppSession>().profile;
      _city.text = p?.city ?? '';
      _neighborhood.text = p?.neighborhood ?? '';
    }
  }

  @override
  void dispose() {
    for (final c in [
      _title, _employer, _description, _salaryMin, _salaryMax,
      _schedule, _city, _neighborhood, _positions,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  num? _num(TextEditingController c) =>
      num.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), ''));

  String? _nullable(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Map<String, dynamic> _values() {
    final p = context.read<AppSession>().profile;
    return {
      'employer_kind': _kind,
      'employer_name': _nullable(_employer),
      'trade_id': _trade.first,
      'title': _title.text.trim(),
      'description': _nullable(_description),
      'contract_type': _contract,
      'salary_min': _num(_salaryMin),
      'salary_max': _num(_salaryMax),
      'salary_period': _period,
      'housed': _housed,
      'fed': _fed,
      'schedule': _nullable(_schedule),
      'start_date': _start?.toIso8601String().substring(0, 10),
      'positions': (_num(_positions) ?? 1).clamp(1, 50).toInt(),
      'city': _city.text.trim(),
      'neighborhood': _nullable(_neighborhood),
      if (_o == null) 'country_code': p?.countryCode,
    };
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_trade.isEmpty) {
      showError(context, 'Choisis le métier recherché.');
      return;
    }
    setState(() => _busy = true);
    try {
      final values = _values();
      final current = _o;
      String id;
      if (current == null) {
        id = await EmploisService.createOffer(values);
      } else {
        id = current.id;
        await EmploisService.updateOffer(id, values);
      }
      final needsPublish = current == null ||
          ['en_attente_paiement', 'retiree', 'expiree'].contains(current.status);
      if (needsPublish) {
        final result = await EmploisService.publish(id);
        if (!mounted) return;
        if (result == 'publiee') {
          showOk(context, 'Ton offre est en ligne. Les candidats du métier sont prévenus.');
        } else {
          await _payToPublish(id);
        }
      } else if (mounted) {
        showOk(context, 'Offre mise à jour.');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  /// L'offre est enregistrée ; il reste à la payer (ou à prendre Pro).
  Future<void> _payToPublish(String id) async {
    final offers = await EmploisService.offersFor(['job_offer', 'recruiter_pro']);
    if (!mounted) return;
    final picked = await showModalBottomSheet<PlatformOffer>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Publier ton offre',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
              'Ton offre est enregistrée. Elle sera visible par tous les candidats dès le paiement.',
              style: TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 10),
            for (final o in offers)
              Card(
                child: ListTile(
                  leading: Icon(
                    o.kind == 'recruiter_pro' ? Icons.workspace_premium_outlined : Icons.campaign_outlined,
                    color: kEmploisInk,
                  ),
                  title: Text(o.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(o.description ??
                      (o.kind == 'recruiter_pro'
                          ? 'Offres et contacts illimités ${o.days} jours'
                          : 'En ligne ${o.days} jours, candidats prévenus')),
                  trailing: Text(Fmt.money(o.amount, o.currency),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  onTap: () => Navigator.pop(ctx, o),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Plus tard (je la retrouve dans mon espace)'),
            ),
          ]),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final paid = await payEmploi(context, picked,
        jobOfferId: picked.kind == 'job_offer' ? id : null);
    // Recruteur Pro payé : la publication devient gratuite.
    if (paid && picked.kind == 'recruiter_pro') {
      final r = await EmploisService.publish(id);
      if (mounted && r == 'publiee') showOk(context, 'Ton offre est en ligne.');
    }
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      initialDate: _start ?? now,
    );
    if (d != null) setState(() => _start = d);
  }

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(s, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_o == null ? 'Nouvelle offre' : 'Modifier l\'offre')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: [
          _label('Tu recrutes en tant que'),
          Wrap(spacing: 8, children: [
            ChoiceChip(
              label: const Text('Particulier'),
              selected: _kind == 'particulier',
              onSelected: (_) => setState(() => _kind = 'particulier'),
            ),
            ChoiceChip(
              label: const Text('Restaurant, hôtel, entreprise'),
              selected: _kind == 'professionnel',
              onSelected: (_) => setState(() => _kind = 'professionnel'),
            ),
          ]),
          if (_kind == 'professionnel')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: TextFormField(
                controller: _employer,
                decoration: const InputDecoration(labelText: 'Nom de l\'établissement'),
                validator: (v) =>
                    _kind == 'professionnel' && (v ?? '').trim().isEmpty ? 'Obligatoire' : null,
              ),
            ),
          _label('Métier recherché'),
          TradePicker(selected: _trade, onChanged: (v) => setState(() => _trade = v)),
          _label('Le poste'),
          TextFormField(
            controller: _title,
            decoration: const InputDecoration(
                labelText: 'Intitulé', hintText: 'Ex. Cuisinière pour famille de 5 personnes'),
            validator: (v) => (v ?? '').trim().length < 5 ? 'Au moins 5 caractères' : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _description,
            maxLines: 5,
            decoration: const InputDecoration(
                labelText: 'Description', hintText: 'Tâches, profil attendu, conditions…'),
          ),
          _label('Contrat'),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final e in kContractTypes.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: _contract == e.key,
                onSelected: (_) => setState(() => _contract = e.key),
              ),
          ]),
          const SizedBox(height: 10),
          TextFormField(
            controller: _schedule,
            decoration: const InputDecoration(
                labelText: 'Horaires (facultatif)', hintText: 'Ex. 7h–16h, repos le dimanche'),
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Logé'),
            value: _housed,
            onChanged: (v) => setState(() => _housed = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Nourri'),
            value: _fed,
            onChanged: (v) => setState(() => _fed = v),
          ),
          _label('Salaire'),
          Row(children: [
            Expanded(
              child: TextFormField(
                controller: _salaryMin,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'De'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                controller: _salaryMax,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'À'),
                validator: (_) {
                  final a = _num(_salaryMin), b = _num(_salaryMax);
                  return (a != null && b != null && a > b) ? 'Inférieur au minimum' : null;
                },
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final e in kSalaryPeriods.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: _period == e.key,
                onSelected: (_) => setState(() => _period = e.key),
              ),
          ]),
          _label('Lieu et démarrage'),
          Row(children: [
            Expanded(
              child: TextFormField(
                controller: _city,
                decoration: const InputDecoration(labelText: 'Ville'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Obligatoire' : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                controller: _neighborhood,
                decoration: const InputDecoration(labelText: 'Quartier'),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: const Icon(Icons.event_outlined),
                label: Text(_start == null ? 'Date de début' : dayLabel(_start)),
                onPressed: _pickStart,
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 110,
              child: TextFormField(
                controller: _positions,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Postes'),
              ),
            ),
          ]),
        ]),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kEmploisInk),
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                    width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                : Text(_o?.status != 'publiee' ? 'Publier l\'offre' : 'Enregistrer'),
          ),
        ),
      ),
    );
  }
}
