import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formatters.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/common.dart';
import 'vehicle_page.dart';
import 'vehicle_widgets.dart';

/// Une demande (location ou achat), vue par le client ou par l'annonceur.
///
/// Les deux parties voient la même fiche ; seuls les gestes diffèrent.
/// Chaque geste est une fonction SQL qui vérifie qui appelle et à quelle
/// étape : l'écran ne fait que proposer ce que la base acceptera.
class VehicleRequestPage extends StatefulWidget {
  const VehicleRequestPage({super.key, required this.requestId});
  final String requestId;

  @override
  State<VehicleRequestPage> createState() => _VehicleRequestPageState();
}

class _VehicleRequestPageState extends State<VehicleRequestPage> {
  VehicleRequest? _r;
  Map<String, dynamic>? _dealerContact;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final row = await db
          .from('vehicle_requests')
          .select('*, vehicle:vehicles(id, title, brand, model, city, currency), '
              'client:profiles!vehicle_requests_client_id_fkey(full_name, username)')
          .eq('id', widget.requestId)
          .maybeSingle();
      _r = row == null ? null : VehicleRequest(row);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  bool get _isDealer => _r?.dealerId == uid;

  Future<void> _run(Future<void> Function() action, String ok) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showOk(context, ok);
      await _load();
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<bool> _confirm(String title, String body) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Non')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Oui')),
        ],
      ),
    );
    return r == true;
  }

  // -------------------------------------------------------------- gestes

  Future<void> _respond(bool accept) async {
    final note = await askText(
      context,
      title: accept ? 'Accepter la demande' : 'Refuser la demande',
      hint: accept ? 'Message au client (facultatif)' : 'Motif (facultatif)',
      ok: accept ? 'Accepter' : 'Refuser',
    );
    if (note == null) return;
    await _run(
      () => VehiclesService.respond(widget.requestId, accept, note: note.isEmpty ? null : note),
      accept ? 'Demande acceptée' : 'Demande refusée',
    );
  }

  Future<void> _progress(String status, String question, String ok) async {
    if (!await _confirm('Confirmer', question)) return;
    await _run(() => VehiclesService.progress(widget.requestId, status), ok);
  }

  Future<void> _cancel() async {
    if (!await _confirm('Annuler la demande ?', 'L\'annonceur sera prévenu.')) return;
    await _run(() => VehiclesService.cancel(widget.requestId), 'Demande annulée');
  }

  Future<void> _askExtension() async {
    var days = 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Prolonger la location'),
          content: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(
              onPressed: days > 1 ? () => setS(() => days--) : null,
              icon: const Icon(Icons.remove_circle_outline),
            ),
            Text('$days jour(s)', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            IconButton(
              onPressed: days < 30 ? () => setS(() => days++) : null,
              icon: const Icon(Icons.add_circle_outline),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Demander')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _run(() => VehiclesService.askExtension(widget.requestId, days), 'Prolongation demandée');
  }

  Future<void> _addDocument() async {
    final r = _r!;
    final type = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: const Text('Permis de conduire'),
            onTap: () => Navigator.pop(ctx, 'permis'),
          ),
          ListTile(
            leading: const Icon(Icons.perm_identity),
            title: const Text('Pièce d\'identité'),
            onTap: () => Navigator.pop(ctx, 'piece_identite'),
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
    await _run(() async {
      final path = await VehiclesService.uploadDocument(file, requestId: r.id);
      await VehiclesService.setRequestDocuments(r.id, [
        ...r.documents.where((d) => d['type'] != type),
        {'type': type, 'path': path},
      ]);
    }, 'Document ajouté');
  }

  Future<void> _openDocument(String path) async {
    try {
      final url = await VehiclesService.documentUrl(path);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
  }

  Future<void> _inspection(String phase) async {
    final km = TextEditingController();
    final notes = TextEditingController();
    var fuel = 'plein';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(phase == 'depart' ? 'État des lieux — départ' : 'État des lieux — retour'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: km,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Kilométrage', suffixText: 'km'),
              ),
              const SizedBox(height: 8),
              // Des puces plutôt qu'un menu déroulant : le paramètre de
              // valeur initiale de DropdownButtonFormField a changé de nom
              // entre deux versions de Flutter (voir listing_form_page).
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Carburant', style: TextStyle(fontSize: 13, color: Colors.black54)),
              ),
              Wrap(spacing: 6, children: [
                for (final f in const ['plein', '3/4', '1/2', '1/4', 'réserve'])
                  ChoiceChip(
                    label: Text(f),
                    selected: fuel == f,
                    onSelected: (_) => setS(() => fuel = f),
                  ),
              ]),
              const SizedBox(height: 8),
              TextField(
                controller: notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Remarques',
                  hintText: 'Rayures, propreté, accessoires…',
                ),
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
      await _run(
        () => VehiclesService.saveInspection(widget.requestId, phase, {
          'km': int.tryParse(km.text.replaceAll(RegExp(r'\s'), '')),
          'fuel': fuel,
          'notes': notes.text.trim(),
        }),
        'État des lieux enregistré',
      );
    }
    km.dispose();
    notes.dispose();
  }

  Future<void> _showDealerContact() async {
    final r = _r!;
    setState(() => _busy = true);
    try {
      final c = await VehiclesService.dealerContact(r.vehicleId);
      if (mounted) setState(() => _dealerContact = c);
    } catch (e) {
      if (mounted) showError(context, VehiclesService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  // ------------------------------------------------------------------ vue

  @override
  Widget build(BuildContext context) {
    final r = _r;
    return Scaffold(
      appBar: AppBar(title: Text(r?.reference ?? 'Demande')),
      body: _loading
          ? const Loading()
          : r == null
              ? const EmptyState(icon: Icons.search_off, title: 'Demande introuvable')
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Row(children: [
                      Expanded(
                        child: Text(r.vehicleTitle,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                      ),
                      StatusPill(
                        label: kRequestStatus[r.status] ?? r.status,
                        color: StatusPill.forStatus(r.status),
                      ),
                    ]),
                    TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => VehiclePage(vehicleId: r.vehicleId)),
                      ),
                      child: const Text('Voir le véhicule'),
                    ),
                    const SizedBox(height: 4),
                    _summary(r),
                    const SizedBox(height: 16),
                    if (_busy) const LinearProgressIndicator(),
                    ..._actions(r),
                    if (r.isRental) ...[
                      const SizedBox(height: 20),
                      _documents(r),
                      const SizedBox(height: 16),
                      _inspections(r),
                    ],
                  ]),
                ),
    );
  }

  Widget _summary(VehicleRequest r) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SpecRow('Demande', r.isRental ? 'Location' : 'Achat'),
          if (_isDealer)
            SpecRow('Client', '${r.client?['full_name'] ?? r.client?['username'] ?? '—'}'),
          if (_isDealer && r.phone != null) SpecRow('Téléphone du client', r.phone!),
          if (r.isRental) ...[
            SpecRow('Dates', '${formatDay(r.start)} → ${formatDay(r.end)} (${r.days} j)'),
            SpecRow('Formule', r.withDriver ? 'Avec chauffeur' : 'Sans chauffeur'),
            if (r.pickup != null) SpecRow('Prise en charge', r.pickup!),
            SpecRow('Estimation', Fmt.money(r.total, r.currency)),
            if ((r.deposit ?? 0) > 0) SpecRow('Caution', Fmt.money(r.deposit, r.currency)),
            if (r.extensionStatus != null)
              SpecRow('Prolongation',
                  '${r.extensionDays} j — ${kRequestStatus[r.extensionStatus] ?? r.extensionStatus}'),
            if ((r.lateHours ?? 0) > 0)
              SpecRow('Retard',
                  '${r.lateHours} h${r.lateFee != null ? ' · environ ${Fmt.money(r.lateFee, r.currency)}' : ''}'),
          ] else if (r.offer != null)
            SpecRow('Offre', Fmt.money(r.offer, r.currency)),
          if (r.message != null && r.message!.isNotEmpty) SpecRow('Message', r.message!),
          if (r.dealerNote != null && r.dealerNote!.isNotEmpty)
            SpecRow('Réponse de l\'annonceur', r.dealerNote!),
          const SizedBox(height: 6),
          const Text('Le paiement se règle directement entre vous ; l\'application n\'encaisse rien.',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
      ),
    );
  }

  List<Widget> _actions(VehicleRequest r) {
    final b = <Widget>[];
    void add(Widget w) {
      b
        ..add(w)
        ..add(const SizedBox(height: 8));
    }

    if (_isDealer) {
      if (r.phone != null && r.status != 'refusee' && r.status != 'annulee') {
        add(Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => callNumber(context, r.phone!),
              icon: const Icon(Icons.call),
              label: const Text('Appeler le client'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => callNumber(context, r.phone!, whatsapp: true),
              icon: const Icon(Icons.chat_outlined),
              label: const Text('WhatsApp'),
            ),
          ),
        ]));
      }
      if (r.status == 'en_attente') {
        add(Row(children: [
          Expanded(
            child: FilledButton(
              onPressed: _busy ? null : () => _respond(true),
              child: const Text('Accepter'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () => _respond(false),
              style: OutlinedButton.styleFrom(foregroundColor: AppTheme.danger),
              child: const Text('Refuser'),
            ),
          ),
        ]));
      }
      if (r.isRental && r.status == 'acceptee') {
        add(FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _progress('en_cours', 'Le client a-t-il récupéré le véhicule ?',
                  'Location commencée'),
          icon: const Icon(Icons.key),
          label: const Text('Véhicule remis au client'),
        ));
      }
      if (r.isRental && r.status == 'en_cours') {
        add(FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _progress('terminee', 'Le véhicule a-t-il été rendu ?', 'Location terminée'),
          icon: const Icon(Icons.assignment_turned_in_outlined),
          label: const Text('Véhicule rendu'),
        ));
      }
      if (!r.isRental && r.status == 'acceptee') {
        add(FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _progress('terminee',
                  'La vente est-elle conclue ? Le véhicule sera marqué comme vendu.', 'Vente conclue'),
          icon: const Icon(Icons.handshake_outlined),
          label: const Text('Vente conclue'),
        ));
      }
      if (r.extensionStatus == 'en_attente') {
        add(Card(
          color: const Color(0xFFFFF8EC),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Le client demande ${r.extensionDays} jour(s) de plus.',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => VehiclesService.answerExtension(r.id, true),
                            'Prolongation acceptée'),
                    child: const Text('Accepter'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => VehiclesService.answerExtension(r.id, false),
                            'Prolongation refusée'),
                    child: const Text('Refuser'),
                  ),
                ),
              ]),
            ]),
          ),
        ));
      }
    } else {
      if (r.status == 'acceptee' || r.status == 'en_cours') {
        final c = _dealerContact;
        if (c == null) {
          add(FilledButton.icon(
            onPressed: _busy ? null : _showDealerContact,
            icon: const Icon(Icons.phone_outlined),
            label: const Text('Contacter l\'annonceur'),
          ));
        } else {
          final phone = c['phone'] as String?;
          add(Card(
            child: ListTile(
              title: Text('${c['business_name'] ?? 'Annonceur'}'),
              subtitle: Text([phone, c['address']].whereType<String>().join('\n')),
              trailing: phone == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.call, color: AppTheme.primary),
                      onPressed: () => callNumber(context, phone),
                    ),
            ),
          ));
        }
      }
      final canCancel = r.status == 'en_attente' ||
          (r.status == 'acceptee' &&
              (!r.isRental || (r.start != null && r.start!.isAfter(DateTime.now()))));
      if (r.isRental &&
          (r.status == 'acceptee' || r.status == 'en_cours') &&
          r.extensionStatus != 'en_attente') {
        add(OutlinedButton.icon(
          onPressed: _busy ? null : _askExtension,
          icon: const Icon(Icons.more_time),
          label: const Text('Demander une prolongation'),
        ));
      }
      if (canCancel) {
        add(TextButton(
          onPressed: _busy ? null : _cancel,
          style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
          child: const Text('Annuler la demande'),
        ));
      }
    }
    return b;
  }

  Widget _documents(VehicleRequest r) {
    final canAdd = !_isDealer && ['en_attente', 'acceptee', 'en_cours'].contains(r.status);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Pièces du locataire',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      if (r.documents.isEmpty)
        Text(
          _isDealer
              ? 'Le client n\'a pas encore ajouté de pièce.'
              : 'Ajoute ton permis et ta pièce d\'identité : l\'annonceur les demandera.',
          style: const TextStyle(fontSize: 13, color: Colors.black54),
        )
      else
        for (final d in r.documents)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: const Icon(Icons.description_outlined),
            title: Text(d['type'] == 'permis' ? 'Permis de conduire' : 'Pièce d\'identité'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => _openDocument('${d['path']}'),
          ),
      if (canAdd)
        TextButton.icon(
          onPressed: _busy ? null : _addDocument,
          icon: const Icon(Icons.upload_file),
          label: const Text('Ajouter une pièce'),
        ),
    ]);
  }

  Widget _inspections(VehicleRequest r) {
    final canWrite = ['acceptee', 'en_cours', 'terminee'].contains(r.status);
    final me = _isDealer ? 'dealer' : 'client';

    Widget phase(String label, String key, Map<String, dynamic>? data) {
      final mine = data?[me];
      final other = data?[_isDealer ? 'client' : 'dealer'];
      String fmt(dynamic e) {
        if (e is! Map) return '—';
        return [
          if (e['km'] != null) '${e['km']} km',
          if (e['fuel'] != null) 'carburant ${e['fuel']}',
          if ((e['notes'] as String?)?.isNotEmpty == true) '${e['notes']}',
        ].join(' · ');
      }

      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Toi : ${fmt(mine)}', style: const TextStyle(fontSize: 13)),
            Text('${_isDealer ? 'Client' : 'Annonceur'} : ${fmt(other)}',
                style: const TextStyle(fontSize: 13)),
            if (canWrite)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : () => _inspection(key),
                  child: Text(mine == null ? 'Remplir' : 'Modifier'),
                ),
              ),
          ]),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('État des lieux', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      const Text(
        'Chacun note sa version : en cas de désaccord, les deux restent visibles.',
        style: TextStyle(fontSize: 12, color: Colors.black54),
      ),
      phase('Départ', 'depart', r.checkout),
      phase('Retour', 'retour', r.checkin),
    ]);
  }
}
