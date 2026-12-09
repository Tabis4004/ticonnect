import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/emplois_service.dart';
import '../../services/session.dart';
import '../../widgets/common.dart';
import 'candidate_page.dart';
import 'emplois_space_page.dart';
import 'emplois_widgets.dart';
import 'job_offer_form_page.dart';
import 'job_offer_page.dart';

/// Accueil du module Emplois : les offres (pour les chercheurs d'emploi)
/// et les candidats (pour les employeurs). Consulter est gratuit.
class EmploisHomePage extends StatefulWidget {
  const EmploisHomePage({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<EmploisHomePage> createState() => _EmploisHomePageState();
}

class _EmploisHomePageState extends State<EmploisHomePage> with SingleTickerProviderStateMixin {
  late final TabController _tabs =
      TabController(length: 2, vsync: this, initialIndex: widget.initialTab);
  final _city = TextEditingController();
  final _search = TextEditingController();
  int? _trade;
  String? _contract;
  bool _allCountries = false;
  List<(TradeCategory, List<Trade>)> _groups = const [];

  bool _loading = true;
  String? _error;
  List<JobOffer> _offers = const [];
  List<Candidate> _candidates = const [];
  int _newApplications = 0;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging) _load();
    });
    emploiTrades().then((g) {
      if (mounted) setState(() => _groups = g);
    });
    _load();
    _loadBadge();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _city.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadBadge() async {
    try {
      final m = await EmploisService.mine();
      if (mounted) setState(() => _newApplications = m.newApplications);
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final country = context.read<AppSession>().profile?.countryCode;
    try {
      if (_tabs.index == 0) {
        _offers = await EmploisService.browseOffers(
          countryCode: _allCountries ? null : country,
          city: _city.text,
          tradeId: _trade,
          contract: _contract,
          query: _search.text,
        );
      } else {
        _candidates = await EmploisService.browseCandidates(
          countryCode: _allCountries ? null : country,
          city: _city.text,
          tradeId: _trade,
          contract: _contract,
          query: _search.text,
        );
      }
    } catch (e) {
      _error = EmploisService.error(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickTrade() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, scroll) => ListView(controller: scroll, children: [
          ListTile(
            leading: const Icon(Icons.all_inclusive),
            title: const Text('Tous les métiers'),
            onTap: () => Navigator.pop(ctx, -1),
          ),
          for (final (cat, trades) in _groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(cat.nameFr,
                  style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.w600)),
            ),
            for (final t in trades)
              ListTile(
                dense: true,
                title: Text(t.nameFr),
                trailing: _trade == t.id ? const Icon(Icons.check, color: kEmploisInk) : null,
                onTap: () => Navigator.pop(ctx, t.id),
              ),
          ],
        ]),
      ),
    );
    if (picked == null) return;
    setState(() => _trade = picked == -1 ? null : picked);
    _load();
  }

  String get _tradeLabel {
    if (_trade == null) return 'Métier';
    for (final (_, trades) in _groups) {
      for (final t in trades) {
        if (t.id == _trade) return t.nameFr;
      }
    }
    return 'Métier';
  }

  Widget _filters() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _load(),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  hintText: _tabs.index == 0 ? 'Cuisinière, serveur…' : 'Nounou, barman…',
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 120,
              child: TextField(
                controller: _city,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _load(),
                decoration: const InputDecoration(isDense: true, hintText: 'Ville'),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            height: 38,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              ActionChip(
                avatar: const Icon(Icons.badge_outlined, size: 18),
                label: Text(_tradeLabel),
                onPressed: _pickTrade,
              ),
              const SizedBox(width: 6),
              for (final e in kContractTypes.entries) ...[
                ChoiceChip(
                  label: Text(e.value),
                  selected: _contract == e.key,
                  onSelected: (on) {
                    setState(() => _contract = on ? e.key : null);
                    _load();
                  },
                ),
                const SizedBox(width: 6),
              ],
              FilterChip(
                label: const Text('Tous pays'),
                selected: _allCountries,
                onSelected: (on) {
                  setState(() => _allCountries = on);
                  _load();
                },
              ),
            ]),
          ),
        ]),
      );

  Widget _body() {
    if (_loading) return const Loading();
    if (_error != null) {
      return EmptyState(
        icon: Icons.cloud_off,
        title: 'Chargement impossible',
        subtitle: _error,
        action: OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
      );
    }
    if (_tabs.index == 0) {
      if (_offers.isEmpty) {
        return const EmptyState(
          icon: Icons.work_outline,
          title: 'Aucune offre pour ces critères',
          subtitle: 'Crée ton profil candidat : tu seras prévenu dès qu\'une offre correspond.',
        );
      }
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 90), children: [
          for (final o in _offers)
            JobOfferCard(
              offer: o,
              onTap: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => JobOfferPage(offerId: o.id))),
            ),
        ]),
      );
    }
    if (_candidates.isEmpty) {
      return const EmptyState(
        icon: Icons.person_search_outlined,
        title: 'Aucun candidat pour ces critères',
        subtitle: 'Publie une offre : les candidats du métier sont prévenus.',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 90), children: [
        for (final c in _candidates)
          CandidateCard(
            candidate: c,
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => CandidatePage(profileId: c.profileId))),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Emplois'),
        actions: [
          IconButton(
            tooltip: 'Mon espace Emplois',
            icon: Badge(
              isLabelVisible: _newApplications > 0,
              label: Text('$_newApplications'),
              child: const Icon(Icons.badge_outlined),
            ),
            onPressed: () async {
              await Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const EmploisSpacePage()));
              _loadBadge();
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [Tab(text: 'Offres d\'emploi'), Tab(text: 'Candidats')],
        ),
      ),
      body: Column(children: [
        _filters(),
        Expanded(child: _body()),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kEmploisInk,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Publier une offre'),
        onPressed: () async {
          final changed = await Navigator.push<bool>(
              context, MaterialPageRoute(builder: (_) => const JobOfferFormPage()));
          if (changed == true) _load();
        },
      ),
    );
  }
}
