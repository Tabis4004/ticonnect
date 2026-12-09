import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/emplois_service.dart';
import '../../services/realty_service.dart';
import '../../services/settings_service.dart';
import '../../services/vehicles_service.dart';
import '../../widgets/brand_mark.dart';
import '../../widgets/language_button.dart';
import '../../widgets/play_store_badge.dart';
import 'auth_pages.dart';

/// Page d'accueil des visiteurs non connectés.
///
/// Avant elle, la première chose qu'on voyait était un formulaire de
/// connexion : rien ne disait à un visiteur ce que l'application fait pour
/// lui. Ici, chaque profil (client, ouvrier, annonceur immobilier ou
/// automobile, locataire de voiture) trouve sa carte, avec une photo, ce
/// qu'il peut faire et un bouton qui l'inscrit dans le bon rôle.
///
/// Les photos sont servies par Unsplash (licence Unsplash, usage libre),
/// en lien direct comme le demande leur API : rien n'alourdit l'APK.
/// Hors connexion, chaque image laisse place à un dégradé de couleur.
class LandingPage extends StatefulWidget {
  const LandingPage({super.key});

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  /// Les cartes Immobilier et Véhicules ne s'affichent que si le module est
  /// actif (Réglages) : on ne promet pas ce que l'application ne montre pas.
  @override
  void initState() {
    super.initState();
    if (!SettingsService.isLoaded) {
      SettingsService.load().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  static String _photo(String id, {int w = 1200}) =>
      'https://images.unsplash.com/$id?auto=format&fit=crop&q=70&w=$w';

  // Photos : Lagos (Nigeria), Ouganda, Lagos, Dar es Salaam (Tanzanie).
  // Bannière du haut : ouvrier, maison, voiture — embarquée dans l'application
  // pour s'afficher tout de suite, sans attendre le réseau.
  static const _hero = 'assets/images/landing_hero.jpg';
  static final _worker = _photo('photo-1765808376624-aba74b96859f');
  static final _client = _photo('photo-1612945533817-805cc7c32720');
  static final _realty = _photo('photo-1581369491365-dd0a4eb8b74d');
  static final _cars = _photo('photo-1554146347-dc1eb254a96d');
  static final _rental = _photo('photo-1585811519892-efb394a07594');
  static final _dealer = _photo('photo-1701518367658-fe45bf7dfe32');
  // Emplois : photo Pexels (licence Pexels, usage libre), cuisinier en restaurant.
  // Bannière employeurs : photo Pexels (licence Pexels), caissière en restaurant.
  static const _employer =
      'https://images.pexels.com/photos/5049504/pexels-photo-5049504.jpeg?auto=compress&cs=tinysrgb&w=1200';
  static const _emplois =
      'https://images.pexels.com/photos/28074289/pexels-photo-28074289.jpeg?auto=compress&cs=tinysrgb&w=1200';

  void _signUp(BuildContext context, {String role = 'client'}) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => SignUpPage(initialRole: role)),
      );

  void _signIn(BuildContext context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SignInPage()),
      );

  @override
  Widget build(BuildContext context) {
    final realty = RealtyService.enabled;
    final vehicles = VehiclesService.enabled;
    final emplois = EmploisService.enabled;
    final profiles = <_Profile>[
      _Profile(
        photo: _client,
        tag: 'Particuliers',
        color: const Color(0xFF1F4E79),
        title: 'Tu cherches un ouvrier ?',
        text: 'Maçon, plombier, électricien, peintre, chauffeur… Trouve un ouvrier '
            'près de chez toi, compare les avis et appelle-le directement.',
        points: const [
          'Recherche par métier et par quartier',
          'Profils vérifiés, notes et avis',
          'Publie ta demande, les ouvriers te répondent',
        ],
        cta: 'Trouver un ouvrier',
        onTap: (c) => _signUp(c),
      ),
      _Profile(
        photo: _worker,
        tag: 'Ouvriers et artisans',
        color: AppTheme.primary,
        title: 'Tu es ouvrier ou artisan ?',
        text: 'Reçois les chantiers de ton métier dans ta ville, propose ton prix '
            'et construis ta réputation avec les avis de tes clients.',
        points: const [
          'Alertes des nouvelles missions',
          'Candidature gratuite, contact direct',
          'Aucune commission sur ton travail',
        ],
        cta: 'Je propose mes services',
        onTap: (c) => _signUp(c, role: 'worker'),
      ),
      // Côté candidats : les employeurs ont leur bannière plus bas.
      if (emplois)
      _Profile(
        photo: _emplois,
        tag: 'Jobs',
        color: const Color(0xFF7A2E4A),
        title: 'Tu cherches un emploi stable ?',
        text: 'Domestique, nounou, cuisinière, serveur, barman, réceptionniste, gardien : '
            'trouve un poste au mois chez une famille, dans un restaurant ou un hôtel, '
            'pas seulement des missions ponctuelles.',
        points: const [
          'Profil candidat et candidatures gratuits',
          'Alerte dès qu\'une offre de ton métier paraît',
          'Ton numéro reste caché jusqu\'à ce que tu sois retenu',
        ],
        cta: 'Trouver un emploi',
        onTap: (c) => _signUp(c),
      ),
      if (realty)
      _Profile(
        photo: _realty,
        tag: 'Immobilier',
        color: const Color(0xFF8C4A2F),
        title: 'Tu vends ou loues un bien ?',
        text: 'Terrain, maison, appartement, chambre, local commercial : publie ton '
            'annonce avec photos et touche les acheteurs sérieux.',
        points: const [
          'Annonces de vente et de location',
          'Référence foncière visible : confiance des acheteurs',
          'Photos protégées par filigrane',
        ],
        cta: 'Publier une annonce',
        onTap: (c) => _signUp(c),
      ),
      if (vehicles)
      _Profile(
        photo: _cars,
        tag: 'Automobile',
        color: const Color(0xFF1E5F66),
        title: 'Concessionnaire, loueur ou particulier ?',
        text: 'Mets tes véhicules en vitrine : voitures, 4x4, minibus, motos. Reçois '
            'les demandes d\'achat et de location directement sur ton téléphone.',
        points: const [
          'Tes premiers véhicules en ligne gratuitement',
          'Mise « à la une » pour vendre plus vite',
          'Aucune commission sur tes ventes',
        ],
        cta: 'Ouvrir mon espace annonceur',
        onTap: (c) => _signUp(c),
      ),
      if (vehicles)
      _Profile(
        photo: _rental,
        tag: 'Location de voiture',
        color: const Color(0xFF4B3E8C),
        title: 'Besoin d\'une voiture ?',
        text: 'Pour un voyage, un mariage ou le travail : loue une voiture avec ou sans '
            'chauffeur, ou trouve ta prochaine voiture à acheter.',
        points: const [
          'Dates, prix et caution affichés d\'avance',
          'Avec ou sans chauffeur',
          'État des lieux noté dans l\'application',
        ],
        cta: 'Voir les véhicules',
        onTap: (c) => _signUp(c),
      ),
    ];

    return Scaffold(
      backgroundColor: AppTheme.surface,
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(child: _heroSection(context)),
        SliverToBoxAdapter(child: _promise()),
        SliverToBoxAdapter(
          child: _Centered(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 36, 20, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Une application, ${_count(profiles.length)} façons de s\'en servir',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('Choisis ce qui te ressemble.',
                    style: TextStyle(fontSize: 15, color: Colors.black.withValues(alpha: 0.6))),
                const SizedBox(height: 20),
                LayoutBuilder(builder: (context, c) {
                  final wide = c.maxWidth > 760;
                  if (!wide) {
                    return Column(children: [
                      for (final p in profiles)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: _ProfileCard(profile: p),
                        ),
                    ]);
                  }
                  final w = (c.maxWidth - 20) / 2;
                  return Wrap(spacing: 20, runSpacing: 20, children: [
                    for (final p in profiles) SizedBox(width: w, child: _ProfileCard(profile: p)),
                  ]);
                }),
              ]),
            ),
          ),
        ),
        SliverToBoxAdapter(child: _howItWorks()),
        if (realty || vehicles) SliverToBoxAdapter(child: _dealerBanner(context)),
        if (emplois) SliverToBoxAdapter(child: _employerBanner(context)),
        SliverToBoxAdapter(child: _finalCta(context)),
        SliverToBoxAdapter(child: _footer()),
      ]),
    );
  }

  static String _count(int n) => switch (n) {
        2 => 'deux',
        3 => 'trois',
        4 => 'quatre',
        5 => 'cinq',
        6 => 'six',
        7 => 'sept',
        _ => '$n',
      };

  // ----------------------------------------------------------------- héros

  Widget _heroSection(BuildContext context) {
    return SizedBox(
      // Sur le web, le badge Google Play passe sous les boutons sur téléphone.
      height: kIsWeb ? 620 : 560,
      child: Stack(fit: StackFit.expand, children: [
        Image.asset(
          _hero,
          fit: BoxFit.cover,
          alignment: Alignment.center,
          errorBuilder: (_, __, ___) => const ColoredBox(color: AppTheme.primaryDark),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x99000000), Color(0x33000000), Color(0xE60E3D28)],
              stops: [0, 0.45, 1],
            ),
          ),
        ),
        SafeArea(
          child: _Centered(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 12, 28),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const BrandMark(size: 34, gap: Colors.transparent, light: true),
                  const SizedBox(width: 10),
                  const Text('Ticonnect',
                      style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Theme(
                    data: Theme.of(context).copyWith(
                      iconTheme: const IconThemeData(color: Colors.white),
                    ),
                    child: const LanguageButton(),
                  ),
                  TextButton(
                    onPressed: () => _signIn(context),
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    child: const Text('Se connecter', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ]),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppTheme.accent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text('Gratuit pour les clients et les ouvriers',
                      style: TextStyle(color: Colors.black87, fontWeight: FontWeight.w700, fontSize: 12)),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Le bon ouvrier,\nla bonne maison,\nla bonne voiture.',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 38,
                    height: 1.1,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Près de chez toi, en quelques minutes. Tu trouves, tu appelles, '
                  'tu t\'arranges directement — sans intermédiaire.',
                  style: TextStyle(color: Colors.white, fontSize: 16, height: 1.4),
                ),
                const SizedBox(height: 22),
                Wrap(spacing: 12, runSpacing: 10, children: [
                  FilledButton(
                    onPressed: () => _signUp(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.accent,
                      foregroundColor: Colors.black87,
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                      minimumSize: const Size(0, 52),
                      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                    child: const Text('Créer mon compte gratuit'),
                  ),
                  OutlinedButton(
                    onPressed: () => _signIn(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70),
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                      minimumSize: const Size(0, 52),
                    ),
                    child: const Text('J\'ai déjà un compte'),
                  ),
                  // Dans l'application Android, inutile de proposer de la télécharger.
                  if (kIsWeb) const PlayStoreBadge(),
                ]),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  // ------------------------------------------------------------ promesses

  Widget _promise() {
    const items = [
      (Icons.handshake_outlined, 'Zéro commission', 'Tu paies l\'ouvrier ou le vendeur directement.'),
      (Icons.verified_outlined, 'Profils vérifiés', 'Avis et notes après chaque mission.'),
      (Icons.forum_outlined, 'Messagerie intégrée', 'Discute avant de te décider.'),
      (Icons.public, 'Plusieurs pays', 'Togo, Côte d\'Ivoire, Bénin, Sénégal…'),
    ];
    return Container(
      color: Colors.white,
      child: _Centered(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
          child: Wrap(alignment: WrapAlignment.spaceAround, runSpacing: 14, children: [
            for (final (icon, title, sub) in items)
              SizedBox(
                width: 170,
                child: Column(children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: AppTheme.primary.withValues(alpha: 0.1),
                    child: Icon(icon, color: AppTheme.primary),
                  ),
                  const SizedBox(height: 8),
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(sub,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ]),
              ),
          ]),
        ),
      ),
    );
  }

  // ------------------------------------------------------ comment ça marche

  Widget _howItWorks() {
    const steps = [
      ('1', 'Crée ton compte', 'Un pseudo, un mot de passe, ta ville. Une minute.'),
      ('2', 'Cherche ou publie', 'Un ouvrier, une maison, une voiture — ou ta propre annonce.'),
      ('3', 'Contacte et conclus', 'Appelle ou écris directement. Vous vous arrangez entre vous.'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Container(
        color: const Color(0xFFEFF5F1),
        child: _Centered(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 32, 20, 32),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Comment ça marche',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 18),
              for (final (n, title, sub) in steps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: AppTheme.primary,
                      child: Text(n,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        const SizedBox(height: 2),
                        Text(sub, style: const TextStyle(color: Colors.black54)),
                      ]),
                    ),
                  ]),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------- bannière annonceurs

  Widget _dealerBanner(BuildContext context) {
    return _Centered(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 32, 20, 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            height: 260,
            child: Stack(fit: StackFit.expand, children: [
              _NetImage(_dealer, fallback: const Color(0xFF1E5F66)),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xE6102F33), Color(0x55102F33)],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('Annonceurs',
                        style: TextStyle(color: AppTheme.accent, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    const Text(
                      'Ta vitrine ouverte\n24 h sur 24',
                      style: TextStyle(
                          color: Colors.white, fontSize: 26, height: 1.15, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Concessionnaires, agences de location, agences immobilières : '
                      'publiez vos offres, recevez les demandes, mettez vos meilleures '
                      'annonces à la une.',
                      style: TextStyle(color: Colors.white, height: 1.35),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () => _signUp(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF1E5F66),
                        minimumSize: const Size(0, 48),
                      ),
                      child: const Text('Devenir annonceur'),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------- bannière employeurs

  Widget _employerBanner(BuildContext context) {
    const ink = Color(0xFF7A2E4A);
    return _Centered(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            height: 280,
            child: Stack(fit: StackFit.expand, children: [
              const _NetImage(_employer, fallback: ink),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xE63A1222), Color(0x553A1222)],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('Employeurs',
                        style: TextStyle(color: AppTheme.accent, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    const Text(
                      'Ton personnel,\nsans bouche-à-oreille',
                      style: TextStyle(
                          color: Colors.white, fontSize: 26, height: 1.15, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Familles, restaurants, hôtels, bars et maquis : publie ton offre, '
                      'les candidats du métier sont prévenus et postulent. Ta première '
                      'offre est offerte.',
                      style: TextStyle(color: Colors.white, height: 1.35),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () => _signUp(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: ink,
                        minimumSize: const Size(0, 48),
                      ),
                      child: const Text('Publier une offre d\'emploi'),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ appel final

  Widget _finalCta(BuildContext context) {
    return _Centered(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 36, 20, 12),
        child: Column(children: [
          const BrandMark(size: 56, gap: AppTheme.surface),
          const SizedBox(height: 14),
          const Text('Prêt à commencer ?',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('L\'inscription est gratuite et prend une minute.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 18),
          SizedBox(
            width: 320,
            child: FilledButton(
              onPressed: () => _signUp(context),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              child: const Text('Créer mon compte'),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: () => _signIn(context), child: const Text('Se connecter')),
        ]),
      ),
    );
  }

  Widget _footer() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 28),
      child: Column(children: [
        if (kIsWeb) ...[
          Text('Ticonnect sur ton téléphone',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          SizedBox(height: 4),
          Text('Les alertes de missions, d\'offres et de messages arrivent tout de suite.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
          SizedBox(height: 14),
          PlayStoreBadge(height: 56),
          SizedBox(height: 28),
        ],
        Text(
          '© Tabis Technology — Lomé, Togo\nPhotos : Gideon Oladimeji, Mugabi Owen, Hush Naidoo, '
          'Kenya Placido, Omar, Chelaxy Designs — Unsplash ; Pexels',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: Colors.black38),
        ),
      ]),
    );
  }
}

// ----------------------------------------------------------------- éléments

class _Profile {
  const _Profile({
    required this.photo,
    required this.tag,
    required this.color,
    required this.title,
    required this.text,
    required this.points,
    required this.cta,
    required this.onTap,
  });
  final String photo;
  final String tag;
  final Color color;
  final String title;
  final String text;
  final List<String> points;
  final String cta;
  final void Function(BuildContext) onTap;
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.profile});
  final _Profile profile;

  @override
  Widget build(BuildContext context) {
    final p = profile;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      elevation: 2,
      shadowColor: Colors.black26,
      child: InkWell(
        onTap: () => p.onTap(context),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 190,
            child: Stack(fit: StackFit.expand, children: [
              _NetImage(p.photo, fallback: p.color),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0x66000000)],
                  ),
                ),
              ),
              Positioned(
                left: 14,
                top: 14,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: p.color,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(p.tag,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(p.text, style: const TextStyle(color: Colors.black87, height: 1.35)),
              const SizedBox(height: 12),
              for (final point in p.points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.check_circle, size: 18, color: p.color),
                    const SizedBox(width: 8),
                    Expanded(child: Text(point, style: const TextStyle(fontSize: 14))),
                  ]),
                ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: () => p.onTap(context),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.color,
                    minimumSize: const Size(0, 48),
                  ),
                  icon: const Icon(Icons.arrow_forward, size: 18),
                  label: Text(p.cta),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Image réseau avec un fond de couleur pendant le chargement et en cas
/// d'échec (hors connexion) : jamais d'icône cassée sur la page d'accueil.
class _NetImage extends StatelessWidget {
  const _NetImage(this.url, {required this.fallback});
  final String url;
  final Color fallback;

  @override
  Widget build(BuildContext context) {
    final bg = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [fallback, Color.lerp(fallback, Colors.black, 0.35)!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
    );
    return Image.network(
      url,
      fit: BoxFit.cover,
      loadingBuilder: (_, child, progress) => progress == null ? child : bg,
      errorBuilder: (_, __, ___) => bg,
    );
  }
}

/// Limite la largeur sur ordinateur : une page d'accueil étalée sur 1 900
/// pixels se lit mal.
class _Centered extends StatelessWidget {
  const _Centered({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: child,
        ),
      );
}
