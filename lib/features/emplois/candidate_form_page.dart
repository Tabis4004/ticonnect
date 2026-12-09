import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/emplois_service.dart';
import '../../services/session.dart';
import '../../widgets/common.dart';
import 'emplois_widgets.dart';

/// Profil candidat (gratuit) : il sert à postuler et à être trouvé par
/// les employeurs. Le numéro n'est jamais affiché publiquement.
class CandidateFormPage extends StatefulWidget {
  const CandidateFormPage({super.key, this.candidate});
  final Candidate? candidate;

  @override
  State<CandidateFormPage> createState() => _CandidateFormPageState();
}

class _CandidateFormPageState extends State<CandidateFormPage> {
  final _form = GlobalKey<FormState>();
  Candidate? get _c => widget.candidate;
  late final _headline = TextEditingController(text: _c?.headline);
  late final _bio = TextEditingController(text: _c?.bio);
  late final _years = TextEditingController(text: _c?.years?.toString());
  late final _salary = TextEditingController(text: _c?.salaryExpected?.round().toString());
  late final _city = TextEditingController(text: _c?.city);
  late final _neighborhood = TextEditingController(text: _c?.neighborhood);
  late List<int> _trades = [...?_c?.tradeIds];
  late final Set<String> _contracts = {...?_c?.contractTypes};
  late bool _housedOk = _c?.housedOk ?? false;
  late bool _visible = _c?.isVisible ?? true;
  late DateTime? _available = _c?.availableFrom;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_c == null) {
      final p = context.read<AppSession>().profile;
      _city.text = p?.city ?? '';
      _neighborhood.text = p?.neighborhood ?? '';
      _contracts.add('temps_plein');
    }
  }

  @override
  void dispose() {
    for (final c in [_headline, _bio, _years, _salary, _city, _neighborhood]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _nullable(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_trades.isEmpty) {
      showError(context, 'Choisis au moins un métier.');
      return;
    }
    if (_contracts.isEmpty) {
      showError(context, 'Choisis au moins un type de contrat.');
      return;
    }
    final p = context.read<AppSession>().profile;
    setState(() => _busy = true);
    try {
      await EmploisService.saveCandidate({
        'trade_ids': _trades,
        'headline': _headline.text.trim(),
        'bio': _nullable(_bio),
        'years_experience': int.tryParse(_years.text.trim()),
        'contract_types': _contracts.toList(),
        'housed_ok': _housedOk,
        'salary_expected': num.tryParse(_salary.text.replaceAll(RegExp(r'[^0-9]'), '')),
        'country_code': _c?.countryCode ?? p?.countryCode,
        'city': _city.text.trim(),
        'neighborhood': _nullable(_neighborhood),
        'available_from': _available?.toIso8601String().substring(0, 10),
        'is_visible': _visible,
      });
      if (!mounted) return;
      showOk(context, 'Profil candidat enregistré.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(s, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mon profil candidat')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: [
          const Text(
            'Gratuit. Les employeurs voient ton prénom, tes métiers et ta ville. '
            'Ton numéro reste caché : il n\'est donné qu\'aux employeurs que tu choisis '
            'ou qui ont un pass recruteur.',
            style: TextStyle(color: Colors.black54),
          ),
          _label('Mes métiers (5 au plus)'),
          TradePicker(selected: _trades, max: 5, onChanged: (v) => setState(() => _trades = v)),
          _label('Présentation'),
          TextFormField(
            controller: _headline,
            maxLength: 120,
            decoration: const InputDecoration(
                labelText: 'En une phrase', hintText: 'Ex. Cuisinière, 6 ans en famille, cuisine locale et européenne'),
            validator: (v) => (v ?? '').trim().length < 5 ? 'Au moins 5 caractères' : null,
          ),
          TextFormField(
            controller: _bio,
            maxLines: 4,
            decoration: const InputDecoration(
                labelText: 'Expérience (facultatif)', hintText: 'Anciens postes, savoir-faire, langues…'),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _years,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Années d\'expérience'),
          ),
          _label('Ce que je cherche'),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final e in kContractTypes.entries)
              FilterChip(
                label: Text(e.value),
                selected: _contracts.contains(e.key),
                onSelected: (on) => setState(() => on ? _contracts.add(e.key) : _contracts.remove(e.key)),
              ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('J\'accepte d\'être logé chez l\'employeur'),
            value: _housedOk,
            onChanged: (v) => setState(() => _housedOk = v),
          ),
          TextFormField(
            controller: _salary,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Salaire mensuel souhaité (facultatif)'),
          ),
          const SizedBox(height: 10),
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
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            icon: const Icon(Icons.event_available_outlined),
            label: Text(_available == null
                ? 'Disponible tout de suite'
                : 'Disponible à partir du ${dayLabel(_available)}'),
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                firstDate: now.subtract(const Duration(days: 1)),
                lastDate: now.add(const Duration(days: 365)),
                initialDate: _available ?? now,
              );
              setState(() => _available = d);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Visible par les employeurs'),
            subtitle: const Text('Désactive quand tu as trouvé un poste'),
            value: _visible,
            onChanged: (v) => setState(() => _visible = v),
          ),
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
                : const Text('Enregistrer mon profil'),
          ),
        ),
      ),
    );
  }
}
