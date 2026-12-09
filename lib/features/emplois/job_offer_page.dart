import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/supabase.dart';
import '../../services/emplois_service.dart';
import '../../widgets/common.dart';
import '../vehicles/vehicle_widgets.dart' show askText;
import 'candidate_form_page.dart';
import 'emplois_widgets.dart';
import 'job_offer_form_page.dart';
import 'offer_applications_page.dart';

/// Détail d'une offre d'emploi. Le candidat postule (gratuit) ;
/// l'employeur gère son offre.
class JobOfferPage extends StatefulWidget {
  const JobOfferPage({super.key, required this.offerId});
  final String offerId;

  @override
  State<JobOfferPage> createState() => _JobOfferPageState();
}

class _JobOfferPageState extends State<JobOfferPage> {
  JobOffer? _offer;
  bool _loading = true;
  bool _busy = false;
  String? _myStatus;

  @override
  void initState() {
    super.initState();
    _load();
    EmploisService.registerView(widget.offerId);
  }

  Future<void> _load() async {
    try {
      _offer = await EmploisService.offer(widget.offerId);
      if (_offer != null && _offer!.employerId != uid) {
        final row = await db
            .from('employment_applications')
            .select('status')
            .eq('offer_id', widget.offerId)
            .eq('candidate_id', uid ?? '')
            .maybeSingle();
        _myStatus = row?['status'] as String?;
      }
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _apply() async {
    final mine = await EmploisService.mine().catchError((_) => MyEmployment({}));
    if (!mounted) return;
    if (mine.candidate == null) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ton profil candidat'),
          content: const Text(
              'Pour postuler, crée ton profil candidat (gratuit) : métiers, expérience, '
              'disponibilité. Il sert pour toutes tes candidatures.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Plus tard')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Créer')),
          ],
        ),
      );
      if (go != true || !mounted) return;
      final saved = await Navigator.push<bool>(
          context, MaterialPageRoute(builder: (_) => const CandidateFormPage()));
      if (saved != true || !mounted) return;
    }
    final message = await askText(context,
        title: 'Ton message à l\'employeur',
        hint: 'Présente-toi en deux phrases (facultatif)',
        ok: 'Postuler');
    if (message == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await EmploisService.apply(widget.offerId, message: message.isEmpty ? null : message);
      if (mounted) showOk(context, 'Candidature envoyée. Tu seras prévenu de la réponse.');
      _myStatus = 'envoyee';
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _row(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: kEmploisInk),
          const SizedBox(width: 10),
          SizedBox(width: 110, child: Text(label, style: const TextStyle(color: Colors.black54))),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w500))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final o = _offer;
    if (_loading) return const Scaffold(body: Loading());
    if (o == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.work_off_outlined, title: 'Offre indisponible'),
      );
    }
    final own = o.employerId == uid;
    return Scaffold(
      appBar: AppBar(title: const Text('Offre d\'emploi')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 100), children: [
        Text(o.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(o.employerName ?? (o.isPro ? 'Entreprise' : 'Particulier'),
            style: const TextStyle(color: Colors.black54)),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 4, children: [
          if (own) EmploiPill(kOfferStatus[o.status] ?? o.status, color: offerStatusColor(o.status)),
          if (o.tradeName != null) EmploiPill(o.tradeName!),
          EmploiPill(kContractTypes[o.contractType] ?? o.contractType),
          if (o.housed) const EmploiPill('Logé', icon: Icons.bed_outlined),
          if (o.fed) const EmploiPill('Nourri', icon: Icons.restaurant_outlined),
        ]),
        if (own && o.status == 'suspendue' && (o.adminNotes ?? '').isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Motif : ${o.adminNotes}', style: const TextStyle(color: Colors.redAccent)),
        ],
        const Divider(height: 28),
        _row(Icons.payments_outlined, 'Salaire', salaryLine(o)),
        _row(Icons.place_outlined, 'Lieu', placeLine(o.city, o.neighborhood)),
        if ((o.schedule ?? '').isNotEmpty) _row(Icons.schedule, 'Horaires', o.schedule!),
        if (o.startDate != null) _row(Icons.event_outlined, 'Début', dayLabel(o.startDate)),
        if (o.positions > 1) _row(Icons.groups_outlined, 'Postes', '${o.positions}'),
        if (o.publishedAt != null) _row(Icons.history, 'Publiée', Fmt.ago(o.publishedAt)),
        if ((o.description ?? '').isNotEmpty) ...[
          const Divider(height: 28),
          const Text('Description', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 6),
          Text(o.description!, style: const TextStyle(height: 1.4)),
        ],
        const SizedBox(height: 18),
        const Text(
          'Ticonnect met en relation : ne paie jamais de frais à un employeur pour obtenir un poste.',
          style: TextStyle(fontSize: 12, color: Colors.black45),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: own
              ? Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Modifier'),
                      onPressed: () async {
                        final changed = await Navigator.push<bool>(context,
                            MaterialPageRoute(builder: (_) => JobOfferFormPage(offer: o)));
                        if (changed == true) _load();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.people_outline),
                      label: Text('Candidats (${o.applications})'),
                      onPressed: () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => OfferApplicationsPage(offer: o))),
                    ),
                  ),
                ])
              : FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: kEmploisInk),
                  icon: Icon(_myStatus == null ? Icons.send_outlined : Icons.check),
                  label: Text(_myStatus == null
                      ? 'Postuler gratuitement'
                      : 'Candidature ${kApplicationStatus[_myStatus]?.toLowerCase() ?? ''}'),
                  onPressed: (_busy || _myStatus != null || o.status != 'publiee') ? null : _apply,
                ),
        ),
      ),
    );
  }
}
