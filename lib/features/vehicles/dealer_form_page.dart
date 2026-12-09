import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../services/session.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';

/// Création ou modification de la fiche annonceur, et de ses conditions
/// de location (affichées aux clients sur chaque véhicule à louer).
class DealerFormPage extends StatefulWidget {
  const DealerFormPage({super.key, this.dealer});
  final VehicleDealer? dealer;

  @override
  State<DealerFormPage> createState() => _DealerFormPageState();
}

class _DealerFormPageState extends State<DealerFormPage> {
  late String _kind;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _whatsapp = TextEditingController();
  final _city = TextEditingController();
  final _address = TextEditingController();
  final _description = TextEditingController();
  final _lateFee = TextEditingController();
  final _grace = TextEditingController();
  final _kmDay = TextEditingController();
  final _extraKm = TextEditingController();
  final _conditions = TextEditingController();
  String? _fuelPolicy;
  List<Map<String, dynamic>> _docs = [];
  bool _busy = false;

  bool get _isNew => widget.dealer == null;

  @override
  void initState() {
    super.initState();
    final d = widget.dealer;
    final p = context.read<AppSession>().profile;
    _kind = d?.kind ?? 'particulier';
    _name.text = d?.businessName ?? p?.fullName ?? '';
    _phone.text = d?.phone ?? '';
    _whatsapp.text = d?.whatsapp ?? '';
    _city.text = d?.city ?? p?.city ?? '';
    _address.text = d?.address ?? '';
    _description.text = d?.description ?? '';
    _lateFee.text = d?.lateFeeHour?.toString() ?? '';
    _grace.text = '${d?.lateGraceMin ?? 60}';
    _kmDay.text = d?.kmPerDay?.toString() ?? '';
    _extraKm.text = d?.extraKmPrice?.toString() ?? '';
    _conditions.text = d?.rentalConditions ?? '';
    _fuelPolicy = d?.fuelPolicy;
    _docs = d?.documents ?? [];
  }

  @override
  void dispose() {
    for (final c in [
      _name, _phone, _whatsapp, _city, _address, _description,
      _lateFee, _grace, _kmDay, _extraKm, _conditions,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _addDoc() async {
    final type = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.perm_identity),
            title: const Text('Pièce d\'identité'),
            onTap: () => Navigator.pop(ctx, 'piece_identite'),
          ),
          ListTile(
            leading: const Icon(Icons.business_outlined),
            title: const Text('Registre du commerce (RCCM)'),
            onTap: () => Navigator.pop(ctx, 'rccm'),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Autre justificatif'),
            onTap: () => Navigator.pop(ctx, 'autre'),
          ),
        ]),
      ),
    );
    if (type == null) return;
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1800,
      imageQuality: 85,
    );
    if (file == null) return;
    setState(() => _busy = true);
    try {
      final path = await VehiclesService.uploadDocument(file);
      setState(() => _docs = [..._docs, {'type': type, 'path': path}]);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  num? _num(TextEditingController c) => num.tryParse(c.text.replaceAll(RegExp(r'\s'), ''));

  Future<void> _save() async {
    if (_name.text.trim().length < 2) {
      showError(context, 'Indique ton nom ou celui de ton entreprise.');
      return;
    }
    if (_city.text.trim().isEmpty) {
      showError(context, 'Indique ta ville.');
      return;
    }
    setState(() => _busy = true);
    try {
      await VehiclesService.saveDealer({
        'kind': _kind,
        'business_name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'whatsapp': _whatsapp.text.trim(),
        'city': _city.text.trim(),
        'address': _address.text.trim(),
        'description': _description.text.trim(),
        'documents': _docs,
      });
      await VehiclesService.saveConditions({
        'late_fee_hour': _num(_lateFee)?.toString() ?? '',
        'late_grace_min': _num(_grace)?.toInt().toString() ?? '60',
        'km_per_day': _num(_kmDay)?.toInt().toString() ?? '',
        'extra_km_price': _num(_extraKm)?.toString() ?? '',
        'fuel_policy': _fuelPolicy ?? '',
        'rental_conditions': _conditions.text.trim(),
      });
      if (!mounted) return;
      showOk(context, _isNew ? 'Espace annonceur créé' : 'Fiche enregistrée');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'Créer mon espace annonceur' : 'Ma fiche annonceur')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Tu es', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final e in kDealerKinds.entries)
            ChoiceChip(
              label: Text(e.value),
              selected: _kind == e.key,
              onSelected: (_) => setState(() => _kind = e.key),
            ),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          decoration: InputDecoration(
            labelText: _kind == 'particulier' ? 'Ton nom' : 'Nom de l\'entreprise',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Téléphone de contact',
            helperText: 'Vide : le numéro de ton compte est utilisé.',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _whatsapp,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'WhatsApp (facultatif)'),
        ),
        const SizedBox(height: 8),
        TextField(controller: _city, decoration: const InputDecoration(labelText: 'Ville')),
        const SizedBox(height: 8),
        TextField(
          controller: _address,
          decoration: const InputDecoration(labelText: 'Adresse / quartier (facultatif)'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _description,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Présentation (facultatif)'),
        ),
        const SizedBox(height: 20),
        const Text('Justificatifs', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const Text(
          'Vus uniquement par l\'administration, pour valider ton compte.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        for (final d in _docs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: const Icon(Icons.check_circle_outline, color: Colors.green),
            title: Text(switch (d['type']) {
              'rccm' => 'Registre du commerce',
              'piece_identite' => 'Pièce d\'identité',
              _ => 'Justificatif',
            }),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _docs = [..._docs]..remove(d)),
            ),
          ),
        TextButton.icon(
          onPressed: _busy ? null : _addDoc,
          icon: const Icon(Icons.upload_file),
          label: const Text('Ajouter un justificatif'),
        ),
        const SizedBox(height: 20),
        const Text('Conditions de location',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const Text(
          'Seulement si tu loues des véhicules. Elles s\'affichent sur chaque véhicule à louer.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _kmDay,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Km inclus / jour'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _extraKm,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Prix du km en plus'),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _lateFee,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Retard : prix / heure'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _grace,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Tolérance (minutes)'),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        const Text('Carburant', style: TextStyle(fontSize: 13, color: Colors.black54)),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final e in kFuelPolicies.entries)
            ChoiceChip(
              label: Text(e.value),
              selected: _fuelPolicy == e.key,
              onSelected: (s) => setState(() => _fuelPolicy = s ? e.key : null),
            ),
        ]),
        const SizedBox(height: 8),
        TextField(
          controller: _conditions,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Autres conditions (facultatif)',
            hintText: 'Âge minimum, permis depuis 2 ans, zone de circulation…',
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Enregistrement…' : 'Enregistrer'),
        ),
      ]),
    );
  }
}
