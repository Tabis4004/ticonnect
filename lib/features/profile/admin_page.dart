import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../services/settings_service.dart';
import '../../widgets/common.dart';
import '../emplois/admin_emplois_page.dart';
import '../vehicles/admin_vehicles_page.dart';
import 'admin_explorer_page.dart';
import 'admin_roles_page.dart';
import 'settings_page.dart';

/// Tableau de bord administrateur.
///
/// L'accès repose entièrement sur la base : la fonction `is_admin()` et les
/// politiques RLS `*_admin_all` donnent au compte inscrit dans la table
/// `admins` la lecture de toutes les lignes. Aucun contrôle côté application
/// ne peut donc être contourné — masquer ce bouton ne serait qu'un confort.
class AdminPage extends StatefulWidget {
  const AdminPage({super.key});
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  Map<String, int> _stats = {};
  List<Map<String, dynamic>> _reports = [];
  List<Map<String, dynamic>> _leaks = [];
  List<Map<String, dynamic>> _jobs = [];
  String? _role;
  bool _isSuper = false;
  bool _busyJobs = false;
  bool _loading = true;

  /// Part des conversations dont le premier échange contient déjà un
  /// numéro. C'est l'indicateur qui décide de tout : au-delà d'un certain
  /// seuil, une commission ne sera jamais collectable, et l'abonnement
  /// reste le seul modèle tenable.
  double? _leakRate;

  /// Réactivité mesurée sur la messagerie interne — et sur elle seule.
  ///
  /// Ce que ces chiffres ne voient pas : tout ce qui se passe sur WhatsApp,
  /// par appel ou par SMS. Un ouvrier peut répondre à tous ses clients en
  /// dix minutes hors de l'application et afficher 0 % ici. À lire en
  /// regard du taux de fuite, jamais isolément.
  Map<String, dynamic>? _response;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<int> _count(String table) async {
    try {
      final rows = await db.from(table).select('*').count();
      return rows.count;
    } catch (_) {
      return -1;
    }
  }

  Future<int> _countWhere(String table, String column, Object value) async {
    try {
      final rows = await db.from(table).select('*').eq(column, value).count();
      return rows.count;
    } catch (_) {
      return -1;
    }
  }

  // `_setPlacement` a été retiré : l'alignement des drapeaux `is_enabled`
  // se fait désormais en base, par le trigger `app_settings_sync_placements`.
  // Le tenir ici en Dart signifiait que l'écran de réglages générique et
  // l'éditeur SQL écrivaient la valeur sans allumer l'emplacement — c'est
  // exactement ce qui faisait qu'aucune annonce ne s'affichait côté ouvrier.

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _stats = {
        'Utilisateurs': await _count('profiles'),
        'Ouvriers': await _count('worker_profiles'),
        'Missions': await _count('job_requests'),
        'Candidatures': await _count('job_applications'),
        'Mises en relation': await _count('contact_unlocks'),
        'Avis': await _count('reviews'),
        'Abonnements actifs': await _countWhere('subscriptions', 'status', 'active'),
      };

      final messages = await _count('messages');
      final leaking = await _countWhere('messages', 'contains_contact', true);
      _leakRate = messages > 0 ? leaking / messages : null;

      await SettingsService.load();

      // Agrégat de réactivité. Ne porte que sur la messagerie interne.
      final workers = List<Map<String, dynamic>>.from(await db
          .from('worker_profiles')
          .select('response_rate, response_median_minutes, response_sample')
          .gt('response_sample', 0));

      if (workers.isNotEmpty) {
        final rates = [
          for (final w in workers) (w['response_rate'] as num?)?.toDouble() ?? 0
        ];
        final delays = [
          for (final w in workers)
            if (w['response_median_minutes'] != null)
              (w['response_median_minutes'] as num).toDouble()
        ]..sort();

        _response = {
          'ouvriers': workers.length,
          'taux': rates.reduce((a, b) => a + b) / rates.length,
          'delai': delays.isEmpty ? null : delays[delays.length ~/ 2],
          'echantillon': workers.fold<int>(
              0, (s, w) => s + ((w['response_sample'] as num?)?.toInt() ?? 0)),
        };
      } else {
        _response = null;
      }

      try {
        _role = await db.rpc('admin_role') as String?;
        _isSuper = _role == 'superadmin';
      } catch (_) {
        // Avant la migration `admin_roles`, `admin_role()` n'existe pas.
        _role = null;
        _isSuper = false;
      }

      try {
        _jobs = List<Map<String, dynamic>>.from(await db
            .from('job_requests')
            .select('id, title, city, status, created_at, '
                'client:profiles!job_requests_client_id_fkey(username, full_name)')
            .order('created_at', ascending: false)
            .limit(30));
      } catch (_) {
        _jobs = [];
      }

      _reports = List<Map<String, dynamic>>.from(await db
          .from('reports')
          .select('*, reported:profiles!reports_reported_profile_id_fkey(full_name)')
          .eq('status', 'open')
          .order('created_at', ascending: false)
          .limit(20));

      // Mesure de la fuite hors plateforme : messages contenant un numéro.
      _leaks = List<Map<String, dynamic>>.from(await db
          .from('messages')
          .select('id, body, created_at')
          .eq('contains_contact', true)
          .order('created_at', ascending: false)
          .limit(20));
    } catch (e) {
      if (mounted) showError(context, humanError(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Administration'),
        actions: [
          // Tous les réglages de la plateforme, générés depuis la base.
          // Onze d'entre eux n'étaient jusqu'ici modifiables que depuis
          // l'éditeur SQL de Supabase.
          if (_isSuper)
            IconButton(
              tooltip: 'Administrateurs',
              icon: const Icon(Icons.admin_panel_settings_outlined),
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AdminRolesPage()),
                );
                if (mounted) await _load();
              },
            ),
          IconButton(
            tooltip: 'Réglages',
            icon: const Icon(Icons.tune),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsPage()),
              );
              if (mounted) await _load();
            },
          ),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Loading()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                _explorerCard(),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.directions_car_outlined, color: AppTheme.primary),
                    title: const Text('Véhicules — modération'),
                    subtitle: const Text('Annonceurs et véhicules à valider, offres payées hors application'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminVehiclesPage()),
                      );
                      if (mounted) await _load();
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.badge_outlined, color: AppTheme.primary),
                    title: const Text('Emplois — modération'),
                    subtitle: const Text('Offres d\'emploi, suspension, tarifs attribués à la main'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AdminEmploisPage()),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: 2.1,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  children: [
                    for (final e in _stats.entries)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE6EAE7)),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${e.value < 0 ? "—" : e.value}',
                                style: const TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primary)),
                            Text(e.key,
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.black54)),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                _jobsCard(),
                const SizedBox(height: 24),
                _responseCard(),
                const SizedBox(height: 24),
                const Text('Signalements ouverts',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (_reports.isEmpty)
                  const Text('Aucun signalement en attente.',
                      style: TextStyle(color: Colors.black54))
                else
                  for (final r in _reports)
                    Card(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        title: Text(r['reason'] as String? ?? ''),
                        subtitle: Text(
                          '${(r['reported'] as Map?)?['full_name'] ?? "?"} · '
                          '${Fmt.ago(DateTime.tryParse(r['created_at'] as String? ?? ""))}',
                        ),
                      ),
                    ),
                const SizedBox(height: 24),
                const Text('Fuite hors plateforme',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text(
                  'Messages contenant un numéro de téléphone. Un taux élevé '
                  'signifie que les échanges quittent l\'application dès le '
                  'premier contact — et qu\'une commission ne serait jamais '
                  'collectable ici.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                if (_leakRate != null) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    Text(
                      '${(_leakRate! * 100).toStringAsFixed(1)} %',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: _leakRate! > 0.6
                            ? AppTheme.danger
                            : AppTheme.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _leakRate! > 0.6
                            ? 'Au-dessus de 60 % : rester sur l\'abonnement, '
                                'la commission serait déclarative.'
                            : 'Sous 60 % : une commission sur prestation '
                                'encaissée resterait envisageable plus tard.',
                        style: const TextStyle(fontSize: 11, color: Colors.black54),
                      ),
                    ),
                  ]),
                ],
                const SizedBox(height: 8),
                if (_leaks.isEmpty)
                  const Text('Aucun message détecté.',
                      style: TextStyle(color: Colors.black54))
                else
                  for (final m in _leaks)
                    Card(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        dense: true,
                        title: Text(m['body'] as String? ?? '',
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(Fmt.ago(
                            DateTime.tryParse(m['created_at'] as String? ?? ''))),
                      ),
                    ),
                const SizedBox(height: 24),
              ]),
            ),
    );
  }

  /// Réactivité des ouvriers, mesurée sur la messagerie interne.
  ///
  /// La réserve affichée en bas de la carte n'est pas une précaution de
  /// style : sans elle, ces chiffres se lisent comme une mesure de la
  /// qualité des ouvriers, alors qu'ils mesurent surtout combien d'échanges
  /// sont restés dans l'application.
  Widget _responseCard() {
    final r = _response;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE6EAE7)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Réactivité',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text(
          'Part des premiers messages clients auxquels l\'ouvrier a répondu, '
          'et délai médian de cette première réponse.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 12),
        if (r == null)
          const Text(
            'Pas encore de données. Une conversation compte à partir du '
            'moment où un client a écrit et où le délai de patience est '
            'écoulé.',
            style: TextStyle(fontSize: 12, color: Colors.black45),
          )
        else
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${(r['taux'] as double).toStringAsFixed(0)} %',
                    style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primary)),
                const Text('répondent',
                    style: TextStyle(fontSize: 11, color: Colors.black54)),
              ]),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_delay(r['delai'] as double?),
                    style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primary)),
                const Text('délai médian',
                    style: TextStyle(fontSize: 11, color: Colors.black54)),
              ]),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['ouvriers']}',
                    style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primary)),
                Text('ouvriers · ${r['echantillon']} conv.',
                    style: const TextStyle(fontSize: 11, color: Colors.black54)),
              ]),
            ),
          ]),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF6E5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'Mesuré sur la messagerie interne uniquement. Les échanges partis '
            'sur WhatsApp, en appel ou par SMS sont invisibles : un ouvrier '
            'très réactif hors de l\'application apparaîtra ici comme muet. '
            'À lire en regard du taux de fuite ci-dessous.',
            style: TextStyle(fontSize: 11, color: Colors.black87),
          ),
        ),
      ]),
    );
  }

  static String _delay(double? minutes) {
    if (minutes == null) return '—';
    if (minutes < 60) return '${minutes.round()} min';
    if (minutes < 60 * 24) return '${(minutes / 60).round()} h';
    return '${(minutes / 1440).round()} j';
  }

  /// Bascule du placement publicitaire côté client.
  ///
  /// Le débat « avant ou après la saisie du besoin » ne se tranche pas en
  /// réunion : il se tranche sur le taux d'abandon du formulaire. D'où ce
  /// bouton, plutôt qu'une valeur figée dans le code.
  Future<void> _createJob() async {
    setState(() => _busyJobs = true);
    try {
      await db.rpc('admin_create_job', params: {
        'p_title': 'Demande de test ${DateTime.now().toString().substring(11, 16)}',
      });
      if (mounted) showOk(context, 'Demande créée.');
      await _load();
    } catch (e) {
      if (mounted) showError(context, humanError(e));
    }
    if (mounted) setState(() => _busyJobs = false);
  }

  Future<void> _deleteJob(String id, String titre) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer cette demande ?'),
        content: Text('« $titre » et ses candidatures seront effacées.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _busyJobs = true);
    try {
      await db.rpc('admin_delete_job', params: {'p_job_id': id});
      if (mounted) showOk(context, 'Demande supprimée.');
      await _load();
    } catch (e) {
      if (mounted) showError(context, humanError(e));
    }
    if (mounted) setState(() => _busyJobs = false);
  }

  /// Purge totale.
  ///
  /// La confirmation par saisie n'est pas de la cérémonie : la suppression
  /// cascade sur les candidatures et les conversations, et rien ne permet
  /// de revenir en arrière. Un simple bouton « Oui » se clique par
  /// réflexe, taper un mot demande d'y penser.
  Future<void> _purgeJobs() async {
    final saisie = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Vider toutes les demandes ?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
            'Irréversible. Les candidatures et les conversations liées '
            'disparaissent aussi.\n\nTape VIDER pour confirmer.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: saisie,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'VIDER'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(c, saisie.text.trim() == 'VIDER'),
            child: const Text('Tout vider'),
          ),
        ],
      ),
    );
    saisie.dispose();
    if (ok != true) return;

    setState(() => _busyJobs = true);
    try {
      final n = await db.rpc('admin_purge_jobs', params: {'p_confirm': 'VIDER'});
      if (mounted) showOk(context, '$n demande(s) supprimée(s).');
      await _load();
    } catch (e) {
      if (mounted) showError(context, humanError(e));
    }
    if (mounted) setState(() => _busyJobs = false);
  }

  /// Gestion des demandes.
  ///
  /// Un compte au rôle ouvrier ne voit ni l'onglet « Demandes » ni le
  /// bouton de publication — c'est le parcours client. Tester le fil des
  /// missions imposait donc de jongler entre deux comptes. Cette section
  /// permet de fabriquer une demande sans changer d'identité.
  /// Accès aux données, en lecture.
  ///
  /// Les politiques ouvertes en base ne servaient à rien sans écran pour
  /// les exploiter : l'administrateur restait aveugle depuis
  /// l'application, alors que la base lui montrait déjà tout.
  Widget _explorerCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE6EAE7)),
      ),
      child: Column(children: [
        ListTile(
          leading: const Icon(Icons.groups_outlined, color: AppTheme.primary),
          title: const Text('Comptes',
              style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text(
            'Clients et ouvriers : rôle, ville, téléphone, note, annuaire.',
            style: TextStyle(fontSize: 12),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const AdminUsersPage())),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.forum_outlined, color: AppTheme.primary),
          title: const Text('Conversations',
              style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text(
            'Archive complète des échanges. Les messages contenant un '
            'numéro sont surlignés.',
            style: TextStyle(fontSize: 12),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(
                  builder: (_) => const AdminConversationsPage())),
        ),
      ]),
    );
  }

  Widget _jobsCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE6EAE7)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Text('Demandes',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          if (_busyJobs)
            const SizedBox(
                width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
          else
            TextButton.icon(
              onPressed: _createJob,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Ajouter'),
            ),
        ]),
        const Text(
          'Créer une demande de test sans passer par un compte client.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 8),
        if (_jobs.isEmpty)
          const Text('Aucune demande.',
              style: TextStyle(fontSize: 12, color: Colors.black54))
        else
          for (final j in _jobs)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${j['title']}',
                  style: const TextStyle(fontSize: 13),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${j['city']} · ${j['status']} · '
                '${(j['client'] as Map?)?['username'] ?? "?"} · '
                '${Fmt.ago(DateTime.tryParse(j['created_at'] as String? ?? ""))}',
                style: const TextStyle(fontSize: 11),
              ),
              trailing: IconButton(
                icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
                onPressed: _busyJobs
                    ? null
                    : () => _deleteJob('${j['id']}', '${j['title']}'),
              ),
            ),
        // Réservé au superadministrateur, et masqué aux autres plutôt que
        // grisé : un bouton visible mais inopérant invite à insister.
        if (_isSuper) ...[
          const Divider(height: 20),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _busyJobs ? null : _purgeJobs,
              icon: Icon(Icons.delete_sweep_outlined,
                  size: 18, color: Colors.red.shade700),
              label: Text('Vider toutes les demandes',
                  style: TextStyle(color: Colors.red.shade700)),
            ),
          ),
        ],
      ]),
    );
  }
}
