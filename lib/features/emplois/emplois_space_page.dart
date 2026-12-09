import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../services/emplois_service.dart';
import '../../widgets/common.dart';
import '../vehicles/vehicle_widgets.dart' show callNumber;
import 'candidate_form_page.dart';
import 'candidate_page.dart';
import 'emplois_widgets.dart';
import 'job_offer_form_page.dart';
import 'job_offer_page.dart';
import 'offer_applications_page.dart';

/// Mon espace Emplois : côté employeur (offres, pass) et côté candidat
/// (profil, candidatures).
class EmploisSpacePage extends StatefulWidget {
  const EmploisSpacePage({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<EmploisSpacePage> createState() => _EmploisSpacePageState();
}

class _EmploisSpacePageState extends State<EmploisSpacePage> {
  MyEmployment? _mine;
  List<JobOffer> _offers = const [];
  List<JobApplication> _applications = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        EmploisService.mine(),
        EmploisService.myOffers(),
        EmploisService.myApplications(),
      ]);
      _mine = results[0] as MyEmployment;
      _offers = results[1] as List<JobOffer>;
      _applications = results[2] as List<JobApplication>;
      _error = null;
    } catch (e) {
      _error = EmploisService.error(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    _load();
  }

  // ------------------------------------------------------------ employeur

  Widget _passCard() {
    final m = _mine;
    final active = m?.hasPass ?? false;
    return Card(
      color: active ? kEmploisTint : null,
      child: ListTile(
        leading: Icon(
          m?.isPro ?? false ? Icons.workspace_premium : Icons.key_outlined,
          color: kEmploisInk,
        ),
        title: Text(
          active
              ? '${m!.pass?['label'] ?? (m.isPro ? 'Recruteur Pro' : 'Pass recruteur')} actif'
              : 'Aucun pass recruteur',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(active
            ? 'Jusqu\'au ${dayLabel(m!.passUntil)}${m.isPro ? ' · offres gratuites' : ''}'
            : 'Pour contacter les candidats qui ne t\'ont pas écrit'),
        trailing: TextButton(
          onPressed: () async {
            final ok = await showRecruiterPlans(context);
            if (ok) _load();
          },
          child: Text(active ? 'Prolonger' : 'Voir'),
        ),
      ),
    );
  }

  Future<void> _offerMenu(JobOffer o) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.visibility_outlined),
            title: const Text('Voir l\'offre'),
            onTap: () => Navigator.pop(ctx, 'voir'),
          ),
          ListTile(
            leading: const Icon(Icons.people_outline),
            title: Text('Candidatures (${o.applications})'),
            onTap: () => Navigator.pop(ctx, 'candidats'),
          ),
          if (o.status != 'suspendue')
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(['en_attente_paiement', 'retiree', 'expiree'].contains(o.status)
                  ? 'Modifier et publier'
                  : 'Modifier'),
              onTap: () => Navigator.pop(ctx, 'modifier'),
            ),
          if (o.status == 'publiee') ...[
            ListTile(
              leading: const Icon(Icons.task_alt),
              title: const Text('Poste pourvu'),
              onTap: () => Navigator.pop(ctx, 'pourvue'),
            ),
            ListTile(
              leading: const Icon(Icons.pause_circle_outline),
              title: const Text('Retirer l\'offre'),
              onTap: () => Navigator.pop(ctx, 'retiree'),
            ),
          ],
          if (['en_attente_paiement', 'retiree', 'expiree'].contains(o.status))
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('Supprimer'),
              onTap: () => Navigator.pop(ctx, 'supprimer'),
            ),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    try {
      switch (action) {
        case 'voir':
          await _open(JobOfferPage(offerId: o.id));
        case 'candidats':
          await _open(OfferApplicationsPage(offer: o));
        case 'modifier':
          await _open(JobOfferFormPage(offer: o));
        case 'pourvue' || 'retiree':
          await EmploisService.setOfferStatus(o.id, action);
          if (mounted) showOk(context, action == 'pourvue' ? 'Bravo ! Offre close.' : 'Offre retirée.');
          _load();
        case 'supprimer':
          await EmploisService.deleteOffer(o.id);
          _load();
      }
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
  }

  Widget _employerTab() => RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
          _passCard(),
          const SizedBox(height: 8),
          if (_offers.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 30),
              child: EmptyState(
                icon: Icons.campaign_outlined,
                title: 'Aucune offre publiée',
                subtitle: 'Ta première offre est offerte. Les candidats du métier sont prévenus.',
              ),
            ),
          for (final o in _offers)
            JobOfferCard(offer: o, showStatus: true, onTap: () => _offerMenu(o)),
        ]),
      );

  // -------------------------------------------------------------- candidat

  Future<void> _applicationMenu(JobApplication a) async {
    final offer = a.offer;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.visibility_outlined),
            title: const Text('Voir l\'offre'),
            onTap: () => Navigator.pop(ctx, 'voir'),
          ),
          if (a.status == 'retenue')
            ListTile(
              leading: const Icon(Icons.call_outlined),
              title: const Text('Appeler l\'employeur'),
              onTap: () => Navigator.pop(ctx, 'appeler'),
            ),
          if (a.status == 'envoyee' || a.status == 'retenue')
            ListTile(
              leading: const Icon(Icons.undo),
              title: const Text('Retirer ma candidature'),
              onTap: () => Navigator.pop(ctx, 'retirer'),
            ),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    try {
      switch (action) {
        case 'voir':
          await _open(JobOfferPage(offerId: a.offerId));
        case 'appeler':
          final c = await EmploisService.employerContact(a.id);
          final phone = c['phone'] as String?;
          if (!mounted) return;
          if (phone == null) {
            showError(context, 'L\'employeur n\'a pas renseigné de numéro.');
          } else {
            await showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text('${c['name'] ?? offer?['employer_name'] ?? 'Employeur'}'),
                content: Text(phone, style: const TextStyle(fontSize: 20)),
                actions: [
                  TextButton(
                    onPressed: () => callNumber(ctx, (c['whatsapp'] as String?) ?? phone, whatsapp: true),
                    child: const Text('WhatsApp'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () => callNumber(ctx, phone),
                    child: const Text('Appeler'),
                  ),
                ],
              ),
            );
          }
        case 'retirer':
          await EmploisService.withdraw(a.id);
          _load();
      }
    } catch (e) {
      if (mounted) showError(context, EmploisService.error(e));
    }
  }

  Widget _candidateTab() {
    final cand = _mine?.candidate;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
        Card(
          color: cand == null ? kEmploisTint : null,
          child: ListTile(
            leading: const Icon(Icons.badge_outlined, color: kEmploisInk),
            title: Text(cand == null ? 'Crée ton profil candidat' : 'Mon profil candidat',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(cand == null
                ? 'Gratuit. Les employeurs te trouvent et tu reçois les offres de ton métier.'
                : '${cand.headline}${cand.isVisible ? '' : ' · masqué'}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(cand == null
                ? const CandidateFormPage()
                : CandidatePage(profileId: cand.profileId)),
          ),
        ),
        const SizedBox(height: 8),
        if (_applications.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 30),
            child: EmptyState(
              icon: Icons.send_outlined,
              title: 'Aucune candidature',
              subtitle: 'Parcours les offres et postule gratuitement.',
            ),
          ),
        for (final a in _applications)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              onTap: () => _applicationMenu(a),
              title: Text('${a.offer?['title'] ?? 'Offre'}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text([
                a.offer?['employer_name'],
                a.offer?['city'],
                Fmt.ago(a.createdAt),
                if (a.status == 'retenue') 'Touche pour appeler l\'employeur',
                if ((a.employerNote ?? '').isNotEmpty) '« ${a.employerNote} »',
              ].whereType<Object>().where((x) => '$x'.isNotEmpty).join(' · ')),
              trailing: EmploiPill(kApplicationStatus[a.status] ?? a.status,
                  color: applicationStatusColor(a.status)),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final newApps = _mine?.newApplications ?? 0;
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Mon espace Emplois'),
          bottom: TabBar(tabs: [
            Tab(text: newApps > 0 ? 'Je recrute ($newApps)' : 'Je recrute'),
            const Tab(text: 'Je cherche'),
          ]),
        ),
        body: _loading
            ? const Loading()
            : _error != null
                ? EmptyState(
                    icon: Icons.cloud_off,
                    title: 'Chargement impossible',
                    subtitle: _error,
                    action: OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                  )
                : TabBarView(children: [_employerTab(), _candidateTab()]),
      ),
    );
  }
}
