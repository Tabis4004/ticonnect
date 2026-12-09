import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/supabase.dart';
import 'billing_service.dart';
import 'settings_service.dart';

/// Module Véhicules : vente et location en mise en relation.
///
/// L'application n'encaisse ni la vente, ni la location, ni la caution :
/// le client et l'annonceur s'arrangent entre eux. Seuls les annonceurs
/// paient — un abonnement (quota de véhicules en ligne) ou une mise « à la
/// une ». Toutes les règles vivent en base (migration 73) : ce service ne
/// fait qu'appeler les fonctions et traduire leurs refus.

// --------------------------------------------------------------- libellés

const kVehicleTypes = <String, String>{
  'voiture': 'Voiture',
  'suv': '4x4 / SUV',
  'pickup': 'Pick-up',
  'minibus': 'Minibus',
  'bus': 'Bus',
  'fourgonnette': 'Fourgonnette',
  'camion': 'Camion',
  'moto': 'Moto',
  'tricycle': 'Tricycle',
};

const kFuels = <String, String>{
  'essence': 'Essence',
  'diesel': 'Diesel',
  'hybride': 'Hybride',
  'electrique': 'Électrique',
  'gpl': 'GPL',
};

const kTransmissions = <String, String>{
  'manuelle': 'Manuelle',
  'automatique': 'Automatique',
};

const kDealerKinds = <String, String>{
  'particulier': 'Particulier',
  'concessionnaire': 'Concessionnaire',
  'loueur': 'Agence de location',
};

const kFuelPolicies = <String, String>{
  'plein_a_plein': 'Rendu avec le plein',
  'niveau_identique': 'Rendu au même niveau',
  'inclus': 'Carburant inclus',
  'a_la_charge_du_client': 'À la charge du client',
};

const kVehicleStatus = <String, String>{
  'brouillon': 'Brouillon',
  'en_revue': 'En validation',
  'publiee': 'En ligne',
  'refusee': 'Refusé',
  'suspendue': 'Suspendu',
  'retiree': 'Retiré',
  'vendue': 'Vendu',
  'expiree': 'Expiré',
};

const kDealerStatus = <String, String>{
  'en_attente': 'En attente de validation',
  'valide': 'Validé',
  'refuse': 'Refusé',
  'suspendu': 'Suspendu',
};

const kRequestStatus = <String, String>{
  'en_attente': 'En attente',
  'acceptee': 'Acceptée',
  'refusee': 'Refusée',
  'annulee': 'Annulée',
  'en_cours': 'En cours',
  'terminee': 'Terminée',
};

// ----------------------------------------------------------------- modèles

DateTime? _dt(dynamic v) =>
    v == null ? null : DateTime.tryParse('$v')?.toLocal();
num? _n(dynamic v) => v is num ? v : (v == null ? null : num.tryParse('$v'));
int _i(dynamic v, [int d = 0]) => (_n(v) ?? d).toInt();

class Vehicle {
  Vehicle(this.raw);
  final Map<String, dynamic> raw;

  String get id => '${raw['id']}';
  String get dealerId => '${raw['dealer_id']}';
  String get title => '${raw['title'] ?? ''}';
  String? get description => raw['description'] as String?;
  String get type => '${raw['vehicle_type'] ?? 'voiture'}';
  String get brand => '${raw['brand'] ?? ''}';
  String get model => '${raw['model'] ?? ''}';
  int? get year => _n(raw['year'])?.toInt();
  String? get color => raw['color'] as String?;
  bool get isNew => raw['condition'] == 'neuf';
  int? get mileage => _n(raw['mileage_km'])?.toInt();
  String? get fuel => raw['fuel'] as String?;
  String? get transmission => raw['transmission'] as String?;
  int? get seats => _n(raw['seats'])?.toInt();
  bool get airConditioning => raw['air_conditioning'] == true;
  String? get plate => raw['plate'] as String?;
  String get city => '${raw['city'] ?? ''}';
  String get countryCode => '${raw['country_code'] ?? ''}';
  String? get neighborhood => raw['neighborhood'] as String?;
  String get currency => '${raw['currency'] ?? 'XOF'}';

  bool get forSale => raw['for_sale'] == true;
  num? get salePrice => _n(raw['sale_price']);
  bool get negotiable => raw['price_negotiable'] != false;

  bool get forRent => raw['for_rent'] == true;
  bool get selfDrive => raw['self_drive'] == true;
  bool get withDriver => raw['with_driver'] == true;
  num? get dayPrice => _n(raw['rent_day_price']);
  num? get dayDriverPrice => _n(raw['rent_day_driver_price']);
  num get deposit => _n(raw['deposit']) ?? 0;
  int get minDays => _i(raw['min_days'], 1);
  int get maxDays => _i(raw['max_days'], 90);

  String get status => '${raw['status'] ?? 'brouillon'}';
  String? get reviewNotes => raw['review_notes'] as String?;
  DateTime? get boostedUntil => _dt(raw['boosted_until']);
  bool get isBoosted =>
      raw['is_boosted'] == true ||
      (boostedUntil != null && boostedUntil!.isAfter(DateTime.now()));
  DateTime? get expiresAt => _dt(raw['expires_at']);
  int get views => _i(raw['views_count']);
  int get contacts => _i(raw['contacts_count']);
  int get requests => _i(raw['requests_count']);

  /// Chemin de la première photo (liste) — le détail charge toutes les photos.
  String? get coverPath => raw['cover_path'] as String?;
  String? get dealerName => raw['dealer_name'] as String?;
  String? get dealerKind => raw['dealer_kind'] as String?;

  /// Plus petit prix de location affiché (« à partir de »).
  num? get fromDayPrice {
    final p = [if (selfDrive) dayPrice, if (withDriver) dayDriverPrice]
        .whereType<num>()
        .toList();
    if (p.isEmpty) return null;
    p.sort();
    return p.first;
  }

  String get subtitle => [
        brand,
        model,
        if (year != null) '$year',
        if (mileage != null && !isNew) '${_km(mileage!)} km',
      ].where((s) => s.isNotEmpty).join(' · ');

  static String _km(int v) {
    final s = '$v';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
      b.write(s[i]);
    }
    return b.toString();
  }
}

class VehicleDealer {
  VehicleDealer(this.raw);
  final Map<String, dynamic> raw;

  String get profileId => '${raw['profile_id']}';
  String get kind => '${raw['kind'] ?? 'particulier'}';
  String get businessName => '${raw['business_name'] ?? ''}';
  String? get description => raw['description'] as String?;
  String? get phone => raw['phone'] as String?;
  String? get whatsapp => raw['whatsapp'] as String?;
  String? get address => raw['address'] as String?;
  String get city => '${raw['city'] ?? ''}';
  String get countryCode => '${raw['country_code'] ?? ''}';
  String get status => '${raw['status'] ?? 'en_attente'}';
  String? get adminNotes => raw['admin_notes'] as String?;
  List<Map<String, dynamic>> get documents => [
        for (final d in (raw['documents'] as List? ?? const []))
          if (d is Map) Map<String, dynamic>.from(d),
      ];

  num? get lateFeeHour => _n(raw['late_fee_hour']);
  int get lateGraceMin => _i(raw['late_grace_min'], 60);
  int? get kmPerDay => _n(raw['km_per_day'])?.toInt();
  num? get extraKmPrice => _n(raw['extra_km_price']);
  String? get fuelPolicy => raw['fuel_policy'] as String?;
  String? get rentalConditions => raw['rental_conditions'] as String?;

  // Champs ajoutés par my_vehicle_dealer() / admin_vehicle_dealers().
  int? get quota => _n(raw['quota'])?.toInt(); // null = illimité
  int get activeCount => _i(raw['active_count']);
  int get pendingRequests => _i(raw['pending_requests']);
  Map<String, dynamic>? get plan =>
      raw['plan'] is Map ? Map<String, dynamic>.from(raw['plan'] as Map) : null;
  String? get fullName => raw['full_name'] as String?;
  int get vehiclesTotal => _i(raw['vehicles']);
  int get online => _i(raw['online']);

  bool get isValidated => status == 'valide';
}

class VehicleRequest {
  VehicleRequest(this.raw);
  final Map<String, dynamic> raw;

  String get id => '${raw['id']}';
  String get reference => '${raw['reference'] ?? ''}';
  String get vehicleId => '${raw['vehicle_id']}';
  String get dealerId => '${raw['dealer_id']}';
  String get clientId => '${raw['client_id']}';
  bool get isRental => raw['kind'] == 'location';
  DateTime? get start => _dt(raw['start_date']);
  DateTime? get end => _dt(raw['end_date']);
  int get days => _i(raw['days']);
  bool get withDriver => raw['with_driver'] == true;
  String? get pickup => raw['pickup_address'] as String?;
  num? get unitPrice => _n(raw['unit_price']);
  num? get total => _n(raw['total_estimate']);
  num? get deposit => _n(raw['deposit']);
  num? get offer => _n(raw['offer_price']);
  String get currency => '${raw['currency'] ?? 'XOF'}';
  String? get phone => raw['phone'] as String?;
  String? get message => raw['message'] as String?;
  String get status => '${raw['status'] ?? 'en_attente'}';
  String? get dealerNote => raw['dealer_note'] as String?;
  int? get extensionDays => _n(raw['extension_days'])?.toInt();
  String? get extensionStatus => raw['extension_status'] as String?;
  int? get lateHours => _n(raw['late_hours'])?.toInt();
  num? get lateFee => _n(raw['late_fee_estimate'])?.toInt();
  Map<String, dynamic>? get checkout => raw['checkout'] is Map
      ? Map<String, dynamic>.from(raw['checkout'] as Map)
      : null;
  Map<String, dynamic>? get checkin => raw['checkin'] is Map
      ? Map<String, dynamic>.from(raw['checkin'] as Map)
      : null;
  List<Map<String, dynamic>> get documents => [
        for (final d in (raw['client_documents'] as List? ?? const []))
          if (d is Map) Map<String, dynamic>.from(d),
      ];
  DateTime? get createdAt => _dt(raw['created_at']);

  /// Jointures faites par les listes.
  Map<String, dynamic>? get vehicle => raw['vehicle'] is Map
      ? Map<String, dynamic>.from(raw['vehicle'] as Map)
      : null;
  Map<String, dynamic>? get client => raw['client'] is Map
      ? Map<String, dynamic>.from(raw['client'] as Map)
      : null;

  String get vehicleTitle => '${vehicle?['title'] ?? 'Véhicule'}';
}

class VehicleOffer {
  VehicleOffer(this.raw);
  final Map<String, dynamic> raw;

  String get code => '${raw['code']}';
  bool get isPlan => raw['kind'] == 'dealer_plan';
  String get label => '${raw['label'] ?? ''}';
  String? get description => raw['description'] as String?;
  num get amount => _n(raw['amount']) ?? 0;
  String get currency => '${raw['currency'] ?? 'XOF'}';
  int get days => _i(raw['duration_days']);
  int? get quota => _n(raw['vehicle_quota'])?.toInt();
}

// ----------------------------------------------------------------- service

class VehiclesService {
  static bool get enabled => SettingsService.boolean('vehicles_enabled', false);

  static const _photosBucket = 'vehicle-photos';
  static const _docsBucket = 'vehicle-documents';

  static String photoUrl(String path) =>
      db.storage.from(_photosBucket).getPublicUrl(path);

  // ---------------------------------------------------------- consultation

  static Future<List<Vehicle>> browse({
    String? countryCode,
    String? city,
    String? deal,
    String? type,
    String? query,
    String? dealerId,
    int limit = 40,
    int offset = 0,
  }) async {
    final rows = await db.rpc('vehicles_browse', params: {
      'p_country': countryCode,
      'p_city': (city == null || city.trim().isEmpty) ? null : city.trim(),
      'p_deal': deal,
      'p_type': type,
      'p_query': (query == null || query.trim().isEmpty) ? null : query.trim(),
      'p_dealer': dealerId,
      'p_limit': limit,
      'p_offset': offset,
    });
    return [
      for (final r in (rows as List)) Vehicle(Map<String, dynamic>.from(r as Map))
    ];
  }

  static Future<Vehicle?> get(String id) async {
    final row = await db.from('vehicles').select().eq('id', id).maybeSingle();
    return row == null ? null : Vehicle(row);
  }

  static Future<List<String>> photos(String vehicleId) async {
    final rows = await db
        .from('vehicle_media')
        .select('storage_path, sort_order')
        .eq('vehicle_id', vehicleId)
        .order('sort_order')
        .order('created_at');
    return [for (final r in rows) '${r['storage_path']}'];
  }

  static Future<List<Map<String, dynamic>>> media(String vehicleId) async {
    final rows = await db
        .from('vehicle_media')
        .select('id, storage_path, sort_order')
        .eq('vehicle_id', vehicleId)
        .order('sort_order')
        .order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Fiche publique de l'annonceur (sans téléphone ni documents).
  static Future<VehicleDealer?> publicDealer(String profileId) async {
    final row = await db
        .from('vehicle_dealers')
        .select('profile_id, kind, business_name, description, logo_url, '
            'country_code, city, status, late_fee_hour, late_grace_min, '
            'km_per_day, extra_km_price, fuel_policy, rental_conditions')
        .eq('profile_id', profileId)
        .maybeSingle();
    return row == null ? null : VehicleDealer(row);
  }

  static Future<void> registerView(String vehicleId) async {
    try {
      await db.rpc('vehicle_register_view', params: {'p_vehicle': vehicleId});
    } catch (_) {
      // Une vue non comptée ne doit rien empêcher.
    }
  }

  /// Téléphone de l'annonceur. Gratuit, mais enregistré : c'est la mise en
  /// relation, et l'annonceur voit combien de clients l'ont contacté.
  static Future<Map<String, dynamic>> dealerContact(String vehicleId) async {
    final r = await db.rpc('vehicle_dealer_contact', params: {'p_vehicle': vehicleId});
    return Map<String, dynamic>.from(r as Map);
  }

  static Future<List<(DateTime, DateTime)>> busyDates(String vehicleId) async {
    final rows = await db.rpc('vehicle_busy_dates', params: {'p_vehicle': vehicleId});
    return [
      for (final r in (rows as List))
        (DateTime.parse('${r['start_date']}'), DateTime.parse('${r['end_date']}'))
    ];
  }

  // -------------------------------------------------------------- demandes

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static Future<VehicleRequest> requestRental({
    required String vehicleId,
    required bool withDriver,
    required DateTime start,
    required DateTime end,
    String? pickup,
    String? phone,
    String? message,
  }) async {
    final r = await db.rpc('vehicle_request_rental', params: {
      'p_vehicle': vehicleId,
      'p_with_driver': withDriver,
      'p_start': _day(start),
      'p_end': _day(end),
      'p_pickup': pickup,
      'p_phone': phone,
      'p_message': message,
    });
    return VehicleRequest(Map<String, dynamic>.from(r as Map));
  }

  static Future<VehicleRequest> requestPurchase({
    required String vehicleId,
    num? offer,
    String? phone,
    String? message,
  }) async {
    final r = await db.rpc('vehicle_request_purchase', params: {
      'p_vehicle': vehicleId,
      'p_offer': offer,
      'p_phone': phone,
      'p_message': message,
    });
    return VehicleRequest(Map<String, dynamic>.from(r as Map));
  }

  static const _requestSelect =
      '*, vehicle:vehicles(id, title, brand, model, city, currency), '
      'client:profiles!vehicle_requests_client_id_fkey(full_name, username)';

  /// Demandes envoyées par l'utilisateur connecté.
  static Future<List<VehicleRequest>> myRequests() async {
    final rows = await db
        .from('vehicle_requests')
        .select(_requestSelect)
        .eq('client_id', uid ?? '')
        .order('created_at', ascending: false)
        .limit(100);
    return [for (final r in rows) VehicleRequest(r)];
  }

  /// Demandes reçues par l'annonceur connecté.
  static Future<List<VehicleRequest>> receivedRequests() async {
    final rows = await db
        .from('vehicle_requests')
        .select(_requestSelect)
        .eq('dealer_id', uid ?? '')
        .order('created_at', ascending: false)
        .limit(200);
    return [for (final r in rows) VehicleRequest(r)];
  }

  static Future<void> respond(String requestId, bool accept, {String? note}) =>
      db.rpc('vehicle_request_respond', params: {
        'p_request': requestId,
        'p_accept': accept,
        'p_note': note,
      });

  static Future<void> cancel(String requestId) =>
      db.rpc('vehicle_request_cancel', params: {'p_request': requestId});

  /// `en_cours` (véhicule remis) ou `terminee` (retour / vente conclue).
  static Future<void> progress(String requestId, String status) =>
      db.rpc('vehicle_request_progress', params: {
        'p_request': requestId,
        'p_status': status,
      });

  static Future<void> askExtension(String requestId, int days) =>
      db.rpc('vehicle_request_extension', params: {
        'p_request': requestId,
        'p_days': days,
      });

  static Future<void> answerExtension(String requestId, bool accept) =>
      db.rpc('vehicle_request_answer_extension', params: {
        'p_request': requestId,
        'p_accept': accept,
      });

  /// État des lieux (`depart` ou `retour`) : kilométrage, carburant,
  /// remarques et photos. Chaque partie a sa propre version.
  static Future<void> saveInspection(
          String requestId, String phase, Map<String, dynamic> data) =>
      db.rpc('vehicle_request_inspection', params: {
        'p_request': requestId,
        'p_phase': phase,
        'p_data': data,
      });

  static Future<void> setRequestDocuments(
          String requestId, List<Map<String, dynamic>> docs) =>
      db.rpc('vehicle_request_set_documents', params: {
        'p_request': requestId,
        'p_docs': docs,
      });

  // ------------------------------------------------------------- documents

  /// Dépose un document privé. Rangé sous `requests/<id>` il est lisible
  /// par les deux parties de la demande ; sous `dealer`, par l'annonceur
  /// et l'administration seulement.
  static Future<String> uploadDocument(XFile file, {String? requestId}) async {
    final bytes = await file.readAsBytes();
    final name = file.name.toLowerCase();
    final ext = name.endsWith('.pdf')
        ? 'pdf'
        : name.endsWith('.png')
            ? 'png'
            : 'jpg';
    final folder = requestId == null ? 'dealer' : 'requests/$requestId';
    final path = '$uid/$folder/${DateTime.now().millisecondsSinceEpoch}.$ext';
    await db.storage.from(_docsBucket).uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: switch (ext) {
              'pdf' => 'application/pdf',
              'png' => 'image/png',
              _ => 'image/jpeg',
            },
            upsert: true,
          ),
        );
    return path;
  }

  /// Lien temporaire vers un document privé (10 minutes).
  static Future<String> documentUrl(String path) =>
      db.storage.from(_docsBucket).createSignedUrl(path, 600);

  // ------------------------------------------------------------- annonceur

  static Future<VehicleDealer?> myDealer() async {
    final r = await db.rpc('my_vehicle_dealer');
    if (r is! Map) return null;
    return VehicleDealer(Map<String, dynamic>.from(r));
  }

  static Future<VehicleDealer> saveDealer(Map<String, dynamic> values) async {
    final r = await db.rpc('vehicle_dealer_save', params: {'p': values});
    return VehicleDealer(Map<String, dynamic>.from(r as Map));
  }

  static Future<void> saveConditions(Map<String, dynamic> values) =>
      db.rpc('vehicle_dealer_save_conditions', params: {'p': values});

  static Future<List<Vehicle>> myVehicles() async {
    final rows = await db
        .from('vehicles')
        .select('*, vehicle_media(storage_path, sort_order)')
        .eq('dealer_id', uid ?? '')
        .order('created_at', ascending: false);
    return [
      for (final r in rows)
        Vehicle({
          ...r,
          'cover_path': _firstPhoto(r['vehicle_media']),
        })
    ];
  }

  static String? _firstPhoto(dynamic media) {
    if (media is! List || media.isEmpty) return null;
    final list = [for (final m in media) if (m is Map) m]
      ..sort((a, b) => _i(a['sort_order']).compareTo(_i(b['sort_order'])));
    return list.isEmpty ? null : '${list.first['storage_path']}';
  }

  /// Crée le véhicule (en brouillon) et rend son identifiant.
  static Future<String> createVehicle(Map<String, dynamic> values) async {
    final row = await db
        .from('vehicles')
        .insert({...values, 'dealer_id': uid})
        .select('id')
        .single();
    return '${row['id']}';
  }

  static Future<void> updateVehicle(String id, Map<String, dynamic> values) =>
      db.from('vehicles').update(values).eq('id', id);

  static Future<void> deleteVehicle(String id) =>
      db.from('vehicles').delete().eq('id', id);

  /// Soumet le véhicule : `en_revue` ou directement `publiee` selon le
  /// réglage de validation.
  static Future<String> submit(String id) async {
    final r = await db.rpc('vehicle_submit', params: {'p_vehicle': id});
    return '$r';
  }

  /// `retiree` ou `vendue`.
  static Future<void> setStatus(String id, String status) =>
      db.rpc('vehicle_set_status', params: {
        'p_vehicle': id,
        'p_status': status,
      });

  static Future<void> addPhoto(String vehicleId, XFile file, int sortOrder) async {
    final bytes = await file.readAsBytes();
    final ext = file.name.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
    final path = '$uid/$vehicleId/${DateTime.now().millisecondsSinceEpoch}.$ext';
    await db.storage.from(_photosBucket).uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: ext == 'png' ? 'image/png' : 'image/jpeg',
            upsert: true,
          ),
        );
    await db.from('vehicle_media').insert({
      'vehicle_id': vehicleId,
      'storage_path': path,
      'sort_order': sortOrder,
    });
  }

  static Future<void> removePhoto(String mediaId, String path) async {
    await db.from('vehicle_media').delete().eq('id', mediaId);
    try {
      await db.storage.from(_photosBucket).remove([path]);
    } catch (_) {
      // Le fichier orphelin ne gêne personne ; la ligne est déjà partie.
    }
  }

  // ------------------------------------------------------ offres annonceurs

  static Future<List<VehicleOffer>> offers() async {
    final rows = await db.rpc('vehicle_offers_for_me');
    final list = [
      for (final r in (rows as List))
        if (const ['dealer_plan', 'vehicle_boost'].contains((r as Map)['kind']))
          VehicleOffer(Map<String, dynamic>.from(r))
    ]..sort((a, b) => _i(a.raw['sort_order']).compareTo(_i(b.raw['sort_order'])));
    return list;
  }

  /// Initie le paiement d'une offre. Le montant est relu côté serveur.
  static Future<CheckoutSession> pay({
    required VehicleOffer offer,
    String? vehicleId,
    String provider = 'geniuspay',
  }) async {
    final res = await db.functions.invoke('create-payment', body: {
      'purpose': offer.isPlan ? 'dealer_plan' : 'vehicle_boost',
      'offer_code': offer.code,
      if (vehicleId != null) 'vehicle_id': vehicleId,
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
      data is Map && data['error'] != null
          ? '${data['error']}'
          : "Le paiement n'a pas pu être initié.",
    );
  }

  // --------------------------------------------------------- administration

  static Future<List<VehicleDealer>> adminDealers({String? status}) async {
    final rows = await db.rpc('admin_vehicle_dealers', params: {'p_status': status});
    return [
      for (final r in (rows as List)) VehicleDealer(Map<String, dynamic>.from(r as Map))
    ];
  }

  static Future<void> adminReviewDealer(String profileId, String status, {String? notes}) =>
      db.rpc('admin_review_vehicle_dealer', params: {
        'p_profile': profileId,
        'p_status': status,
        'p_notes': notes,
      });

  static Future<List<Vehicle>> adminPendingVehicles() async {
    final rows = await db
        .from('vehicles')
        .select('*, vehicle_media(storage_path, sort_order)')
        .eq('status', 'en_revue')
        .order('updated_at');
    return [
      for (final r in rows)
        Vehicle({...r, 'cover_path': _firstPhoto(r['vehicle_media'])})
    ];
  }

  static Future<void> adminReviewVehicle(String id, bool approve, {String? notes}) =>
      db.rpc('admin_review_vehicle', params: {
        'p_vehicle': id,
        'p_approve': approve,
        'p_notes': notes,
      });

  static Future<void> adminSuspendVehicle(String id, String notes) =>
      db.rpc('admin_suspend_vehicle', params: {'p_vehicle': id, 'p_notes': notes});

  /// Offre réglée hors application (espèces, Mobile Money direct).
  static Future<void> adminGrantOffer(String profileId, String code, {String? vehicleId}) =>
      db.rpc('admin_grant_vehicle_offer', params: {
        'p_profile': profileId,
        'p_code': code,
        'p_vehicle': vehicleId,
      });

  static Future<List<Vehicle>> dealerVehiclesForAdmin(String profileId) async {
    final rows = await db
        .from('vehicles')
        .select()
        .eq('dealer_id', profileId)
        .order('created_at', ascending: false);
    return [for (final r in rows) Vehicle(r)];
  }

  // ------------------------------------------------------------- erreurs

  /// Traduit les refus des fonctions SQL du module.
  static String error(Object e) {
    final s = e is PostgrestException ? e.message : '$e';
    const map = <String, String>{
      'DEALER_NOT_VALIDATED':
          'Ton compte annonceur doit être validé avant de publier.',
      'DEALER_UNKNOWN': 'Crée d\'abord ton espace annonceur.',
      'PHOTO_REQUIRED': 'Ajoute au moins une photo avant de publier.',
      'PHOTO_LIMIT': '12 photos au maximum par véhicule.',
      'QUOTA_REACHED':
          'Tu as atteint ton nombre de véhicules en ligne. Prends un abonnement '
              'ou retire un véhicule.',
      'VEHICLE_STATUS': 'Cette action n\'est pas possible dans l\'état actuel du véhicule.',
      'VEHICLE_UNKNOWN': 'Véhicule introuvable.',
      'VEHICLE_CLOSED': 'Ce véhicule n\'est plus disponible.',
      'VEHICLE_OWN': 'C\'est ton propre véhicule.',
      'VEHICLE_BUSY': 'Le véhicule est déjà réservé sur ces dates.',
      'NOT_FOR_RENT': 'Ce véhicule n\'est pas proposé à la location.',
      'NOT_FOR_SALE': 'Ce véhicule n\'est pas à vendre.',
      'DATES_INVALID': 'Vérifie les dates.',
      'DATE_PAST': 'La date de début est déjà passée.',
      'DAYS_TOO_FEW': 'Durée trop courte pour ce véhicule.',
      'DAYS_TOO_MANY': 'Durée trop longue pour ce véhicule.',
      'NO_DRIVER_OPTION': 'Ce véhicule ne se loue pas avec chauffeur.',
      'NO_SELF_DRIVE_OPTION': 'Ce véhicule ne se loue pas sans chauffeur.',
      'REQUEST_PENDING': 'Tu as déjà une demande en cours pour ce véhicule.',
      'REQUEST_UNKNOWN': 'Demande introuvable.',
      'REQUEST_ALREADY_HANDLED': 'Cette demande a déjà été traitée.',
      'REQUEST_NOT_CANCELLABLE': 'Cette demande ne peut plus être annulée.',
      'REQUEST_STATUS': 'Action impossible à ce stade de la demande.',
      'TRANSITION_INVALID': 'Action impossible à ce stade de la demande.',
      'EXTENSION_PENDING': 'Une demande de prolongation est déjà en attente.',
      'NO_EXTENSION_PENDING': 'Aucune prolongation en attente.',
      'DAYS_INVALID': 'Entre 1 et 30 jours.',
      'PHONE_REQUIRED': 'Renseigne ton numéro dans Mon compte avant de continuer.',
      'CITY_REQUIRED': 'Indique ta ville.',
      'FORBIDDEN': 'Action réservée à l\'administration.',
      'OFFER_UNKNOWN': 'Offre introuvable.',
    };
    for (final entry in map.entries) {
      if (s.contains(entry.key)) return entry.value;
    }
    if (e is PostgrestException) return humanError(e);
    return s.replaceFirst('Exception: ', '');
  }
}
