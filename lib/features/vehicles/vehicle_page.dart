import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';
import 'my_vehicle_requests_page.dart';
import 'vehicle_widgets.dart';

/// Fiche d'un véhicule : photos, caractéristiques, conditions de l'annonceur,
/// et les deux gestes du client — demander une location, faire une demande
/// d'achat. Le paiement se règle ensuite entre le client et l'annonceur.
class VehiclePage extends StatefulWidget {
  const VehiclePage({super.key, required this.vehicleId});
  final String vehicleId;

  @override
  State<VehiclePage> createState() => _VehiclePageState();
}

class _VehiclePageState extends State<VehiclePage> {
  Vehicle? _v;
  VehicleDealer? _dealer;
  List<String> _photos = [];
  List<(DateTime, DateTime)> _busy = [];
  Map<String, dynamic>? _contact;
  bool _loading = true;
  bool _busyAction = false;
  int _photo = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final v = await VehiclesService.get(widget.vehicleId);
      _v = v;
      if (v != null) {
        _photos = await VehiclesService.photos(v.id);
        _dealer = await VehiclesService.publicDealer(v.dealerId);
        if (v.forRent) _busy = await VehiclesService.busyDates(v.id);
        if (v.dealerId != uid) VehiclesService.registerView(v.id);
      }
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  bool get _mine => _v?.dealerId == uid;

  Future<void> _showContact() async {
    if (uid == null) {
      showError(context, 'Connecte-toi pour contacter l\'annonceur.');
      return;
    }
    setState(() => _busyAction = true);
    try {
      final c = await VehiclesService.dealerContact(widget.vehicleId);
      if (mounted) setState(() => _contact = c);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _busyAction = false);
  }

  // ------------------------------------------------------------ location

  Future<void> _rent() async {
    final v = _v!;
    var withDriver = !v.selfDrive && v.withDriver;
    DateTimeRange? range;
    final pickup = TextEditingController();
    final message = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final unit = withDriver ? v.dayDriverPrice : v.dayPrice;
        final days = range == null ? 0 : range!.end.difference(range!.start).inDays + 1;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Louer ${v.title}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              if (v.selfDrive && v.withDriver)
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Sans chauffeur')),
                    ButtonSegment(value: true, label: Text('Avec chauffeur')),
                  ],
                  selected: {withDriver},
                  onSelectionChanged: (s) => setS(() => withDriver = s.first),
                )
              else
                Text(withDriver ? 'Avec chauffeur' : 'Sans chauffeur',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.date_range),
                label: Text(range == null
                    ? 'Choisir les dates'
                    : 'Du ${formatDay(range!.start)} au ${formatDay(range!.end)} ($days j)'),
                onPressed: () async {
                  final now = DateTime.now();
                  final today = DateTime(now.year, now.month, now.day);
                  final r = await showDateRangePicker(
                    context: ctx,
                    firstDate: today,
                    lastDate: today.add(const Duration(days: 365)),
                    initialDateRange: range,
                    helpText: 'Dates de location',
                  );
                  if (r != null) setS(() => range = r);
                },
              ),
              if (_busy.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Déjà réservé : ${_busy.map((b) => '${formatDay(b.$1)} → ${formatDay(b.$2)}').join(', ')}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
              const SizedBox(height: 6),
              Text('Durée : ${v.minDays} à ${v.maxDays} jours',
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 12),
              TextField(
                controller: pickup,
                decoration: const InputDecoration(labelText: 'Lieu de prise en charge (facultatif)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: message,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Message à l\'annonceur (facultatif)'),
              ),
              const SizedBox(height: 14),
              if (unit != null && days > 0)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Estimation : ${Fmt.money(unit * days, v.currency)}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text('${Fmt.money(unit, v.currency)} × $days jour(s)'
                        '${!withDriver && v.deposit > 0 ? ' · caution ${Fmt.money(v.deposit, v.currency)}' : ''}',
                        style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 4),
                    const Text('Le paiement se règle directement avec l\'annonceur.',
                        style: TextStyle(fontSize: 12, color: Colors.black54)),
                  ]),
                ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: range == null ? null : () => Navigator.pop(ctx, true),
                child: const Text('Envoyer la demande'),
              ),
            ]),
          ),
        );
      }),
    );

    if (ok == true && range != null && mounted) {
      setState(() => _busyAction = true);
      try {
        await VehiclesService.requestRental(
          vehicleId: v.id,
          withDriver: withDriver,
          start: range!.start,
          end: range!.end,
          pickup: pickup.text.trim().isEmpty ? null : pickup.text.trim(),
          message: message.text.trim().isEmpty ? null : message.text.trim(),
        );
        if (mounted) {
          showOk(context, 'Demande envoyée. L\'annonceur va te répondre.');
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const MyVehicleRequestsPage()),
          );
        }
      } catch (e) {
        if (mounted) showError(context, VehiclesService.error(e));
      }
      if (mounted) setState(() => _busyAction = false);
    }
    pickup.dispose();
    message.dispose();
  }

  // --------------------------------------------------------------- achat

  Future<void> _buy() async {
    final v = _v!;
    final offer = TextEditingController();
    final message = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Acheter ${v.title}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('Prix affiché : ${Fmt.money(v.salePrice, v.currency)}'
              '${v.negotiable ? ' (négociable)' : ''}'),
          const SizedBox(height: 12),
          if (v.negotiable) ...[
            TextField(
              controller: offer,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Ton offre (facultatif)',
                suffixText: v.currency,
              ),
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: message,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Message à l\'annonceur',
              hintText: 'Ex. : je souhaite voir le véhicule samedi',
            ),
          ),
          const SizedBox(height: 10),
          const Text('Aucun paiement ne passe par l\'application : vous finalisez entre vous.',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Envoyer la demande d\'achat'),
          ),
        ]),
      ),
    );

    if (ok == true && mounted) {
      setState(() => _busyAction = true);
      try {
        await VehiclesService.requestPurchase(
          vehicleId: v.id,
          offer: num.tryParse(offer.text.replaceAll(RegExp(r'\s'), '')),
          message: message.text.trim().isEmpty ? null : message.text.trim(),
        );
        if (mounted) {
          showOk(context, 'Demande envoyée. L\'annonceur va te répondre.');
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const MyVehicleRequestsPage()),
          );
        }
      } catch (e) {
        if (mounted) showError(context, VehiclesService.error(e));
      }
      if (mounted) setState(() => _busyAction = false);
    }
    offer.dispose();
    message.dispose();
  }

  // ----------------------------------------------------------------- vue

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return Scaffold(
      appBar: AppBar(title: const Text('Véhicule')),
      body: _loading
          ? const Loading()
          : v == null
              ? const EmptyState(
                  icon: Icons.search_off,
                  title: 'Véhicule introuvable',
                  subtitle: 'Il a peut-être été retiré.',
                )
              : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                  _gallery(),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      VehicleDealChips(vehicle: v),
                      const SizedBox(height: 8),
                      Text(v.title,
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      Text(v.subtitle, style: const TextStyle(color: Colors.black54)),
                      const SizedBox(height: 12),
                      if (v.forSale)
                        Text(
                          '${Fmt.money(v.salePrice, v.currency)}${v.negotiable ? '  · négociable' : ''}',
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.primary),
                        ),
                      if (v.forRent) ...[
                        if (v.selfDrive && v.dayPrice != null)
                          Text('Sans chauffeur : ${Fmt.money(v.dayPrice, v.currency)} / jour',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (v.withDriver && v.dayDriverPrice != null)
                          Text('Avec chauffeur : ${Fmt.money(v.dayDriverPrice, v.currency)} / jour',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (v.selfDrive && v.deposit > 0)
                          Text('Caution : ${Fmt.money(v.deposit, v.currency)}',
                              style: const TextStyle(fontSize: 13, color: Colors.black54)),
                      ],
                      const SizedBox(height: 16),
                      if (_mine)
                        const Card(
                          child: ListTile(
                            leading: Icon(Icons.info_outline),
                            title: Text('C\'est ton véhicule'),
                            subtitle: Text('Gère-le depuis ton espace annonceur.'),
                          ),
                        )
                      else ...[
                        if (v.forRent)
                          FilledButton.icon(
                            onPressed: _busyAction ? null : _rent,
                            icon: const Icon(Icons.event_available),
                            label: const Text('Demander une location'),
                          ),
                        if (v.forSale) ...[
                          const SizedBox(height: 8),
                          (v.forRent
                              ? OutlinedButton.icon(
                                  onPressed: _busyAction ? null : _buy,
                                  icon: const Icon(Icons.shopping_bag_outlined),
                                  label: const Text('Faire une demande d\'achat'),
                                )
                              : FilledButton.icon(
                                  onPressed: _busyAction ? null : _buy,
                                  icon: const Icon(Icons.shopping_bag_outlined),
                                  label: const Text('Faire une demande d\'achat'),
                                )),
                        ],
                        const SizedBox(height: 8),
                        _contactBlock(),
                      ],
                      const SizedBox(height: 20),
                      const Text('Caractéristiques',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      SpecRow('Type', kVehicleTypes[v.type] ?? v.type),
                      SpecRow('État', v.isNew ? 'Neuf' : 'Occasion'),
                      if (v.year != null) SpecRow('Année', '${v.year}'),
                      if (v.mileage != null) SpecRow('Kilométrage', '${v.mileage} km'),
                      if (v.fuel != null) SpecRow('Carburant', kFuels[v.fuel] ?? v.fuel!),
                      if (v.transmission != null)
                        SpecRow('Boîte', kTransmissions[v.transmission] ?? v.transmission!),
                      if (v.seats != null) SpecRow('Places', '${v.seats}'),
                      SpecRow('Climatisation', v.airConditioning ? 'Oui' : 'Non'),
                      if (v.color != null && v.color!.isNotEmpty) SpecRow('Couleur', v.color!),
                      SpecRow('Ville', [v.neighborhood, v.city].whereType<String>()
                          .where((s) => s.isNotEmpty).join(', ')),
                      if (v.forRent) SpecRow('Durée de location', '${v.minDays} à ${v.maxDays} jours'),
                      if (v.description != null && v.description!.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        const Text('Description',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        Text(v.description!),
                      ],
                      if (_dealer != null) ...[
                        const SizedBox(height: 20),
                        _dealerBlock(_dealer!, v),
                      ],
                    ]),
                  ),
                ]),
    );
  }

  Widget _gallery() {
    if (_photos.isEmpty) {
      return Container(
        height: 200,
        color: const Color(0xFFE9EEEB),
        child: const Center(child: Icon(Icons.directions_car_outlined, size: 64, color: Colors.black26)),
      );
    }
    return SizedBox(
      height: 240,
      child: Stack(children: [
        PageView.builder(
          itemCount: _photos.length,
          onPageChanged: (i) => setState(() => _photo = i),
          itemBuilder: (_, i) => Image.network(
            VehiclesService.photoUrl(_photos[i]),
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFE9EEEB)),
          ),
        ),
        if (_photos.length > 1)
          Positioned(
            right: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('${_photo + 1}/${_photos.length}',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
          ),
      ]),
    );
  }

  Widget _contactBlock() {
    final c = _contact;
    if (c == null) {
      return OutlinedButton.icon(
        onPressed: _busyAction ? null : _showContact,
        icon: const Icon(Icons.phone_outlined),
        label: const Text('Voir le numéro de l\'annonceur'),
      );
    }
    final phone = c['phone'] as String?;
    final whatsapp = (c['whatsapp'] as String?) ?? phone;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${c['business_name'] ?? 'Annonceur'}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          if (phone != null)
            SelectableText(phone,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          if ((c['address'] as String?)?.isNotEmpty == true)
            Text('${c['address']}', style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 8),
          Row(children: [
            if (phone != null)
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => callNumber(context, phone),
                  icon: const Icon(Icons.call),
                  label: const Text('Appeler'),
                ),
              ),
            if (whatsapp != null) ...[
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => callNumber(context, whatsapp, whatsapp: true),
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('WhatsApp'),
                ),
              ),
            ],
          ]),
        ]),
      ),
    );
  }

  Widget _dealerBlock(VehicleDealer d, Vehicle v) {
    final conditions = <String>[
      if (v.forRent && d.kmPerDay != null)
        '${d.kmPerDay} km/jour inclus'
            '${d.extraKmPrice != null ? ', puis ${Fmt.money(d.extraKmPrice, v.currency)}/km' : ''}',
      if (v.forRent && d.fuelPolicy != null) kFuelPolicies[d.fuelPolicy] ?? d.fuelPolicy!,
      if (v.forRent && d.lateFeeHour != null)
        'Retard : ${Fmt.money(d.lateFeeHour, v.currency)}/heure après ${d.lateGraceMin} min',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.storefront_outlined, color: AppTheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(d.businessName,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            ),
            Text(kDealerKinds[d.kind] ?? d.kind,
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
          if (d.description != null && d.description!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(d.description!, style: const TextStyle(fontSize: 13)),
          ],
          if (conditions.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Conditions de location',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            for (final c in conditions)
              Text('• $c', style: const TextStyle(fontSize: 13)),
          ],
          if (v.forRent && d.rentalConditions != null && d.rentalConditions!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(d.rentalConditions!, style: const TextStyle(fontSize: 13, color: Colors.black87)),
          ],
        ]),
      ),
    );
  }
}
