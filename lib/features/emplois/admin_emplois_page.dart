import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../services/emplois_service.dart';
import '../../widgets/common.dart';
import '../vehicles/vehicle_widgets.dart' show askText;
import 'emplois_widgets.dart';
import 'job_offer_page.dart';

/// Modération des offres d'emploi et attribution manuelle d'un tarif
/// (paiement reçu hors application, geste commercial).
class AdminEmploisPage extends StatefulWidget {
  const AdminEmploisPage({super.key});

  @override
  State<AdminEmploisPage> createState() => _AdminEmploisPageState();
}

class _AdminEmploisPageState extends State<AdminEmploisPage> {
  List<JobOffer> _items = const [];
  bool _loading = true;
  String? _status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _items = await EmploisService.adminOffers();
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _suspend(JobOffer o) async {
    final notes = await askText(context,
        title: 'Suspendre « ${o.title} »', hint: 'Motif visible par l\'employeur', required: true);
    if (notes == null) return;
    try {
      await EmploisService.adminSuspend(o.id, notes);
      if (mounted) showOk(context, 'Offre suspendue.');
      _load();
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
  }

  Future<void> _grant() async {
    List<PlatformOffer> offers;
    try {
      offers = await EmploisService.offersFor(['job_offer', 'recruiter_pass', 'recruiter_pro']);
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
      return;
    }
    if (!mounted) return;
    final user = TextEditingController();
    final jobOffer = TextEditingController();
    String? code = offers.isEmpty ? null : offers.first.code;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final selected = offers.where((o) => o.code == code).firstOrNull;
          return AlertDialog(
            title: const Text('Attribuer un tarif'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextField(controller: user, decoration: const InputDecoration(labelText: 'Pseudo du compte')),
                const SizedBox(height: 12),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final o in offers)
                    ChoiceChip(
                      label: Text('${o.label} · ${Fmt.money(o.amount, o.currency)}'),
                      selected: code == o.code,
                      onSelected: (_) => setLocal(() => code = o.code),
                    ),
                ]),
                if (selected?.kind == 'job_offer') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: jobOffer,
                    decoration: const InputDecoration(
                        labelText: 'Identifiant de l\'offre',
                        helperText: 'Visible dans la liste (touche longue pour copier)'),
                  ),
                ],
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Attribuer'),
              ),
            ],
          );
        },
      ),
    );
    final username = user.text.trim().replaceFirst('@', '');
    final offerId = jobOffer.text.trim();
    user.dispose();
    jobOffer.dispose();
    if (ok != true || code == null || username.isEmpty) return;
    try {
      await EmploisService.adminGrant(username, code!, jobOfferId: offerId.isEmpty ? null : offerId);
      if (mounted) showOk(context, 'Tarif attribué à @$username.');
      _load();
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _status == null ? _items : _items.where((o) => o.status == _status).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Emplois — modération'),
        actions: [
          IconButton(
            tooltip: 'Attribuer un tarif',
            icon: const Icon(Icons.card_giftcard_outlined),
            onPressed: _grant,
          ),
        ],
      ),
      body: _loading
          ? const Loading()
          : Column(children: [
              SizedBox(
                height: 50,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  children: [
                    ChoiceChip(
                      label: Text('Toutes (${_items.length})'),
                      selected: _status == null,
                      onSelected: (_) => setState(() => _status = null),
                    ),
                    for (final e in kOfferStatus.entries) ...[
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: Text('${e.value} (${_items.where((o) => o.status == e.key).length})'),
                        selected: _status == e.key,
                        onSelected: (_) => setState(() => _status = e.key),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 40), children: [
                    if (shown.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 40),
                        child: EmptyState(icon: Icons.inbox_outlined, title: 'Rien ici'),
                      ),
                    for (final o in shown)
                      GestureDetector(
                        onLongPress: () => showOk(context, 'Identifiant : ${o.id}'),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          JobOfferCard(
                            offer: o,
                            showStatus: true,
                            onTap: () => Navigator.push(context,
                                MaterialPageRoute(builder: (_) => JobOfferPage(offerId: o.id))),
                          ),
                          if (o.status == 'publiee')
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
                                icon: const Icon(Icons.block, size: 18, color: Colors.redAccent),
                                label: const Text('Suspendre', style: TextStyle(color: Colors.redAccent)),
                                onPressed: () => _suspend(o),
                              ),
                            ),
                        ]),
                      ),
                  ]),
                ),
              ),
            ]),
    );
  }
}
