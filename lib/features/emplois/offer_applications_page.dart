import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../services/emplois_service.dart';
import '../../widgets/common.dart';
import '../vehicles/vehicle_widgets.dart' show askText;
import 'candidate_page.dart';
import 'emplois_widgets.dart';

/// Les candidatures reçues pour une offre. Le candidat qui postule a
/// accepté d'être contacté : son numéro est visible sans pass.
class OfferApplicationsPage extends StatefulWidget {
  const OfferApplicationsPage({super.key, required this.offer});
  final JobOffer offer;

  @override
  State<OfferApplicationsPage> createState() => _OfferApplicationsPageState();
}

class _OfferApplicationsPageState extends State<OfferApplicationsPage> {
  List<JobApplication> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _items = await EmploisService.offerApplications(widget.offer.id);
      _error = null;
    } catch (e) {
      _error = EmploisService.error(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _answer(JobApplication a, String status) async {
    String? note;
    if (status == 'refusee') {
      note = await askText(context,
          title: 'Ne pas retenir', hint: 'Un mot pour le candidat (facultatif)', ok: 'Confirmer');
      if (note == null) return;
    }
    try {
      await EmploisService.answer(a.id, status, note: (note ?? '').isEmpty ? null : note);
      if (mounted) {
        showOk(context,
            status == 'retenue' ? 'Candidat retenu : il voit maintenant ton numéro.' : 'Réponse envoyée.');
      }
      _load();
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.offer.title)),
      body: _loading
          ? const Loading()
          : _error != null
              ? EmptyState(icon: Icons.cloud_off, title: 'Chargement impossible', subtitle: _error)
              : _items.isEmpty
                  ? const EmptyState(
                      icon: Icons.inbox_outlined,
                      title: 'Pas encore de candidature',
                      subtitle: 'Les candidats du métier ont été prévenus. '
                          'Tu peux aussi chercher dans l\'onglet Candidats.',
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.all(12), children: [
                        for (final a in _items) _tile(a),
                      ]),
                    ),
    );
  }

  Widget _tile(JobApplication a) {
    final p = a.candidate;
    final cp = a.candidateProfile;
    final name = '${p?['full_name'] ?? 'Candidat'}';
    final avatar = p?['avatar_url'] as String?;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => CandidatePage(profileId: a.candidateId))),
            child: Row(children: [
              CircleAvatar(
                backgroundColor: kEmploisTint,
                backgroundImage: avatar != null ? NetworkImage(avatar) : null,
                child: avatar == null ? Text(name.isEmpty ? '?' : name[0].toUpperCase()) : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(
                    [
                      cp?['headline'],
                      if (cp?['years_experience'] != null) '${cp!['years_experience']} an(s)',
                      cp?['city'],
                    ].whereType<Object>().join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.black54, fontSize: 13),
                  ),
                ]),
              ),
              EmploiPill(kApplicationStatus[a.status] ?? a.status,
                  color: applicationStatusColor(a.status)),
            ]),
          ),
          if ((a.message ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('« ${a.message} »', style: const TextStyle(fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 4),
          Text(Fmt.ago(a.createdAt), style: const TextStyle(fontSize: 12, color: Colors.black45)),
          if (a.status == 'envoyee' || a.status == 'retenue') ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                icon: const Icon(Icons.call_outlined, size: 18),
                label: const Text('Contacter'),
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => CandidatePage(profileId: a.candidateId))),
              ),
              if (a.status == 'envoyee')
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: () => _answer(a, 'retenue'),
                  child: const Text('Retenir'),
                ),
              if (a.status == 'envoyee')
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: () => _answer(a, 'refusee'),
                  child: const Text('Ne pas retenir'),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}
