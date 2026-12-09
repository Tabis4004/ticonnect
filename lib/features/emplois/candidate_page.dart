import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/supabase.dart';
import '../../services/emplois_service.dart';
import '../../widgets/common.dart';
import '../vehicles/vehicle_widgets.dart' show callNumber;
import 'candidate_form_page.dart';
import 'emplois_widgets.dart';

/// Profil d'un candidat. Le numéro s'obtient avec un pass recruteur, un
/// abonnement Recruteur Pro, ou si le candidat a postulé à une offre.
class CandidatePage extends StatefulWidget {
  const CandidatePage({super.key, required this.profileId});
  final String profileId;

  @override
  State<CandidatePage> createState() => _CandidatePageState();
}

class _CandidatePageState extends State<CandidatePage> {
  Candidate? _c;
  bool _loading = true;
  bool _busy = false;
  Map<String, dynamic>? _contact;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _c = await EmploisService.candidate(widget.profileId);
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _reveal() async {
    setState(() => _busy = true);
    try {
      _contact = await EmploisService.candidateContact(widget.profileId);
    } catch (e) {
      final msg = '$e';
      if (msg.contains('PASS_REQUIRED') && mounted) {
        setState(() => _busy = false);
        final bought = await showRecruiterPlans(context);
        if (bought && mounted) return _reveal();
        return;
      }
      if (mounted) showError(context, EmploisService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _row(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: kEmploisInk),
          const SizedBox(width: 10),
          SizedBox(width: 120, child: Text(label, style: const TextStyle(color: Colors.black54))),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w500))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Loading());
    final c = _c;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.person_off_outlined, title: 'Profil indisponible'),
      );
    }
    final own = c.profileId == uid;
    final contact = _contact;
    final phone = contact?['phone'] as String?;
    final whatsapp = (contact?['whatsapp'] as String?) ?? phone;
    return Scaffold(
      appBar: AppBar(title: const Text('Candidat')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 20, 16, 100), children: [
        Center(
          child: CircleAvatar(
            radius: 44,
            backgroundColor: kEmploisTint,
            backgroundImage: c.avatarUrl != null ? NetworkImage(c.avatarUrl!) : null,
            child: c.avatarUrl == null
                ? Text(c.firstName.isEmpty ? '?' : c.firstName[0].toUpperCase(),
                    style: const TextStyle(fontSize: 30, color: kEmploisInk, fontWeight: FontWeight.bold))
                : null,
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(contact?['full_name'] as String? ?? c.firstName,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        ),
        if (c.headline.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(c.headline, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black87)),
          ),
        const SizedBox(height: 12),
        Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 4, children: [
          for (final t in c.tradeNames) EmploiPill(t),
        ]),
        const Divider(height: 30),
        if (c.years != null) _row(Icons.workspace_premium_outlined, 'Expérience', '${c.years} an(s)'),
        _row(Icons.assignment_outlined, 'Contrats',
            c.contractTypes.map((x) => kContractTypes[x] ?? x).join(', ')),
        _row(Icons.bed_outlined, 'Logé', c.housedOk ? 'Accepte' : 'Non'),
        if (c.salaryExpected != null)
          _row(Icons.payments_outlined, 'Salaire souhaité', '${Fmt.money(c.salaryExpected, c.currency)} / mois'),
        _row(Icons.place_outlined, 'Lieu', placeLine(c.city, c.neighborhood)),
        _row(Icons.event_available_outlined, 'Disponible',
            c.availableFrom == null || c.availableFrom!.isBefore(DateTime.now())
                ? 'Tout de suite'
                : 'À partir du ${dayLabel(c.availableFrom)}'),
        if ((c.bio ?? '').isNotEmpty) ...[
          const Divider(height: 30),
          const Text('Parcours', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 6),
          Text(c.bio!, style: const TextStyle(height: 1.4)),
        ],
        const SizedBox(height: 18),
        const Text(
          'Conseil : vérifie les références et rencontre le candidat avant tout engagement.',
          style: TextStyle(fontSize: 12, color: Colors.black45),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: own
              ? OutlinedButton.icon(
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Modifier mon profil'),
                  onPressed: () async {
                    final saved = await Navigator.push<bool>(context,
                        MaterialPageRoute(builder: (_) => CandidateFormPage(candidate: c)));
                    if (saved == true) _load();
                  },
                )
              : phone == null
                  ? FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: kEmploisInk),
                      icon: const Icon(Icons.call_outlined),
                      label: const Text('Contacter'),
                      onPressed: _busy ? null : _reveal,
                    )
                  : Row(children: [
                      Expanded(
                        child: FilledButton.icon(
                          icon: const Icon(Icons.call),
                          label: Text(phone),
                          onPressed: () => callNumber(context, phone),
                        ),
                      ),
                      if (whatsapp != null) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.chat_outlined),
                            label: const Text('WhatsApp'),
                            onPressed: () => callNumber(context, whatsapp, whatsapp: true),
                          ),
                        ),
                      ],
                    ]),
        ),
      ),
    );
  }
}
