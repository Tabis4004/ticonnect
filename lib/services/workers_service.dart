import '../core/config.dart';
import '../core/supabase.dart';
import 'session.dart';
import '../models/models.dart';

class WorkersService {
  /// Recherche d'ouvriers (fonction SQL `search_workers`).
  /// Les profils boostés et vérifiés remontent en tête, côté base.
  /// [countryCode] : pays où se trouve le CHANTIER, pas l'utilisateur.
  ///
  /// Par défaut celui du profil, mais modifiable depuis l'écran : ouvrir
  /// son compte à Lomé et chercher un ouvrier pour un chantier à Abidjan
  /// est courant — diaspora, commerçants, familles réparties sur deux
  /// pays. Enfermer la recherche dans le pays de résidence rendait ces
  /// utilisateurs incapables de trouver qui que ce soit.
  static Future<List<WorkerSearchResult>> search({
    int? tradeId,
    String? city,
    String? query,
    String? countryCode,
    double? lat,
    double? lon,
    double radiusKm = 25,
    int limit = 20,
    int offset = 0,
  }) async {
    final rows = await db.rpc('search_workers', params: {
      'p_trade_id': tradeId,
      'p_country_code': countryCode ?? AppSession.currentCountry,
      'p_city': city,
      'p_lat': lat,
      'p_lon': lon,
      'p_radius_km': radiusKm,
      'p_query': query,
      'p_limit': limit,
      'p_offset': offset,
    });
    return (rows as List)
        .map((e) => WorkerSearchResult.fromMap(e as Map<String, dynamic>))
        .toList();
  }

  static Future<WorkerProfile?> profile(String profileId) async {
    final row = await db
        .from('worker_profiles')
        .select()
        .eq('profile_id', profileId)
        .maybeSingle();
    return row == null ? null : WorkerProfile.fromMap(row);
  }

  static Future<Profile> publicProfile(String profileId) async {
    final row = await db.from('profiles').select().eq('id', profileId).single();
    return Profile.fromMap(row);
  }

  static Future<List<Trade>> tradesOf(String workerId) async {
    final rows = await db
        .from('worker_trades')
        .select('trade:trades(*)')
        .eq('worker_id', workerId);
    return rows
        .map<Trade>((e) => Trade.fromMap(e['trade'] as Map<String, dynamic>))
        .toList();
  }

  static Future<List<Review>> reviewsOf(String profileId) async {
    final rows = await db
        .from('reviews')
        .select('*, reviewer:profiles!reviews_reviewer_id_fkey(full_name)')
        .eq('reviewee_id', profileId)
        .eq('is_hidden', false)
        .order('created_at', ascending: false)
        .limit(30);
    return rows.map<Review>((e) => Review.fromMap(e)).toList();
  }

  /// Crée ou met à jour le profil ouvrier de l'utilisateur connecté.
  static Future<void> upsertMine({
    String? headline,
    int? yearsExperience,
    double? rateMin,
    double? rateMax,
    String pricingUnit = 'day',
    String? availability,
  }) async {
    await db.from('worker_profiles').upsert({
      'profile_id': uid,
      'headline': headline,
      'years_experience': yearsExperience,
      'rate_min': rateMin,
      'rate_max': rateMax,
      'currency': AppConfig.defaultCurrency,
      'pricing_unit': pricingUnit,
      if (availability != null) 'availability': availability,
    });
    // Un client qui se déclare ouvrier garde ses besoins : il devient
    // `both`, pas `worker`. L'écraser en `worker` lui retirait les onglets
    // « Chercher » et « Demandes » sans prévenir, et il perdait l'accès à
    // ses propres demandes en cours.
    final actuel = await db
        .from('profiles')
        .select('role')
        .eq('id', uid!)
        .maybeSingle();
    final role = (actuel?['role'] as String?) == 'client' ? 'both' : 'worker';
    await db.from('profiles').update({'role': role}).eq('id', uid!);
  }

  /// Ajoute ou retire le versant client d'un ouvrier.
  ///
  /// Un maçon qui doit faire réparer sa moto est le cas le plus banal du
  /// marché visé. Le rôle `both` existait depuis l'origine en base, sans
  /// aucun chemin dans l'interface pour l'atteindre.
  static Future<void> setAlsoClient(bool aussiClient) async {
    await db
        .from('profiles')
        .update({'role': aussiClient ? 'both' : 'worker'}).eq('id', uid!);
  }

  static Future<void> setTrades(List<int> tradeIds, {int? primaryId}) async {
    await db.from('worker_trades').delete().eq('worker_id', uid!);
    if (tradeIds.isEmpty) return;
    await db.from('worker_trades').insert([
      for (final id in tradeIds)
        {
          'worker_id': uid,
          'trade_id': id,
          'is_primary': id == (primaryId ?? tradeIds.first),
        }
    ]);
  }

  /// Disponibilité de l'ouvrier.
  ///
  /// `upsert` et non `update` : un compte inscrit comme ouvrier a bien
  /// `profiles.role = 'worker'`, mais sa ligne `worker_profiles` n'existe
  /// qu'après le premier enregistrement du profil métier. Un `update`
  /// touchait alors zéro ligne — PostgREST répond succès, l'interrupteur
  /// revenait à sa position d'origine, et aucune erreur ne s'affichait.
  ///
  /// L'upsert crée la ligne au besoin. Si le numéro de téléphone manque,
  /// le garde-fou d'identité progressive lève PHONE_REQUIRED et l'erreur
  /// remonte enfin à l'utilisateur, qui sait alors quoi faire.
  static Future<void> setAvailability(String value) async {
    await db.from('worker_profiles').upsert(
      {'profile_id': uid, 'availability': value},
      onConflict: 'profile_id',
    );
  }
}

class ReviewsService {
  static Future<void> submit({
    required String jobId,
    required String revieweeId,
    required int rating,
    String? comment,
    int? quality,
    int? punctuality,
    int? price,
  }) async {
    await db.from('reviews').insert({
      'job_id': jobId,
      'reviewer_id': uid,
      'reviewee_id': revieweeId,
      'rating': rating,
      'comment': comment,
      'quality_rating': quality,
      'punctuality_rating': punctuality,
      'price_rating': price,
    });
  }

  /// Un avis n'est possible qu'une fois par mission et par personne.
  static Future<bool> alreadyReviewed(String jobId) async {
    final row = await db
        .from('reviews')
        .select('id')
        .eq('job_id', jobId)
        .eq('reviewer_id', uid!)
        .maybeSingle();
    return row != null;
  }
}
