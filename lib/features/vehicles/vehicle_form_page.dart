import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../services/session.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';

/// Ajout ou modification d'un véhicule.
///
/// Le véhicule est créé en brouillon, ses photos déposées, puis il est
/// soumis : en validation, ou directement en ligne selon le réglage
/// d'administration. Le statut n'est jamais écrit par l'application.
class VehicleFormPage extends StatefulWidget {
  const VehicleFormPage({super.key, this.vehicleId});
  final String? vehicleId;

  @override
  State<VehicleFormPage> createState() => _VehicleFormPageState();
}

class _VehicleFormPageState extends State<VehicleFormPage> {
  final _title = TextEditingController();
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _year = TextEditingController();
  final _color = TextEditingController();
  final _mileage = TextEditingController();
  final _seats = TextEditingController();
  final _plate = TextEditingController();
  final _city = TextEditingController();
  final _neighborhood = TextEditingController();
  final _description = TextEditingController();
  final _salePrice = TextEditingController();
  final _dayPrice = TextEditingController();
  final _dayDriverPrice = TextEditingController();
  final _deposit = TextEditingController();
  final _minDays = TextEditingController(text: '1');
  final _maxDays = TextEditingController(text: '90');

  String _type = 'voiture';
  String _condition = 'occasion';
  String? _fuel;
  String? _transmission;
  bool _ac = true;
  bool _forSale = false;
  bool _negotiable = true;
  bool _forRent = false;
  bool _selfDrive = true;
  bool _withDriver = false;

  Vehicle? _existing;
  List<Map<String, dynamic>> _media = [];
  final List<XFile> _newPhotos = [];
  bool _loading = false;
  bool _busy = false;

  bool get _isNew => widget.vehicleId == null;

  @override
  void initState() {
    super.initState();
    _city.text = context.read<AppSession>().profile?.city ?? '';
    if (!_isNew) _load();
  }

  @override
  void dispose() {
    for (final c in [
      _title, _brand, _model, _year, _color, _mileage, _seats, _plate, _city,
      _neighborhood, _description, _salePrice, _dayPrice, _dayDriverPrice,
      _deposit, _minDays, _maxDays,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _s(num? v) => v == null ? '' : '${v.round()}';

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final v = await VehiclesService.get(widget.vehicleId!);
      if (v != null) {
        _existing = v;
        _title.text = v.title;
        _brand.text = v.brand;
        _model.text = v.model;
        _year.text = _s(v.year);
        _color.text = v.color ?? '';
        _mileage.text = _s(v.mileage);
        _seats.text = _s(v.seats);
        _plate.text = v.plate ?? '';
        _city.text = v.city;
        _neighborhood.text = v.neighborhood ?? '';
        _description.text = v.description ?? '';
        _salePrice.text = _s(v.salePrice);
        _dayPrice.text = _s(v.dayPrice);
        _dayDriverPrice.text = _s(v.dayDriverPrice);
        _deposit.text = _s(v.deposit);
        _minDays.text = '${v.minDays}';
        _maxDays.text = '${v.maxDays}';
        _type = v.type;
        _condition = v.isNew ? 'neuf' : 'occasion';
        _fuel = v.fuel;
        _transmission = v.transmission;
        _ac = v.airConditioning;
        _forSale = v.forSale;
        _negotiable = v.negotiable;
        _forRent = v.forRent;
        _selfDrive = v.selfDrive;
        _withDriver = v.withDriver;
        _media = await VehiclesService.media(v.id);
      }
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  num? _num(TextEditingController c) {
    final t = c.text.replaceAll(RegExp(r'[\s.]'), '');
    return t.isEmpty ? null : num.tryParse(t);
  }

  Future<void> _pickPhotos() async {
    final left = 12 - _media.length - _newPhotos.length;
    if (left <= 0) {
      showError(context, '12 photos au maximum.');
      return;
    }
    final picked = await ImagePicker().pickMultiImage(maxWidth: 1600, imageQuality: 82);
    if (picked.isEmpty) return;
    setState(() => _newPhotos.addAll(picked.take(left)));
  }

  Future<void> _removeExisting(Map<String, dynamic> m) async {
    setState(() => _busy = true);
    try {
      await VehiclesService.removePhoto('${m['id']}', '${m['storage_path']}');
      _media.remove(m);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  String? _validate() {
    if (_title.text.trim().length < 3) return 'Donne un titre (ex. : Toyota Corolla 2016).';
    if (_brand.text.trim().isEmpty || _model.text.trim().isEmpty) return 'Indique la marque et le modèle.';
    if (_city.text.trim().isEmpty) return 'Indique la ville.';
    if (!_forSale && !_forRent) return 'Choisis vente, location ou les deux.';
    if (_forSale && (_num(_salePrice) ?? 0) <= 0) return 'Indique le prix de vente.';
    if (_forRent) {
      if (!_selfDrive && !_withDriver) return 'Choisis sans chauffeur, avec chauffeur ou les deux.';
      if (_selfDrive && (_num(_dayPrice) ?? 0) <= 0) return 'Indique le prix par jour sans chauffeur.';
      if (_withDriver && (_num(_dayDriverPrice) ?? 0) <= 0) {
        return 'Indique le prix par jour avec chauffeur.';
      }
      final min = _num(_minDays)?.toInt() ?? 1;
      final max = _num(_maxDays)?.toInt() ?? 90;
      if (min < 1 || max > 365 || min > max) return 'Durées de location incohérentes.';
    }
    final y = _num(_year)?.toInt();
    if (y != null && (y < 1950 || y > DateTime.now().year + 1)) return 'Année invalide.';
    if (_media.isEmpty && _newPhotos.isEmpty) return 'Ajoute au moins une photo.';
    return null;
  }

  Map<String, dynamic> _values() {
    final country = context.read<AppSession>().profile?.countryCode ?? AppSession.currentCountry;
    return {
      'title': _title.text.trim(),
      'description': _description.text.trim().isEmpty ? null : _description.text.trim(),
      'vehicle_type': _type,
      'brand': _brand.text.trim(),
      'model': _model.text.trim(),
      'year': _num(_year)?.toInt(),
      'color': _color.text.trim().isEmpty ? null : _color.text.trim(),
      'condition': _condition,
      'mileage_km': _num(_mileage)?.toInt(),
      'fuel': _fuel,
      'transmission': _transmission,
      'seats': _num(_seats)?.toInt(),
      'air_conditioning': _ac,
      'plate': _plate.text.trim().isEmpty ? null : _plate.text.trim(),
      'country_code': _existing?.countryCode ?? country,
      'city': _city.text.trim(),
      'neighborhood': _neighborhood.text.trim().isEmpty ? null : _neighborhood.text.trim(),
      'for_sale': _forSale,
      'sale_price': _forSale ? _num(_salePrice) : null,
      'price_negotiable': _negotiable,
      'for_rent': _forRent,
      'self_drive': _forRent && _selfDrive,
      'with_driver': _forRent && _withDriver,
      'rent_day_price': _forRent && _selfDrive ? _num(_dayPrice) : null,
      'rent_day_driver_price': _forRent && _withDriver ? _num(_dayDriverPrice) : null,
      'deposit': _forRent && _selfDrive ? (_num(_deposit) ?? 0) : 0,
      'min_days': _forRent ? (_num(_minDays)?.toInt() ?? 1) : 1,
      'max_days': _forRent ? (_num(_maxDays)?.toInt() ?? 90) : 90,
    };
  }

  Future<void> _save({required bool submit}) async {
    final err = _validate();
    if (err != null) {
      showError(context, err);
      return;
    }
    setState(() => _busy = true);
    try {
      final id = _isNew
          ? await VehiclesService.createVehicle(_values())
          : widget.vehicleId!;
      if (!_isNew) await VehiclesService.updateVehicle(id, _values());

      var order = _media.length;
      for (final p in _newPhotos) {
        await VehiclesService.addPhoto(id, p, order++);
      }

      var message = 'Véhicule enregistré';
      final canSubmit = _isNew ||
          ['brouillon', 'refusee', 'retiree', 'expiree'].contains(_existing?.status);
      if (submit && canSubmit) {
        try {
          final st = await VehiclesService.submit(id);
          message = st == 'publiee' ? 'Véhicule en ligne' : 'Véhicule envoyé en validation';
        } catch (e) {
          // Enregistré quand même : l'annonceur publiera depuis son espace
          // (compte pas encore validé, quota atteint…).
          message = 'Enregistré en brouillon. ${VehiclesService.error(e)}';
        }
      }
      if (!mounted) return;
      showOk(context, message);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _chips(Map<String, String> options, String? value, ValueChanged<String?> onChange,
      {bool nullable = false}) {
    return Wrap(spacing: 6, runSpacing: 4, children: [
      for (final e in options.entries)
        ChoiceChip(
          label: Text(e.value),
          selected: value == e.key,
          onSelected: (s) => onChange(s ? e.key : (nullable ? null : value)),
        ),
    ]);
  }

  Widget _field(TextEditingController c, String label,
          {bool number = false, String? suffix, int lines = 1, String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          maxLines: lines,
          keyboardType: number ? TextInputType.number : TextInputType.text,
          decoration: InputDecoration(labelText: label, suffixText: suffix, hintText: hint),
        ),
      );

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      );

  @override
  Widget build(BuildContext context) {
    final status = _existing?.status;
    final submitLabel = _isNew || ['brouillon', 'refusee', 'retiree', 'expiree'].contains(status)
        ? 'Enregistrer et publier'
        : null;
    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'Ajouter un véhicule' : 'Modifier le véhicule')),
      body: _loading
          ? const Loading()
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (_existing?.reviewNotes != null && status == 'refusee')
                Card(
                  color: const Color(0xFFFDECEA),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('Refusé : ${_existing!.reviewNotes}'),
                  ),
                ),
              _section('Photos'),
              SizedBox(
                height: 92,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final m in _media)
                    _thumb(
                      Image.network(VehiclesService.photoUrl('${m['storage_path']}'),
                          fit: BoxFit.cover),
                      () => _removeExisting(m),
                    ),
                  for (final p in _newPhotos)
                    _thumb(
                      FutureBuilder(
                        future: p.readAsBytes(),
                        builder: (_, snap) => snap.hasData
                            ? Image.memory(snap.data!, fit: BoxFit.cover)
                            : const ColoredBox(color: Color(0xFFE9EEEB)),
                      ),
                      () => setState(() => _newPhotos.remove(p)),
                    ),
                  InkWell(
                    onTap: _busy ? null : _pickPhotos,
                    child: Container(
                      width: 88,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.black26),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.add_a_photo_outlined),
                    ),
                  ),
                ]),
              ),
              const Text('La première photo sert de vignette. 12 au maximum.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
              _section('Le véhicule'),
              _field(_title, 'Titre de l\'annonce', hint: 'Ex. : Toyota RAV4 2018 automatique'),
              _chips(kVehicleTypes, _type, (v) => setState(() => _type = v ?? _type)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _field(_brand, 'Marque')),
                const SizedBox(width: 8),
                Expanded(child: _field(_model, 'Modèle')),
              ]),
              Row(children: [
                Expanded(child: _field(_year, 'Année', number: true)),
                const SizedBox(width: 8),
                Expanded(child: _field(_color, 'Couleur')),
              ]),
              _chips(const {'occasion': 'Occasion', 'neuf': 'Neuf'}, _condition,
                  (v) => setState(() => _condition = v ?? _condition)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _field(_mileage, 'Kilométrage', number: true, suffix: 'km')),
                const SizedBox(width: 8),
                Expanded(child: _field(_seats, 'Places', number: true)),
              ]),
              const Text('Carburant', style: TextStyle(fontSize: 13, color: Colors.black54)),
              _chips(kFuels, _fuel, (v) => setState(() => _fuel = v), nullable: true),
              const SizedBox(height: 6),
              const Text('Boîte de vitesses', style: TextStyle(fontSize: 13, color: Colors.black54)),
              _chips(kTransmissions, _transmission, (v) => setState(() => _transmission = v),
                  nullable: true),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Climatisation'),
                value: _ac,
                onChanged: (v) => setState(() => _ac = v),
              ),
              _field(_plate, 'Immatriculation (facultatif)'),
              Row(children: [
                Expanded(child: _field(_city, 'Ville')),
                const SizedBox(width: 8),
                Expanded(child: _field(_neighborhood, 'Quartier')),
              ]),
              _field(_description, 'Description', lines: 4,
                  hint: 'Entretien, options, état général…'),
              _section('Vente'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('À vendre'),
                value: _forSale,
                onChanged: (v) => setState(() => _forSale = v),
              ),
              if (_forSale) ...[
                _field(_salePrice, 'Prix de vente', number: true, suffix: 'XOF'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Prix négociable'),
                  value: _negotiable,
                  onChanged: (v) => setState(() => _negotiable = v ?? true),
                ),
              ],
              _section('Location'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('À louer'),
                value: _forRent,
                onChanged: (v) => setState(() => _forRent = v),
              ),
              if (_forRent) ...[
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sans chauffeur'),
                  value: _selfDrive,
                  onChanged: (v) => setState(() => _selfDrive = v ?? false),
                ),
                if (_selfDrive) ...[
                  _field(_dayPrice, 'Prix par jour sans chauffeur', number: true, suffix: 'XOF'),
                  _field(_deposit, 'Caution', number: true, suffix: 'XOF'),
                ],
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Avec chauffeur'),
                  value: _withDriver,
                  onChanged: (v) => setState(() => _withDriver = v ?? false),
                ),
                if (_withDriver)
                  _field(_dayDriverPrice, 'Prix par jour avec chauffeur', number: true, suffix: 'XOF'),
                Row(children: [
                  Expanded(child: _field(_minDays, 'Durée minimum', number: true, suffix: 'j')),
                  const SizedBox(width: 8),
                  Expanded(child: _field(_maxDays, 'Durée maximum', number: true, suffix: 'j')),
                ]),
              ],
              const SizedBox(height: 20),
              if (submitLabel != null)
                FilledButton(
                  onPressed: _busy ? null : () => _save(submit: true),
                  child: Text(_busy ? 'Enregistrement…' : submitLabel),
                ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : () => _save(submit: false),
                child: Text(submitLabel == null ? 'Enregistrer' : 'Enregistrer en brouillon'),
              ),
              const SizedBox(height: 24),
            ]),
    );
  }

  Widget _thumb(Widget image, VoidCallback onRemove) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Stack(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(width: 88, height: 88, child: image),
          ),
          Positioned(
            right: 2,
            top: 2,
            child: InkWell(
              onTap: _busy ? null : onRemove,
              child: const CircleAvatar(
                radius: 12,
                backgroundColor: Colors.black54,
                child: Icon(Icons.close, size: 14, color: Colors.white),
              ),
            ),
          ),
        ]),
      );
}
