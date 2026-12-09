import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/supabase.dart';
import 'billing_service.dart';
import 'settings_service.dart';

/// Module Emplois : employés de maison, restauration, hôtellerie.
///
/// Séparé des missions d'ouvriers : une mission est gratuite, une offre
/// d'emploi est payante. Les règles vivent en base (migration 76) — ce
/// service appelle les fonctions et traduit leurs refus.
///
///   · candidat : tout gratuit (profil, recherche, candidatures) ;
///   · employeur : recherche gratuite ; une offre payante OU un pass
///     recruteur pour contacter les profils ; Recruteur Pro pour les
///     professionnels (offres et contacts illimités).

// --------------------------------------------------------------- libellés

const kContractTypes = <String, String>{
  'temps_plein': 'Temps plein',
  'temps_partiel': 'Temps partiel',
  'journalier': 'À la journée',
  'week_end': 'Week-end',
};

const kSalaryPeriods = <String, String>{
  'mois': 'par mois',
  'semaine': 'par semaine',
  'jour': 'par jour',
};

const kOfferStatus = <String, String>{
  'en_attente_paiement': 'À publier',
  'publiee': 'En ligne',
  'pourvue': 'Poste pourvu',
  'expiree': 'Expirée',
  'retiree': 'Retirée',
  'suspendue': 'Suspendue',
};

const kApplicationStatus = <String, String>{
  'envoyee': 'Envoyée',
  'retenue': 'Retenue',
  'refusee': 'Non retenue',
  'retiree': 'Retirée',
};

/// Catégories de métiers proposées dans les Emplois (slugs de
/// `trade_categories`). Le bâtiment reste aux missions d'ouvriers.
const kEmploiCategorySlugs = ['maison', 'hotellerie', 'evenementiel', 'securite', 'transport', 'espaces-verts'];

// ----------------------------------------------------------------- modèles

num? _n(dynamic v) => v is num ? v : (v == null ? null : num.tryParse('$v'));
int _i(dynamic v, [int d = 0]) => (_n(v) ?? d).toInt();
DateTime? _dt(dynamic v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
List<String> _strs(dynamic v) => [for (final x in (v as List? ?? const [])) '$x'];
List<int> _ints(dynamic v) => [for (final x in (v as List? ?? const [])) _i(x)];

class JobOffer {
  JobOffer(this.raw);
  final Map<String, dynamic> raw;

  String get id => '${raw['id']}';
  String get employerId => '${raw['employer_id']}';
  bool get isPro => raw['employer_kind'] == 'professionnel';
  String? get employerName => raw['employer_name'] as String?;
  int get tradeId => _i(raw['trade_id']);
  String? get tradeName => raw['trade_name'] as String?;
  String get title => '${raw['title'] ?? ''}';
  String? get description => raw['description'] as String?;
  String get contractType => '${raw['contract_type'] ?? 'temps_plein'}';
  num? get salaryMin => _n(raw['salary_min']);
  num? get salaryMax => _n(raw['salary_max']);
  String get salaryPeriod => '${raw['salary_period'] ?? 'mois'}';
  String get currency => '${raw['currency'] ?? 'XOF'}';
  bool get housed => raw['housed'] == true;
  bool get fed => raw['fed'] == true;
  String? get schedule => raw['schedule'] as String?;
  DateTime? get startDate => _dt(raw['start_date']);
  int get positions => _i(raw['positions'], 1);
  String get city => '${raw['city'] ?? ''}';
  String? get neighborhood => raw['neighborhood'] as String?;
  String get countryCode => '${raw['country_code'] ?? ''}';
  String get status => '${raw['status'] ?? 'publiee'}';
  String? get adminNotes => raw['admin_notes'] as String?;
  DateTime? get publishedAt => _dt(raw['published_at']);
  DateTime? get expiresAt => _dt(raw['expires_at']);
  int get views => _i(raw['views_count']);
  int get applications => _i(raw['applications_count']);
}

class Candidate {
  Candidate(this.raw);
  final Map<String, dynamic> raw;

  String get profileId => '${raw['profile_id']}';
  String get firstName => '${raw['first_name'] ?? ''}';
  String? get avatarUrl => raw['avatar_url'] as String?;
  String get headline => '${raw['headline'] ?? ''}';
  String? get bio => raw['bio'] as String?;
  List<int> get tradeIds => _ints(raw['trade_ids']);
  List<String> get tradeNames => _strs(raw['trade_names']);
  int? get years => _n(raw['years_experience'])?.toInt();
  List<String> get contractTypes => _strs(raw['contract_types']);
  bool get housedOk => raw['housed_ok'] == true;
  num? get salaryExpected => _n(raw['salary_expected']);
  String get currency => '${raw['currency'] ?? 'XOF'}';
  String get city => '${raw['city'] ?? ''}';
  String? get neighborhood => raw['neighborhood'] as String?;
  String get countryCode => '${raw['country_code'] ?? ''}';
  DateTime? get availableFrom => _dt(raw['available_from']);
  bool get isVisible => raw['is_visible'] != false;
}

class JobApplication {
  JobApplication(this.raw);
  final Map<String, dynamic> raw;

  String get id => '${raw['id']}';
  String get offerId => '${raw['offer_id']}';
  String get candidateId => '${raw['candidate_id']}';
  String? get message => raw['message'] as String?;
  String get status => '${raw['status'] ?? 'envoyee'}';
  String? get employerNote => raw['employer_note'] as String?;
  DateTime? get createdAt => _dt(raw['created_at']);
  Map<String, dynamic>? get offer =>
      raw['offer'] is Map ? Map<String, dynamic>.from(raw['offer'] as Map) : null;
  Map<String, dynamic>? get candidate =>
      raw['candidate'] is Map ? Map<String, dynamic>.from(raw['candidate'] as Map) : null;
  Map<String, dynamic>? get candidateProfile =>
      raw['candidate_profile'] is Map ? Map<String, dynamic>.from(raw['candidate_profile'] as Map) : null;
}

/// Un tarif de la plateforme (table `vehicle_offers`, commune aux modules).
class PlatformOffer {
  PlatformOffer(this.raw);
  final Map<String, dynamic> raw;

  String get code => '${raw['code']}';
  String get kind => '${raw['kind']}';
  String get label => '${raw['label'] ?? ''}';
  String? get description => raw['description'] as String?;
  num get amount => _n(raw['amount']) ?? 0;
  String get currency => '${raw['currency'] ?? 'XOF'}';
  int get days => _i(raw['duration_days']);
}

class MyEmployment {
  MyEmployment(this.raw);
  final Map<String, dynamic> raw;

  Candidate? get candidate =>
      raw['candidate'] is Map ? Candidate(Map<String, dynamic>.from(raw['candidate'] as Map)) : null;
  Map<String, dynamic>? get pass =>
      raw['pass'] is Map ? Map<String, dynamic>.from(raw['pass'] as Map) : null;
  bool get isPro => pass?['kind'] == 'recruiter_pro';
  bool get hasPass => pass != null;
  DateTime? get passUntil => _dt(pass?['expires_at']);
  int get offers => _i(raw['offers']);
  int get newApplications => _i(raw['new_applications']);
  int get myApplications => _i(raw['my_applications']);
}

// ----------------------------------------------------------------- service

class EmploisService {
  static bool get enabled => SettingsService.boolean('emplois_enabled', false);

  static Future<MyEmployment> mine() async {
    final r = await db.rpc('my_employment');
    return MyEmployment(r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{});
  }

  // ---------------------------------------------------------- consultation

  static Future<List<JobOffer>> browseOffers({
    String? countryCode,
    String? city,
    int? tradeId,
    String? contract,
    String? query,
  }) async {
    final rows = await db.rpc('employment_browse_offers', params: {
      'p_country': countryCode,
      'p_city': (city == null || city.trim().isEmpty) ? null : city.trim(),
      'p_trade': tradeId,
      'p_contract': contract,
      'p_query': (query == null || query.trim().isEmpty) ? null : query.trim(),
    });
    return [for (final r in (rows as List)) JobOffer(Map<String, dynamic>.from(r as Map))];
  }

  static Future<List<Candidate>> browseCandidates({
    String? countryCode,
    String? city,
    int? tradeId,
    String? contract,
    String? query,
  }) async {
    final rows = await db.rpc('employment_browse_candidates', params: {
      'p_country': countryCode,
      'p_city': (city == null || city.trim().isEmpty) ? null : city.trim(),
      'p_trade': tradeId,
      'p_contract': contract,
      'p_query': (query == null || query.trim().isEmpty) ? null : query.trim(),
    });
    return [for (final r in (rows as List)) Candidate(Map<String, dynamic>.from(r as Map))];
  }

  static Future<JobOffer?> offer(String id) async {
    final row = await db
        .from('employment_offers')
        .select('*, trade:trades(name_fr)')
        .eq('id', id)
        .maybeSingle();
    if (row == null) return null;
    return JobOffer({...row, 'trade_name': (row['trade'] as Map?)?['name_fr']});
  }

  static Future<void> registerView(String offerId) async {
    try {
      await db.rpc('employment_register_view', params: {'p_offer': offerId});
    } catch (_) {}
  }

  /// Profil public d'un candidat (passe par la fonction de recherche pour
  /// n'obtenir que le prénom).
  static Future<Candidate?> candidate(String profileId) async {
    final row = await db
        .from('employment_candidates')
        .select()
        .eq('profile_id', profileId)
        .maybeSingle();
    if (row == null) return null;
    final p = await db
        .from('profiles')
        .select('full_name, avatar_url')
        .eq('id', profileId)
        .maybeSingle();
    final names = await db.from('trades').select('id, name_fr').inFilter('id', row['trade_ids'] as List);
    return Candidate({
      ...row,
      'first_name': '${p?['full_name'] ?? ''}'.trim().split(' ').first,
      'avatar_url': p?['avatar_url'],
      'trade_names': [for (final t in names) t['name_fr']],
    });
  }

  /// Numéro d'un candidat. Lève PASS_REQUIRED sans pass ni candidature.
  static Future<Map<String, dynamic>> candidateContact(String profileId) async {
    final r = await db.rpc('employment_candidate_contact', params: {'p_candidate': profileId});
    return Map<String, dynamic>.from(r as Map);
  }

  // -------------------------------------------------------------- candidat

  static Future<void> saveCandidate(Map<String, dynamic> values) =>
      db.from('employment_candidates').upsert({...values, 'profile_id': uid});

  static Future<void> apply(String offerId, {String? message}) =>
      db.rpc('employment_apply', params: {'p_offer': offerId, 'p_message': message});

  static Future<void> withdraw(String applicationId) =>
      db.rpc('employment_withdraw', params: {'p_application': applicationId});

  static Future<Map<String, dynamic>> employerContact(String applicationId) async {
    final r = await db.rpc('employment_employer_contact', params: {'p_application': applicationId});
    return Map<String, dynamic>.from(r as Map);
  }

  static Future<List<JobApplication>> myApplications() async {
    final rows = await db
        .from('employment_applications')
        .select('*, offer:employment_offers(id, title, city, employer_name, status)')
        .eq('candidate_id', uid ?? '')
        .order('created_at', ascending: false);
    return [for (final r in rows) JobApplication(r)];
  }

  // ------------------------------------------------------------- employeur

  static Future<List<JobOffer>> myOffers() async {
    final rows = await db
        .from('employment_offers')
        .select('*, trade:trades(name_fr)')
        .eq('employer_id', uid ?? '')
        .order('created_at', ascending: false);
    return [
      for (final r in rows) JobOffer({...r, 'trade_name': (r['trade'] as Map?)?['name_fr']})
    ];
  }

  static Future<String> createOffer(Map<String, dynamic> values) async {
    final row = await db
        .from('employment_offers')
        .insert({...values, 'employer_id': uid})
        .select('id')
        .single();
    return '${row['id']}';
  }

  static Future<void> updateOffer(String id, Map<String, dynamic> values) =>
      db.from('employment_offers').update(values).eq('id', id);

  static Future<void> deleteOffer(String id) => db.from('employment_offers').delete().eq('id', id);

  /// `publiee` (gratuite) ou `paiement` (l'écran ouvre le paiement).
  static Future<String> publish(String id) async =>
      '${await db.rpc('employment_publish', params: {'p_offer': id})}';

  /// `pourvue` ou `retiree`.
  static Future<void> setOfferStatus(String id, String status) =>
      db.rpc('employment_set_offer_status', params: {'p_offer': id, 'p_status': status});

  static Future<List<JobApplication>> offerApplications(String offerId) async {
    final rows = await db
        .from('employment_applications')
        .select('*, candidate:profiles!employment_applications_candidate_id_fkey(full_name, avatar_url)')
        .eq('offer_id', offerId)
        .order('created_at', ascending: false);
    final ids = [for (final r in rows) r['candidate_id']];
    final cands = ids.isEmpty
        ? const <Map<String, dynamic>>[]
        : await db
            .from('employment_candidates')
            .select('profile_id, headline, years_experience, city')
            .inFilter('profile_id', ids);
    final byId = {for (final c in cands) '${c['profile_id']}': c};
    return [
      for (final r in rows) JobApplication({...r, 'candidate_profile': byId['${r['candidate_id']}']})
    ];
  }

  static Future<void> answer(String applicationId, String status, {String? note}) =>
      db.rpc('employment_answer_application', params: {
        'p_application': applicationId,
        'p_status': status,
        'p_note': note,
      });

  // --------------------------------------------------------------- tarifs

  static Future<List<PlatformOffer>> offersFor(List<String> kinds) async {
    final rows = await db.rpc('vehicle_offers_for_me');
    return [
      for (final r in (rows as List))
        if (kinds.contains((r as Map)['kind'])) PlatformOffer(Map<String, dynamic>.from(r))
    ]..sort((a, b) => _i(a.raw['sort_order']).compareTo(_i(b.raw['sort_order'])));
  }

  static Future<CheckoutSession> pay({
    required PlatformOffer offer,
    String? jobOfferId,
    String provider = 'geniuspay',
  }) async {
    final res = await db.functions.invoke('create-payment', body: {
      'purpose': 'employment',
      'offer_code': offer.code,
      if (jobOfferId != null) 'job_offer_id': jobOfferId,
      'provider': provider,
    });
    final data = res.data;
    if (data is Map && data['checkout_url'] != null) {
      return CheckoutSession(
        reference: '${data['reference']}',
        checkoutUrl: '${data['checkout_url']}',
        amount: (data['amount'] as num?)?.toDouble() ?? 0,
        currency: '${data['currency'] ?? 'XOF'}',
      );
    }
    throw Exception(
      data is Map && data['error'] != null ? '${data['error']}' : "Le paiement n'a pas pu être initié.",
    );
  }

  // --------------------------------------------------------- administration

  static Future<List<JobOffer>> adminOffers() async {
    final rows = await db
        .from('employment_offers')
        .select('*, trade:trades(name_fr)')
        .order('created_at', ascending: false)
        .limit(200);
    return [
      for (final r in rows) JobOffer({...r, 'trade_name': (r['trade'] as Map?)?['name_fr']})
    ];
  }

  static Future<void> adminSuspend(String offerId, String notes) =>
      db.rpc('admin_suspend_job_offer', params: {'p_offer': offerId, 'p_notes': notes});

  static Future<void> adminGrant(String username, String code, {String? jobOfferId}) =>
      db.rpc('admin_grant_employment_offer', params: {
        'p_username': username,
        'p_code': code,
        'p_job_offer': jobOfferId,
      });

  // -------------------------------------------------------------- erreurs

  static String error(Object e) {
    final s = e is PostgrestException ? e.message : '$e';
    const map = <String, String>{
      'CANDIDATE_PROFILE_REQUIRED': 'Crée d\'abord ton profil candidat (gratuit).',
      'ALREADY_APPLIED': 'Tu as déjà postulé à cette offre.',
      'OFFER_CLOSED': 'Cette offre n\'est plus disponible.',
      'OFFER_OWN': 'C\'est ta propre offre.',
      'OFFER_STATUS': 'Action impossible dans l\'état actuel de l\'offre.',
      'OFFER_UNKNOWN': 'Offre introuvable.',
      'PASS_REQUIRED': 'Pour contacter ce candidat, prends un pass recruteur ou publie une offre.',
      'CANDIDATE_UNKNOWN': 'Candidat introuvable.',
      'APPLICATION_UNKNOWN': 'Candidature introuvable.',
      'APPLICATION_NOT_RETAINED': 'Le numéro de l\'employeur s\'affiche quand ta candidature est retenue.',
      'APPLICATION_WITHDRAWN': 'Le candidat a retiré sa candidature.',
      'PROFILE_NOT_FOUND': 'Aucun compte avec ce pseudo.',
      'FORBIDDEN': 'Action réservée à l\'administration.',
      'ACCOUNT_SUSPENDED': 'Ton compte est suspendu.',
      'employment_candidates_trade_ids_check': 'Choisis entre 1 et 5 métiers.',
      'employment_offers_salary': 'Le salaire minimum dépasse le maximum.',
    };
    for (final entry in map.entries) {
      if (s.contains(entry.key)) return entry.value;
    }
    if (e is PostgrestException) return humanError(e);
    return s.replaceFirst('Exception: ', '');
  }
}
