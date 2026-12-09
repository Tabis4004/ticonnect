-- =====================================================================
-- 73_vehicles.sql — Véhicules : vente et location, en mise en relation
--
-- Repris du module « Location » de Tibus Ride, adapté aux principes de
-- TiConnect.
--
-- CE QUE L'APPLICATION FAIT
--   Des annonceurs (particuliers, concessionnaires, loueurs) publient des
--   véhicules à vendre et/ou à louer. Un client demande une location
--   (dates, avec ou sans chauffeur) ou fait une demande d'achat (avec ou
--   sans offre de prix). L'annonceur accepte ou refuse ; la suite se règle
--   entre eux.
--
-- CE QUE L'APPLICATION NE FAIT PAS
--   Elle n'encaisse ni le prix de vente, ni la location, ni la caution, et
--   ne prend aucune commission — même raisonnement que pour les ouvriers
--   (README, « Trois décisions de conception ») : sans encaissement, une
--   commission serait déclarative. Les montants affichés sont des
--   estimations ; la pénalité de retard est calculée à titre indicatif.
--
-- CE QUI EST PAYANT, ET POUR QUI
--   Seuls les annonceurs paient :
--     · un abonnement (`dealer_plan`) qui relève leur quota de véhicules
--       en ligne au-delà du quota gratuit ;
--     · une mise en avant (`vehicle_boost`) qui place un véhicule en tête
--       des résultats pour une durée donnée.
--   Les tarifs sont dans `vehicle_offers`, par pays, modifiables sans
--   republier. Le montant est relu côté serveur, jamais transmis par le
--   téléphone. Seul le rôle de service (webhook) ou un superadmin (paiement
--   reçu hors application) accorde un droit.
--
-- CORRECTION PAR RAPPORT À TIBUS RIDE
--   Dans Tibus, la confirmation par le partenaire ne revérifiait pas les
--   dates : deux demandes en attente sur la même période pouvaient être
--   acceptées toutes les deux. Ici, l'acceptation verrouille le véhicule,
--   revérifie le chevauchement, et refuse automatiquement les autres
--   demandes en attente sur la même période.
-- =====================================================================


-- =====================================================================
-- 1. LES ANNONCEURS
-- =====================================================================
create table public.vehicle_dealers (
  profile_id     uuid primary key references public.profiles(id) on delete cascade,
  kind           text not null default 'particulier'
                 check (kind in ('particulier', 'concessionnaire', 'loueur')),
  business_name  text not null check (length(btrim(business_name)) >= 2),
  description    text,
  logo_url       text,

  -- Fermés à la lecture directe : servis par vehicle_dealer_contact().
  phone          text not null,
  whatsapp       text,
  address        text,

  country_code   text not null,
  city           text not null,

  -- [{ "type": "rccm" | "piece_identite" | ..., "path": "<uid>/dealer/..." }]
  documents      jsonb not null default '[]'::jsonb,

  status         text not null default 'en_attente'
                 check (status in ('en_attente', 'valide', 'refuse', 'suspendu')),
  admin_notes    text,
  reviewed_at    timestamptz,
  reviewed_by    uuid references public.profiles(id) on delete set null,

  -- Conditions de location, affichées au client.
  late_fee_hour     numeric(12,0) check (late_fee_hour is null or late_fee_hour >= 0),
  late_grace_min    integer not null default 60 check (late_grace_min between 0 and 1440),
  km_per_day        integer check (km_per_day is null or km_per_day > 0),
  extra_km_price    numeric(12,0) check (extra_km_price is null or extra_km_price >= 0),
  fuel_policy       text check (fuel_policy is null or fuel_policy in
                      ('plein_a_plein', 'niveau_identique', 'inclus', 'a_la_charge_du_client')),
  rental_conditions text,

  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create index vehicle_dealers_status_idx on public.vehicle_dealers (status, created_at desc);

create trigger vehicle_dealers_touch before update on public.vehicle_dealers
  for each row execute function public.set_updated_at();


-- =====================================================================
-- 2. LES VÉHICULES
-- =====================================================================
create table public.vehicles (
  id               uuid primary key default gen_random_uuid(),
  dealer_id        uuid not null references public.vehicle_dealers(profile_id) on delete cascade,

  title            text not null check (length(btrim(title)) >= 3),
  description      text,
  vehicle_type     text not null check (vehicle_type in
                     ('voiture', 'suv', 'pickup', 'minibus', 'bus',
                      'fourgonnette', 'camion', 'moto', 'tricycle')),
  brand            text not null,
  model            text not null,
  year             smallint check (year is null or year between 1950 and 2100),
  color            text,
  condition        text not null default 'occasion' check (condition in ('neuf', 'occasion')),
  mileage_km       integer check (mileage_km is null or mileage_km >= 0),
  fuel             text check (fuel is null or fuel in ('essence', 'diesel', 'hybride', 'electrique', 'gpl')),
  transmission     text check (transmission is null or transmission in ('manuelle', 'automatique')),
  seats            smallint check (seats is null or seats between 1 and 100),
  air_conditioning boolean not null default false,
  plate            text,

  country_code     text not null,
  city             text not null,
  neighborhood     text,
  currency         text not null default 'XOF',

  -- Vente
  for_sale         boolean not null default false,
  sale_price       numeric(14,0) check (sale_price is null or sale_price > 0),
  price_negotiable boolean not null default true,

  -- Location
  for_rent              boolean not null default false,
  self_drive            boolean not null default false,
  with_driver           boolean not null default false,
  rent_day_price        numeric(12,0) check (rent_day_price is null or rent_day_price > 0),
  rent_day_driver_price numeric(12,0) check (rent_day_driver_price is null or rent_day_driver_price > 0),
  deposit               numeric(12,0) not null default 0 check (deposit >= 0),
  min_days              smallint not null default 1  check (min_days between 1 and 365),
  max_days              smallint not null default 90 check (max_days between 1 and 365),

  -- Cycle de vie : modifié uniquement par les fonctions ci-dessous.
  status           text not null default 'brouillon' check (status in
                     ('brouillon', 'en_revue', 'publiee', 'refusee',
                      'suspendue', 'retiree', 'vendue', 'expiree')),
  review_notes     text,
  reviewed_at      timestamptz,
  reviewed_by      uuid references public.profiles(id) on delete set null,
  boosted_until    timestamptz,
  views_count      integer not null default 0,
  contacts_count   integer not null default 0,
  requests_count   integer not null default 0,
  published_at     timestamptz,
  expires_at       timestamptz,

  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),

  constraint vehicles_has_deal   check (for_sale or for_rent),
  constraint vehicles_sale_price check (not for_sale or sale_price is not null),
  constraint vehicles_rent_mode  check (not for_rent or (
                                   (self_drive  and rent_day_price        is not null) or
                                   (with_driver and rent_day_driver_price is not null))),
  constraint vehicles_days       check (min_days <= max_days)
);

create index vehicles_browse_idx on public.vehicles (country_code, status, published_at desc);
create index vehicles_city_idx   on public.vehicles (country_code, city, status);
create index vehicles_dealer_idx on public.vehicles (dealer_id, created_at desc);
create index vehicles_boost_idx  on public.vehicles (boosted_until) where boosted_until is not null;

create trigger vehicles_touch before update on public.vehicles
  for each row execute function public.set_updated_at();


-- =====================================================================
-- 3. LES PHOTOS (bucket public `vehicle-photos`, dossier = uid du vendeur)
-- =====================================================================
create table public.vehicle_media (
  id           uuid primary key default gen_random_uuid(),
  vehicle_id   uuid not null references public.vehicles(id) on delete cascade,
  storage_path text not null,
  sort_order   smallint not null default 0,
  created_at   timestamptz not null default now()
);

create index vehicle_media_vehicle_idx on public.vehicle_media (vehicle_id, sort_order);

create or replace function public.vehicle_media_limit()
returns trigger language plpgsql set search_path to 'public' as $$
begin
  if (select count(*) from public.vehicle_media where vehicle_id = new.vehicle_id) >= 12 then
    raise exception 'PHOTO_LIMIT';
  end if;
  return new;
end $$;

create trigger vehicle_media_limit before insert on public.vehicle_media
  for each row execute function public.vehicle_media_limit();


-- =====================================================================
-- 4. LES DEMANDES (location ou achat)
-- =====================================================================
create sequence public.vehicle_request_seq;

create table public.vehicle_requests (
  id               uuid primary key default gen_random_uuid(),
  reference        text not null unique,
  vehicle_id       uuid not null references public.vehicles(id) on delete cascade,
  dealer_id        uuid not null references public.vehicle_dealers(profile_id) on delete cascade,
  client_id        uuid not null references public.profiles(id) on delete cascade,
  kind             text not null check (kind in ('location', 'achat')),

  -- Location
  start_date       date,
  end_date         date,
  days             integer,
  with_driver      boolean,
  pickup_address   text,
  unit_price       numeric(12,0),
  total_estimate   numeric(14,0),
  deposit          numeric(12,0),

  -- Achat
  offer_price      numeric(14,0) check (offer_price is null or offer_price > 0),

  currency         text not null default 'XOF',
  phone            text,
  message          text,

  status           text not null default 'en_attente' check (status in
                     ('en_attente', 'acceptee', 'refusee', 'annulee', 'en_cours', 'terminee')),
  dealer_note      text,
  responded_at     timestamptz,

  -- Pièces du locataire : [{ "type": "permis" | "piece_identite", "path": ... }]
  client_documents jsonb not null default '[]'::jsonb,
  -- État des lieux : { "dealer": {...}, "client": {...} } au départ et au retour.
  checkout         jsonb,
  checkin          jsonb,

  extension_days   integer,
  extension_status text check (extension_status is null or extension_status in
                     ('en_attente', 'acceptee', 'refusee')),
  returned_at      timestamptz,
  late_hours       integer,
  late_fee_estimate numeric(12,0),

  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),

  constraint vehicle_requests_location check (kind <> 'location' or (
    start_date is not null and end_date is not null and end_date >= start_date
    and with_driver is not null))
);

create index vehicle_requests_vehicle_idx on public.vehicle_requests (vehicle_id, status);
create index vehicle_requests_client_idx  on public.vehicle_requests (client_id, created_at desc);
create index vehicle_requests_dealer_idx  on public.vehicle_requests (dealer_id, created_at desc);

create trigger vehicle_requests_touch before update on public.vehicle_requests
  for each row execute function public.set_updated_at();


-- =====================================================================
-- 5. LES MISES EN RELATION (indicateur clé, comme contact_unlocks)
-- =====================================================================
create table public.vehicle_contacts (
  vehicle_id uuid not null references public.vehicles(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (vehicle_id, profile_id)
);

create index vehicle_contacts_profile_idx on public.vehicle_contacts (profile_id);


-- =====================================================================
-- 6. CE QUE PAIENT LES ANNONCEURS
-- =====================================================================
create table public.vehicle_offers (
  code          text not null,
  country_code  text not null default 'XX',   -- 'XX' = tarif par défaut
  kind          text not null check (kind in ('dealer_plan', 'vehicle_boost')),
  label         text not null,
  description   text,
  amount        numeric(12,0) not null check (amount > 0),
  currency      text not null default 'XOF',
  duration_days integer not null check (duration_days between 1 and 366),
  -- Abonnements seulement : nombre de véhicules en ligne. Nul = illimité.
  vehicle_quota integer check (vehicle_quota is null or vehicle_quota > 0),
  is_active     boolean not null default true,
  sort_order    smallint not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  primary key (code, country_code)
);

create trigger vehicle_offers_touch before update on public.vehicle_offers
  for each row execute function public.set_updated_at();

create table public.vehicle_dealer_plans (
  id            uuid primary key default gen_random_uuid(),
  profile_id    uuid not null references public.vehicle_dealers(profile_id) on delete cascade,
  offer_code    text not null,
  label         text not null,
  vehicle_quota integer,
  starts_at     timestamptz not null,
  expires_at    timestamptz not null,
  granted_by    text not null check (granted_by in ('payment', 'admin')),
  payment_id    uuid unique references public.payments(id) on delete set null,
  created_at    timestamptz not null default now()
);

create index vehicle_dealer_plans_profile_idx on public.vehicle_dealer_plans (profile_id, expires_at desc);

create table public.vehicle_boosts (
  id          uuid primary key default gen_random_uuid(),
  vehicle_id  uuid not null references public.vehicles(id) on delete cascade,
  profile_id  uuid not null references public.profiles(id) on delete cascade,
  offer_code  text not null,
  starts_at   timestamptz not null,
  ends_at     timestamptz not null,
  granted_by  text not null check (granted_by in ('payment', 'admin')),
  payment_id  uuid unique references public.payments(id) on delete set null,
  created_at  timestamptz not null default now()
);

create index vehicle_boosts_vehicle_idx on public.vehicle_boosts (vehicle_id, ends_at desc);
create index vehicle_boosts_profile_idx on public.vehicle_boosts (profile_id);


-- =====================================================================
-- 7. DROITS ET POLITIQUES
-- =====================================================================
revoke all on public.vehicle_dealers, public.vehicles, public.vehicle_media,
              public.vehicle_requests, public.vehicle_contacts, public.vehicle_offers,
              public.vehicle_dealer_plans, public.vehicle_boosts
  from anon, authenticated;

-- Annonceurs : fiche publique sans téléphone, adresse, documents ni notes.
-- Toute écriture passe par vehicle_dealer_save().
grant select (profile_id, kind, business_name, description, logo_url,
              country_code, city, status,
              late_fee_hour, late_grace_min, km_per_day, extra_km_price,
              fuel_policy, rental_conditions, created_at)
  on public.vehicle_dealers to anon, authenticated;

-- Véhicules : lecture entière (les lignes sont filtrées par la RLS) ;
-- écriture limitée aux colonnes de saisie. Statut, mise en avant,
-- compteurs et revue ne se modifient que par les fonctions.
grant select on public.vehicles to anon, authenticated;
grant insert (dealer_id, title, description, vehicle_type, brand, model, year, color,
              condition, mileage_km, fuel, transmission, seats, air_conditioning, plate,
              country_code, city, neighborhood, currency,
              for_sale, sale_price, price_negotiable,
              for_rent, self_drive, with_driver, rent_day_price, rent_day_driver_price,
              deposit, min_days, max_days)
  on public.vehicles to authenticated;
grant update (title, description, vehicle_type, brand, model, year, color,
              condition, mileage_km, fuel, transmission, seats, air_conditioning, plate,
              country_code, city, neighborhood, currency,
              for_sale, sale_price, price_negotiable,
              for_rent, self_drive, with_driver, rent_day_price, rent_day_driver_price,
              deposit, min_days, max_days)
  on public.vehicles to authenticated;
grant delete on public.vehicles to authenticated;

grant select on public.vehicle_media to anon, authenticated;
grant insert, update, delete on public.vehicle_media to authenticated;

grant select on public.vehicle_requests     to authenticated;
grant select on public.vehicle_contacts     to authenticated;
grant select on public.vehicle_offers       to anon, authenticated;
grant insert, update, delete on public.vehicle_offers to authenticated;
grant select on public.vehicle_dealer_plans to authenticated;
grant select on public.vehicle_boosts       to authenticated;

alter table public.vehicle_dealers      enable row level security;
alter table public.vehicles             enable row level security;
alter table public.vehicle_media        enable row level security;
alter table public.vehicle_requests     enable row level security;
alter table public.vehicle_contacts     enable row level security;
alter table public.vehicle_offers       enable row level security;
alter table public.vehicle_dealer_plans enable row level security;
alter table public.vehicle_boosts       enable row level security;

create policy vehicle_dealers_read on public.vehicle_dealers
  for select using (status = 'valide' or profile_id = (select auth.uid()) or (select public.is_admin()));

create policy vehicles_read on public.vehicles
  for select using (
    (status = 'publiee' and (expires_at is null or expires_at > now()))
    or dealer_id = (select auth.uid())
    or (select public.is_admin()));

create policy vehicles_insert_own on public.vehicles
  for insert to authenticated
  with check (dealer_id = (select auth.uid()));

create policy vehicles_update_own on public.vehicles
  for update to authenticated
  using (dealer_id = (select auth.uid()) or (select public.can_moderate()))
  with check (dealer_id = (select auth.uid()) or (select public.can_moderate()));

create policy vehicles_delete_own on public.vehicles
  for delete to authenticated
  using ((dealer_id = (select auth.uid())
          and status in ('brouillon', 'refusee', 'retiree', 'expiree'))
         or (select public.can_moderate()));

create policy vehicle_media_read on public.vehicle_media
  for select using (exists (
    select 1 from public.vehicles v
     where v.id = vehicle_id
       and ((v.status = 'publiee' and (v.expires_at is null or v.expires_at > now()))
            or v.dealer_id = (select auth.uid()) or (select public.is_admin()))));

create policy vehicle_media_write_own on public.vehicle_media
  for all to authenticated
  using (exists (select 1 from public.vehicles v
                  where v.id = vehicle_id
                    and (v.dealer_id = (select auth.uid()) or (select public.can_moderate()))))
  with check (exists (select 1 from public.vehicles v
                       where v.id = vehicle_id
                         and (v.dealer_id = (select auth.uid()) or (select public.can_moderate()))));

create policy vehicle_requests_read on public.vehicle_requests
  for select using (client_id = (select auth.uid()) or dealer_id = (select auth.uid())
                    or (select public.is_admin()));

create policy vehicle_contacts_read on public.vehicle_contacts
  for select using (profile_id = (select auth.uid()) or (select public.is_admin())
                    or exists (select 1 from public.vehicles v
                                where v.id = vehicle_id and v.dealer_id = (select auth.uid())));

create policy vehicle_offers_read on public.vehicle_offers
  for select using (is_active or (select public.is_admin()));

create policy vehicle_offers_write on public.vehicle_offers
  for all to authenticated
  using ((select public.is_superadmin())) with check ((select public.is_superadmin()));

create policy vehicle_dealer_plans_read on public.vehicle_dealer_plans
  for select using (profile_id = (select auth.uid()) or (select public.is_admin()));

create policy vehicle_boosts_read on public.vehicle_boosts
  for select using (profile_id = (select auth.uid()) or (select public.is_admin()));


-- =====================================================================
-- 8. STOCKAGE
--   vehicle-photos     public : <uid>/<vehicle_id>/<fichier>
--   vehicle-documents  privé  : <uid>/dealer/<fichier>
--                              <uid>/requests/<request_id>/<fichier>
--   Un document rangé sous requests/<id> est lisible par les deux parties
--   de la demande ; le reste, par son propriétaire et l'administration.
-- =====================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('vehicle-photos', 'vehicle-photos', true, 5242880,
        array['image/jpeg', 'image/png', 'image/webp']),
       ('vehicle-documents', 'vehicle-documents', false, 10485760,
        array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do nothing;

create policy "vehicle-photos_write_own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'vehicle-photos'
              and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "vehicle-photos_update_own" on storage.objects
  for update to authenticated
  using (bucket_id = 'vehicle-photos'
         and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "vehicle-photos_delete_own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'vehicle-photos'
         and ((storage.foldername(name))[1] = (select auth.uid())::text
              or (select public.can_moderate())));

create policy "vehicle-documents_write_own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'vehicle-documents'
              and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "vehicle-documents_delete_own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'vehicle-documents'
         and ((storage.foldername(name))[1] = (select auth.uid())::text
              or (select public.is_admin())));
create policy "vehicle-documents_read" on storage.objects
  for select to authenticated
  using (bucket_id = 'vehicle-documents' and (
           (storage.foldername(name))[1] = (select auth.uid())::text
           or (select public.is_admin())
           or ((storage.foldername(name))[2] = 'requests'
               and exists (select 1 from public.vehicle_requests r
                            where r.id::text = (storage.foldername(name))[3]
                              and (select auth.uid()) in (r.client_id, r.dealer_id)))));


-- =====================================================================
-- 9. RÉGLAGES (tableau de bord admin, sans republication)
-- =====================================================================
insert into public.app_settings (key, value, description, control, label,
                                 group_name, sort_order, is_visible)
values
  ('vehicles_enabled', 'false'::jsonb,
   'Affiche le module Véhicules dans l''application. Laisser éteint tant que '
   'les premiers annonceurs n''ont pas publié : une rubrique vide fait fuir.',
   'switch', 'Module Véhicules', 'Véhicules', 10, true),
  ('vehicles_dealer_review', 'true'::jsonb,
   'Un nouvel annonceur doit être validé par l''administration avant de '
   'pouvoir publier.',
   'switch', 'Valider les annonceurs', 'Véhicules', 20, true),
  ('vehicles_review_required', 'true'::jsonb,
   'Chaque véhicule soumis passe par l''administration avant d''être en ligne.',
   'switch', 'Valider chaque véhicule', 'Véhicules', 30, true),
  ('vehicles_free_quota', '3'::jsonb,
   'Nombre de véhicules qu''un annonceur peut avoir en ligne sans abonnement.',
   'number', 'Quota gratuit', 'Véhicules', 40, true),
  ('vehicles_listing_days', '60'::jsonb,
   'Durée de vie d''une annonce de véhicule avant expiration.',
   'number', 'Durée d''une annonce', 'Véhicules', 50, true)
on conflict (key) do nothing;

update public.app_settings set min_value = 0, max_value = 100, step = 1, suffix = 'véhicules'
 where key = 'vehicles_free_quota';
update public.app_settings set min_value = 7, max_value = 365, step = 1, suffix = 'jours'
 where key = 'vehicles_listing_days';


-- =====================================================================
-- 10. TARIFS DE DÉPART (modifiables ; 'XX' = tous pays sans tarif propre)
-- =====================================================================
insert into public.vehicle_offers
  (code, country_code, kind, label, description, amount, currency, duration_days, vehicle_quota, sort_order)
values
  ('annonceur_essentiel', 'XX', 'dealer_plan', 'Essentiel',
   'Jusqu''à 10 véhicules en ligne pendant 30 jours', 5000, 'XOF', 30, 10, 10),
  ('annonceur_pro', 'XX', 'dealer_plan', 'Pro',
   'Jusqu''à 30 véhicules en ligne pendant 30 jours', 12000, 'XOF', 30, 30, 20),
  ('annonceur_illimite', 'XX', 'dealer_plan', 'Illimité',
   'Véhicules en ligne sans limite pendant 30 jours', 25000, 'XOF', 30, null, 30),
  ('une_7j', 'XX', 'vehicle_boost', 'À la une — 7 jours',
   'Le véhicule passe en tête des résultats pendant 7 jours', 1500, 'XOF', 7, null, 40),
  ('une_30j', 'XX', 'vehicle_boost', 'À la une — 30 jours',
   'Le véhicule passe en tête des résultats pendant 30 jours', 5000, 'XOF', 30, null, 50)
on conflict (code, country_code) do nothing;


-- =====================================================================
-- 11. OUTILS INTERNES
-- =====================================================================
create or replace function public.vehicles_notify(
  p_profile uuid, p_kind text, p_title text, p_body text, p_payload jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if p_profile is null then return; end if;
  insert into public.notifications (profile_id, kind, title, body, payload)
  values (p_profile, p_kind, p_title, p_body, coalesce(p_payload, '{}'::jsonb));
exception when others then
  -- Une notification est un confort : elle ne doit jamais annuler l'action.
  null;
end $$;

create or replace function public.vehicles_notify_moderators(p_title text, p_body text, p_payload jsonb)
returns void language plpgsql security definer set search_path to 'public' as $$
declare a record;
begin
  for a in select profile_id from public.admins where role in ('superadmin', 'moderateur') loop
    perform public.vehicles_notify(a.profile_id, 'vehicle_admin', p_title, p_body, p_payload);
  end loop;
end $$;

-- Quota de véhicules en ligne (en revue + publiés). Nul = illimité.
create or replace function public.vehicle_dealer_quota(p_profile uuid)
returns integer language sql stable security definer set search_path to 'public' as $$
  select case
    when exists (select 1 from public.vehicle_dealer_plans p
                  where p.profile_id = p_profile and p.expires_at > now()
                    and p.vehicle_quota is null)
      then null
    else greatest(
      coalesce((select max(p.vehicle_quota) from public.vehicle_dealer_plans p
                 where p.profile_id = p_profile and p.expires_at > now()), 0),
      coalesce((public.app_setting('vehicles_free_quota', '3'::jsonb) #>> '{}')::int, 3))
  end;
$$;

-- Le véhicule est-il déjà pris sur la période ?
create or replace function public.vehicle_is_busy(
  p_vehicle uuid, p_start date, p_end date, p_except uuid default null)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (
    select 1 from public.vehicle_requests r
     where r.vehicle_id = p_vehicle and r.kind = 'location'
       and r.status in ('acceptee', 'en_cours')
       and (p_except is null or r.id <> p_except)
       and r.start_date <= p_end and r.end_date >= p_start);
$$;


-- =====================================================================
-- 12. ANNONCEUR
-- =====================================================================
create or replace function public.vehicle_dealer_save(p jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_me    uuid := auth.uid();
  v_auto  boolean;
  v_new   text;
  v_prof  public.profiles;
  v_phone text;
  r       public.vehicle_dealers;
  v_old   text;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_prof from public.profiles where id = v_me;
  if v_prof.is_suspended then raise exception 'ACCOUNT_SUSPENDED'; end if;

  v_auto := not coalesce((public.app_setting('vehicles_dealer_review', 'true'::jsonb))::text::boolean, true);
  v_new  := case when v_auto then 'valide' else 'en_attente' end;
  v_phone := coalesce(nullif(btrim(p->>'phone'), ''),
                      (select cd.phone from public.contact_details cd where cd.profile_id = v_me));
  if v_phone is null then raise exception 'PHONE_REQUIRED'; end if;

  if coalesce(nullif(btrim(p->>'city'), ''), v_prof.city) is null then raise exception 'CITY_REQUIRED'; end if;

  select d.status into v_old from public.vehicle_dealers d where d.profile_id = v_me;

  insert into public.vehicle_dealers as d
    (profile_id, kind, business_name, description, logo_url, phone, whatsapp, address,
     country_code, city, documents, status)
  values
    (v_me,
     coalesce(nullif(p->>'kind', ''), 'particulier'),
     coalesce(nullif(btrim(p->>'business_name'), ''), v_prof.full_name),
     nullif(btrim(coalesce(p->>'description', '')), ''),
     nullif(btrim(coalesce(p->>'logo_url', '')), ''),
     v_phone,
     nullif(btrim(coalesce(p->>'whatsapp', '')), ''),
     nullif(btrim(coalesce(p->>'address', '')), ''),
     upper(coalesce(nullif(p->>'country_code', ''), v_prof.country_code)),
     coalesce(nullif(btrim(p->>'city'), ''), v_prof.city),
     coalesce(p->'documents', '[]'::jsonb),
     v_new)
  on conflict (profile_id) do update set
     kind          = excluded.kind,
     business_name = excluded.business_name,
     description   = excluded.description,
     logo_url      = excluded.logo_url,
     phone         = excluded.phone,
     whatsapp      = excluded.whatsapp,
     address       = excluded.address,
     country_code  = excluded.country_code,
     city          = excluded.city,
     documents     = case when p ? 'documents' then excluded.documents else d.documents end,
     -- Un annonceur refusé qui corrige son dossier repasse en attente.
     status        = case when d.status = 'refuse' then v_new else d.status end
  returning * into r;

  -- Prévenir la modération à la première inscription et au dépôt d'un
  -- dossier corrigé, pas à chaque retouche de la fiche.
  if r.status = 'en_attente' and (v_old is null or v_old = 'refuse') then
    perform public.vehicles_notify_moderators(
      'Annonceur à valider',
      r.business_name || ' (' || r.kind || ', ' || r.city || ') attend sa validation.',
      jsonb_build_object('route', 'admin_vehicle_dealers', 'profile_id', r.profile_id));
  end if;

  return to_jsonb(r);
end $$;

create or replace function public.vehicle_dealer_save_conditions(p jsonb)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  update public.vehicle_dealers set
    late_fee_hour     = nullif(p->>'late_fee_hour', '')::numeric,
    late_grace_min    = coalesce(nullif(p->>'late_grace_min', '')::int, 60),
    km_per_day        = nullif(p->>'km_per_day', '')::int,
    extra_km_price    = nullif(p->>'extra_km_price', '')::numeric,
    fuel_policy       = nullif(p->>'fuel_policy', ''),
    rental_conditions = nullif(btrim(coalesce(p->>'rental_conditions', '')), '')
  where profile_id = auth.uid();
  if not found then raise exception 'DEALER_UNKNOWN'; end if;
end $$;

-- Tout ce que l'espace annonceur affiche en une requête.
create or replace function public.my_vehicle_dealer()
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select case when d.profile_id is null then null else
    to_jsonb(d) || jsonb_build_object(
      'quota',        public.vehicle_dealer_quota(d.profile_id),
      'active_count', (select count(*) from public.vehicles v
                        where v.dealer_id = d.profile_id and v.status in ('en_revue', 'publiee')),
      'pending_requests', (select count(*) from public.vehicle_requests r
                            where r.dealer_id = d.profile_id and r.status = 'en_attente'),
      'plan', (select to_jsonb(p) from public.vehicle_dealer_plans p
                where p.profile_id = d.profile_id and p.expires_at > now()
                order by p.vehicle_quota is null desc, p.vehicle_quota desc, p.expires_at desc
                limit 1))
  end
  from (select auth.uid() as uid) me
  left join public.vehicle_dealers d on d.profile_id = me.uid;
$$;

create or replace function public.admin_vehicle_dealers(p_status text default null)
returns setof jsonb language sql stable security definer set search_path to 'public' as $$
  select to_jsonb(d) || jsonb_build_object(
           'full_name', pr.full_name,
           'vehicles',  (select count(*) from public.vehicles v where v.dealer_id = d.profile_id),
           'online',    (select count(*) from public.vehicles v
                          where v.dealer_id = d.profile_id and v.status = 'publiee'),
           'quota',     public.vehicle_dealer_quota(d.profile_id))
    from public.vehicle_dealers d
    join public.profiles pr on pr.id = d.profile_id
   where public.is_admin() and (p_status is null or d.status = p_status)
   order by (d.status = 'en_attente') desc, d.created_at desc;
$$;

create or replace function public.admin_review_vehicle_dealer(p_profile uuid, p_status text, p_notes text default null)
returns void language plpgsql security definer set search_path to 'public' as $$
declare r public.vehicle_dealers;
begin
  if not public.can_moderate() then raise exception 'FORBIDDEN'; end if;
  if p_status not in ('valide', 'refuse', 'suspendu', 'en_attente') then raise exception 'STATUS_UNKNOWN'; end if;

  update public.vehicle_dealers
     set status = p_status, admin_notes = nullif(btrim(coalesce(p_notes, '')), ''),
         reviewed_at = now(), reviewed_by = auth.uid()
   where profile_id = p_profile
  returning * into r;
  if r.profile_id is null then raise exception 'DEALER_UNKNOWN'; end if;

  -- Un annonceur suspendu disparaît des résultats avec ses véhicules.
  if p_status in ('suspendu', 'refuse') then
    update public.vehicles set status = 'suspendue'
     where dealer_id = p_profile and status in ('en_revue', 'publiee');
  end if;

  perform public.vehicles_notify(p_profile, 'vehicle_dealer',
    case p_status when 'valide' then 'Compte annonceur validé'
                  when 'refuse' then 'Compte annonceur refusé'
                  when 'suspendu' then 'Compte annonceur suspendu'
                  else 'Compte annonceur en attente' end,
    case p_status when 'valide' then 'Vous pouvez maintenant publier vos véhicules.'
                  else coalesce(r.admin_notes, 'Consultez votre espace annonceur.') end,
    jsonb_build_object('route', 'vehicle_dealer'));
end $$;


-- =====================================================================
-- 13. CYCLE DE VIE D'UN VÉHICULE
-- =====================================================================
create or replace function public.vehicle_submit(p_vehicle uuid)
returns text language plpgsql security definer set search_path to 'public' as $$
declare
  v      public.vehicles;
  d      public.vehicle_dealers;
  q      integer;
  n      integer;
  review boolean;
  days   integer;
  st     text;
begin
  select * into v from public.vehicles where id = p_vehicle for update;
  if v.id is null or v.dealer_id <> auth.uid() then raise exception 'VEHICLE_UNKNOWN'; end if;
  if v.status not in ('brouillon', 'refusee', 'retiree', 'expiree') then
    raise exception 'VEHICLE_STATUS';
  end if;

  select * into d from public.vehicle_dealers where profile_id = v.dealer_id;
  if d.status <> 'valide' then raise exception 'DEALER_NOT_VALIDATED'; end if;

  if not exists (select 1 from public.vehicle_media m where m.vehicle_id = v.id) then
    raise exception 'PHOTO_REQUIRED';
  end if;

  q := public.vehicle_dealer_quota(v.dealer_id);
  select count(*) into n from public.vehicles x
   where x.dealer_id = v.dealer_id and x.status in ('en_revue', 'publiee') and x.id <> v.id;
  if q is not null and n >= q then raise exception 'QUOTA_REACHED'; end if;

  review := coalesce((public.app_setting('vehicles_review_required', 'true'::jsonb))::text::boolean, true);
  days   := coalesce((public.app_setting('vehicles_listing_days', '60'::jsonb) #>> '{}')::int, 60);
  st     := case when review then 'en_revue' else 'publiee' end;

  update public.vehicles
     set status       = st,
         review_notes = null,
         published_at = case when review then published_at else now() end,
         expires_at   = case when review then expires_at else now() + make_interval(days => days) end
   where id = v.id;

  if review then
    perform public.vehicles_notify_moderators(
      'Véhicule à valider', v.title || ' — ' || d.business_name,
      jsonb_build_object('route', 'admin_vehicles', 'vehicle_id', v.id));
  end if;

  return st;
end $$;

create or replace function public.admin_review_vehicle(p_vehicle uuid, p_approve boolean, p_notes text default null)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v public.vehicles; days integer;
begin
  if not public.can_moderate() then raise exception 'FORBIDDEN'; end if;
  days := coalesce((public.app_setting('vehicles_listing_days', '60'::jsonb) #>> '{}')::int, 60);

  update public.vehicles
     set status       = case when p_approve then 'publiee' else 'refusee' end,
         review_notes = nullif(btrim(coalesce(p_notes, '')), ''),
         reviewed_at  = now(),
         reviewed_by  = auth.uid(),
         published_at = case when p_approve then now() else published_at end,
         expires_at   = case when p_approve then now() + make_interval(days => days) else expires_at end
   where id = p_vehicle and status in ('en_revue', 'suspendue', 'refusee')
  returning * into v;
  if v.id is null then raise exception 'VEHICLE_STATUS'; end if;

  perform public.vehicles_notify(v.dealer_id, 'vehicle_review',
    case when p_approve then 'Véhicule en ligne' else 'Véhicule refusé' end,
    v.title || case when p_approve then ' est visible par les clients.'
                    else coalesce(' — ' || v.review_notes, '') end,
    jsonb_build_object('route', 'vehicle', 'vehicle_id', v.id));
end $$;

create or replace function public.admin_suspend_vehicle(p_vehicle uuid, p_notes text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v public.vehicles;
begin
  if not public.can_moderate() then raise exception 'FORBIDDEN'; end if;
  update public.vehicles
     set status = 'suspendue', review_notes = nullif(btrim(coalesce(p_notes, '')), ''),
         reviewed_at = now(), reviewed_by = auth.uid()
   where id = p_vehicle
  returning * into v;
  if v.id is null then raise exception 'VEHICLE_UNKNOWN'; end if;
  perform public.vehicles_notify(v.dealer_id, 'vehicle_review', 'Véhicule suspendu',
    v.title || coalesce(' — ' || v.review_notes, ''),
    jsonb_build_object('route', 'vehicle', 'vehicle_id', v.id));
end $$;

-- L'annonceur retire son véhicule, ou le déclare vendu.
create or replace function public.vehicle_set_status(p_vehicle uuid, p_status text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v public.vehicles;
begin
  if p_status not in ('retiree', 'vendue') then raise exception 'STATUS_UNKNOWN'; end if;
  select * into v from public.vehicles where id = p_vehicle for update;
  if v.id is null or v.dealer_id <> auth.uid() then raise exception 'VEHICLE_UNKNOWN'; end if;
  if v.status not in ('en_revue', 'publiee', 'expiree', 'brouillon') then raise exception 'VEHICLE_STATUS'; end if;
  update public.vehicles set status = p_status where id = v.id;

  if p_status = 'vendue' then
    update public.vehicle_requests
       set status = 'refusee', dealer_note = 'Véhicule vendu', responded_at = now()
     where vehicle_id = v.id and kind = 'achat' and status = 'en_attente';
  end if;
end $$;

create or replace function public.vehicles_expire()
returns integer language plpgsql security definer set search_path to 'public' as $$
declare n integer;
begin
  update public.vehicles set status = 'expiree'
   where status = 'publiee' and expires_at is not null and expires_at <= now();
  get diagnostics n = row_count;
  return n;
end $$;


-- =====================================================================
-- 14. CONSULTATION
-- =====================================================================
create or replace function public.vehicles_browse(
  p_country     text    default null,
  p_city        text    default null,
  p_deal        text    default null,   -- 'vente' | 'location' | null
  p_type        text    default null,
  p_max_price   numeric default null,
  p_with_driver boolean default null,
  p_query       text    default null,
  p_dealer      uuid    default null,
  p_limit       integer default 30,
  p_offset      integer default 0)
returns table (
  id uuid, dealer_id uuid, title text, vehicle_type text, brand text, model text,
  year smallint, condition text, mileage_km integer, fuel text, transmission text,
  seats smallint, city text, country_code text, currency text,
  for_sale boolean, sale_price numeric, price_negotiable boolean,
  for_rent boolean, self_drive boolean, with_driver boolean,
  rent_day_price numeric, rent_day_driver_price numeric,
  is_boosted boolean, cover_path text, dealer_name text, dealer_kind text,
  published_at timestamptz)
language sql stable security definer set search_path to 'public' as $$
  select v.id, v.dealer_id, v.title, v.vehicle_type, v.brand, v.model,
         v.year, v.condition, v.mileage_km, v.fuel, v.transmission,
         v.seats, v.city, v.country_code, v.currency,
         v.for_sale, v.sale_price, v.price_negotiable,
         v.for_rent, v.self_drive, v.with_driver,
         v.rent_day_price, v.rent_day_driver_price,
         (v.boosted_until is not null and v.boosted_until > now()),
         (select m.storage_path from public.vehicle_media m
           where m.vehicle_id = v.id order by m.sort_order, m.created_at limit 1),
         d.business_name, d.kind, v.published_at
    from public.vehicles v
    join public.vehicle_dealers d on d.profile_id = v.dealer_id
   where v.status = 'publiee'
     and (v.expires_at is null or v.expires_at > now())
     and d.status = 'valide'
     and (p_country is null or v.country_code = upper(p_country))
     and (p_city is null or v.city ilike p_city)
     and (p_deal is null or (p_deal = 'vente' and v.for_sale) or (p_deal = 'location' and v.for_rent))
     and (p_type is null or v.vehicle_type = p_type)
     and (p_with_driver is null
          or (p_with_driver and v.with_driver)
          or (not p_with_driver and v.self_drive))
     and (p_dealer is null or v.dealer_id = p_dealer)
     and (p_query is null or btrim(p_query) = ''
          or (v.brand || ' ' || v.model || ' ' || v.title) ilike '%' || btrim(p_query) || '%')
     and (p_max_price is null
          or (p_deal = 'vente' and v.sale_price <= p_max_price)
          or (p_deal = 'location'
              and least(coalesce(v.rent_day_price, v.rent_day_driver_price),
                        coalesce(v.rent_day_driver_price, v.rent_day_price)) <= p_max_price)
          or (p_deal is null
              and (v.sale_price <= p_max_price
                   or least(coalesce(v.rent_day_price, v.rent_day_driver_price),
                            coalesce(v.rent_day_driver_price, v.rent_day_price)) <= p_max_price)))
   order by (v.boosted_until is not null and v.boosted_until > now()) desc,
            v.published_at desc nulls last
   limit least(greatest(coalesce(p_limit, 30), 1), 100)
  offset greatest(coalesce(p_offset, 0), 0);
$$;

create or replace function public.vehicle_register_view(p_vehicle uuid)
returns void language sql security definer set search_path to 'public' as $$
  update public.vehicles set views_count = views_count + 1
   where id = p_vehicle and status = 'publiee'
     and dealer_id is distinct from auth.uid();
$$;

-- Le contact de l'annonceur : gratuit, mais enregistré (indicateur de
-- mise en relation, et statistique montrée à l'annonceur).
create or replace function public.vehicle_dealer_contact(p_vehicle uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v public.vehicles; d public.vehicle_dealers; n integer;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v from public.vehicles where id = p_vehicle;
  if v.id is null then raise exception 'VEHICLE_UNKNOWN'; end if;
  if v.status <> 'publiee' and v.dealer_id <> auth.uid() and not public.is_admin() then
    raise exception 'VEHICLE_CLOSED';
  end if;
  select * into d from public.vehicle_dealers where profile_id = v.dealer_id;

  if v.dealer_id <> auth.uid() then
    insert into public.vehicle_contacts (vehicle_id, profile_id)
    values (v.id, auth.uid()) on conflict do nothing;
    get diagnostics n = row_count;
    if n > 0 then
      update public.vehicles set contacts_count = contacts_count + 1 where id = v.id;
    end if;
  end if;

  return jsonb_build_object('phone', d.phone, 'whatsapp', d.whatsapp, 'address', d.address,
                            'business_name', d.business_name);
end $$;

create or replace function public.vehicle_busy_dates(p_vehicle uuid)
returns table (start_date date, end_date date)
language sql stable security definer set search_path to 'public' as $$
  select r.start_date, r.end_date
    from public.vehicle_requests r
   where r.vehicle_id = p_vehicle and r.kind = 'location'
     and r.status in ('acceptee', 'en_cours')
     and r.end_date >= current_date
   order by r.start_date;
$$;


-- =====================================================================
-- 15. DEMANDES
-- =====================================================================
create or replace function public.vehicle_request_rental(
  p_vehicle uuid, p_with_driver boolean, p_start date, p_end date,
  p_pickup text default null, p_phone text default null, p_message text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v public.vehicles; n integer; unit numeric; r public.vehicle_requests;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v from public.vehicles where id = p_vehicle;
  if v.id is null or v.status <> 'publiee' or (v.expires_at is not null and v.expires_at <= now()) then
    raise exception 'VEHICLE_CLOSED';
  end if;
  if not v.for_rent then raise exception 'NOT_FOR_RENT'; end if;
  if v.dealer_id = auth.uid() then raise exception 'VEHICLE_OWN'; end if;
  if p_start is null or p_end is null or p_end < p_start then raise exception 'DATES_INVALID'; end if;
  if p_start < current_date then raise exception 'DATE_PAST'; end if;

  n := (p_end - p_start) + 1;
  if n < v.min_days then raise exception 'DAYS_TOO_FEW'; end if;
  if n > v.max_days then raise exception 'DAYS_TOO_MANY'; end if;

  if p_with_driver then
    if not v.with_driver or v.rent_day_driver_price is null then raise exception 'NO_DRIVER_OPTION'; end if;
    unit := v.rent_day_driver_price;
  else
    if not v.self_drive or v.rent_day_price is null then raise exception 'NO_SELF_DRIVE_OPTION'; end if;
    unit := v.rent_day_price;
  end if;

  if public.vehicle_is_busy(v.id, p_start, p_end) then raise exception 'VEHICLE_BUSY'; end if;

  if exists (select 1 from public.vehicle_requests x
              where x.vehicle_id = v.id and x.client_id = auth.uid() and x.status = 'en_attente') then
    raise exception 'REQUEST_PENDING';
  end if;

  insert into public.vehicle_requests
    (reference, vehicle_id, dealer_id, client_id, kind, start_date, end_date, days, with_driver,
     pickup_address, unit_price, total_estimate, deposit, currency, phone, message)
  values
    ('VEH-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.vehicle_request_seq')::text, 5, '0'),
     v.id, v.dealer_id, auth.uid(), 'location', p_start, p_end, n, p_with_driver,
     nullif(btrim(coalesce(p_pickup, '')), ''), unit, unit * n,
     case when p_with_driver then 0 else v.deposit end, v.currency,
     coalesce(nullif(btrim(coalesce(p_phone, '')), ''),
              (select cd.phone from public.contact_details cd where cd.profile_id = auth.uid())),
     nullif(btrim(coalesce(p_message, '')), ''))
  returning * into r;

  update public.vehicles set requests_count = requests_count + 1 where id = v.id;
  return to_jsonb(r);
end $$;

create or replace function public.vehicle_request_purchase(
  p_vehicle uuid, p_offer numeric default null, p_phone text default null, p_message text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v public.vehicles; r public.vehicle_requests;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v from public.vehicles where id = p_vehicle;
  if v.id is null or v.status <> 'publiee' or (v.expires_at is not null and v.expires_at <= now()) then
    raise exception 'VEHICLE_CLOSED';
  end if;
  if not v.for_sale then raise exception 'NOT_FOR_SALE'; end if;
  if v.dealer_id = auth.uid() then raise exception 'VEHICLE_OWN'; end if;
  if exists (select 1 from public.vehicle_requests x
              where x.vehicle_id = v.id and x.client_id = auth.uid()
                and x.kind = 'achat' and x.status in ('en_attente', 'acceptee')) then
    raise exception 'REQUEST_PENDING';
  end if;

  insert into public.vehicle_requests
    (reference, vehicle_id, dealer_id, client_id, kind, offer_price, currency, phone, message)
  values
    ('VEH-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.vehicle_request_seq')::text, 5, '0'),
     v.id, v.dealer_id, auth.uid(), 'achat',
     case when p_offer is not null and p_offer > 0 then p_offer end, v.currency,
     coalesce(nullif(btrim(coalesce(p_phone, '')), ''),
              (select cd.phone from public.contact_details cd where cd.profile_id = auth.uid())),
     nullif(btrim(coalesce(p_message, '')), ''))
  returning * into r;

  update public.vehicles set requests_count = requests_count + 1 where id = v.id;
  return to_jsonb(r);
end $$;

-- L'annonceur accepte ou refuse.
create or replace function public.vehicle_request_respond(p_request uuid, p_accept boolean, p_note text default null)
returns void language plpgsql security definer set search_path to 'public' as $$
declare r public.vehicle_requests;
begin
  select * into r from public.vehicle_requests where id = p_request;
  if r.id is null or r.dealer_id <> auth.uid() then raise exception 'REQUEST_UNKNOWN'; end if;

  -- Verrou sur le véhicule : deux acceptations simultanées se suivent.
  perform 1 from public.vehicles where id = r.vehicle_id for update;
  select * into r from public.vehicle_requests where id = p_request for update;
  if r.status <> 'en_attente' then raise exception 'REQUEST_ALREADY_HANDLED'; end if;

  if p_accept and r.kind = 'location' then
    if r.start_date < current_date then raise exception 'DATE_PAST'; end if;
    if public.vehicle_is_busy(r.vehicle_id, r.start_date, r.end_date, r.id) then
      raise exception 'VEHICLE_BUSY';
    end if;
  end if;

  update public.vehicle_requests
     set status = case when p_accept then 'acceptee' else 'refusee' end,
         dealer_note = nullif(btrim(coalesce(p_note, '')), ''),
         responded_at = now()
   where id = r.id;

  -- Les autres demandes en attente sur la même période n'ont plus d'objet.
  if p_accept and r.kind = 'location' then
    update public.vehicle_requests
       set status = 'refusee', dealer_note = 'Véhicule réservé sur ces dates', responded_at = now()
     where vehicle_id = r.vehicle_id and kind = 'location' and status = 'en_attente'
       and id <> r.id and start_date <= r.end_date and end_date >= r.start_date;
  end if;
end $$;

create or replace function public.vehicle_request_cancel(p_request uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
declare r public.vehicle_requests;
begin
  select * into r from public.vehicle_requests where id = p_request for update;
  if r.id is null or r.client_id <> auth.uid() then raise exception 'REQUEST_UNKNOWN'; end if;
  if not (r.status = 'en_attente'
          or (r.status = 'acceptee' and (r.kind = 'achat' or r.start_date > current_date))) then
    raise exception 'REQUEST_NOT_CANCELLABLE';
  end if;
  update public.vehicle_requests set status = 'annulee' where id = r.id;
end $$;

-- L'annonceur fait avancer la demande : remise du véhicule (location),
-- retour (location) ou vente conclue (achat).
create or replace function public.vehicle_request_progress(p_request uuid, p_status text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare r public.vehicle_requests; d public.vehicle_dealers; due timestamptz; late integer;
begin
  select * into r from public.vehicle_requests where id = p_request for update;
  if r.id is null or r.dealer_id <> auth.uid() then raise exception 'REQUEST_UNKNOWN'; end if;

  if r.kind = 'location' and r.status = 'acceptee' and p_status = 'en_cours' then
    update public.vehicle_requests set status = 'en_cours' where id = r.id returning * into r;

  elsif r.kind = 'location' and r.status = 'en_cours' and p_status = 'terminee' then
    -- Retard indicatif : le véhicule est dû le lendemain du dernier jour, à 0 h.
    select * into d from public.vehicle_dealers where profile_id = r.dealer_id;
    due  := (r.end_date + 1)::timestamptz + make_interval(mins => coalesce(d.late_grace_min, 60));
    late := greatest(0, ceil(extract(epoch from (now() - due)) / 3600.0))::int;
    update public.vehicle_requests
       set status = 'terminee', returned_at = now(), late_hours = late,
           late_fee_estimate = case when late > 0 and d.late_fee_hour is not null
                                    then late * d.late_fee_hour end
     where id = r.id returning * into r;

  elsif r.kind = 'achat' and r.status = 'acceptee' and p_status = 'terminee' then
    update public.vehicle_requests set status = 'terminee' where id = r.id returning * into r;
    update public.vehicles set status = 'vendue' where id = r.vehicle_id;
    update public.vehicle_requests
       set status = 'refusee', dealer_note = 'Véhicule vendu', responded_at = now()
     where vehicle_id = r.vehicle_id and kind = 'achat' and status = 'en_attente';

  else
    raise exception 'TRANSITION_INVALID';
  end if;

  return to_jsonb(r);
end $$;

create or replace function public.vehicle_request_extension(p_request uuid, p_days integer)
returns void language plpgsql security definer set search_path to 'public' as $$
declare r public.vehicle_requests;
begin
  select * into r from public.vehicle_requests where id = p_request for update;
  if r.id is null or r.client_id <> auth.uid() then raise exception 'REQUEST_UNKNOWN'; end if;
  if r.kind <> 'location' or r.status not in ('acceptee', 'en_cours') then raise exception 'REQUEST_STATUS'; end if;
  if p_days is null or p_days < 1 or p_days > 30 then raise exception 'DAYS_INVALID'; end if;
  if r.extension_status = 'en_attente' then raise exception 'EXTENSION_PENDING'; end if;
  update public.vehicle_requests set extension_days = p_days, extension_status = 'en_attente' where id = r.id;
end $$;

create or replace function public.vehicle_request_answer_extension(p_request uuid, p_accept boolean)
returns void language plpgsql security definer set search_path to 'public' as $$
declare r public.vehicle_requests; new_end date;
begin
  select * into r from public.vehicle_requests where id = p_request;
  if r.id is null or r.dealer_id <> auth.uid() then raise exception 'REQUEST_UNKNOWN'; end if;
  perform 1 from public.vehicles where id = r.vehicle_id for update;
  select * into r from public.vehicle_requests where id = p_request for update;
  if r.extension_status is distinct from 'en_attente' then raise exception 'NO_EXTENSION_PENDING'; end if;

  if p_accept then
    new_end := r.end_date + r.extension_days;
    if public.vehicle_is_busy(r.vehicle_id, r.end_date + 1, new_end, r.id) then
      raise exception 'VEHICLE_BUSY';
    end if;
    update public.vehicle_requests
       set end_date = new_end, days = days + r.extension_days,
           total_estimate = unit_price * (days + r.extension_days),
           extension_status = 'acceptee'
     where id = r.id;
  else
    update public.vehicle_requests set extension_status = 'refusee' where id = r.id;
  end if;
end $$;

-- Pièces du locataire (permis, pièce d'identité), rangées dans
-- vehicle-documents/<uid>/requests/<id>/.
create or replace function public.vehicle_request_set_documents(p_request uuid, p_docs jsonb)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if jsonb_typeof(coalesce(p_docs, '[]'::jsonb)) <> 'array' then raise exception 'DOCS_INVALID'; end if;
  update public.vehicle_requests set client_documents = coalesce(p_docs, '[]'::jsonb)
   where id = p_request and client_id = auth.uid()
     and status in ('en_attente', 'acceptee', 'en_cours');
  if not found then raise exception 'REQUEST_UNKNOWN'; end if;
end $$;

-- État des lieux. Chaque partie a sa version (photos, kilométrage,
-- carburant, remarques) : en cas de désaccord, les deux sont conservées.
create or replace function public.vehicle_request_inspection(p_request uuid, p_phase text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare r public.vehicle_requests; who text; entry jsonb;
begin
  if p_phase not in ('depart', 'retour') then raise exception 'PHASE_UNKNOWN'; end if;
  select * into r from public.vehicle_requests where id = p_request for update;
  if r.id is null or auth.uid() not in (r.client_id, r.dealer_id) then raise exception 'REQUEST_UNKNOWN'; end if;
  if r.kind <> 'location' or r.status not in ('acceptee', 'en_cours', 'terminee') then
    raise exception 'REQUEST_STATUS';
  end if;

  who   := case when auth.uid() = r.dealer_id then 'dealer' else 'client' end;
  entry := coalesce(p_data, '{}'::jsonb) || jsonb_build_object('at', now());

  if p_phase = 'depart' then
    update public.vehicle_requests set checkout = coalesce(checkout, '{}'::jsonb) || jsonb_build_object(who, entry)
     where id = r.id returning * into r;
  else
    update public.vehicle_requests set checkin = coalesce(checkin, '{}'::jsonb) || jsonb_build_object(who, entry)
     where id = r.id returning * into r;
  end if;
  return to_jsonb(r);
end $$;

-- Notifications des deux parties.
create or replace function public.vehicle_requests_notify()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare veh text; payload jsonb;
begin
  select v.title into veh from public.vehicles v where v.id = new.vehicle_id;
  veh := coalesce(veh, 'Véhicule');
  payload := jsonb_build_object('route', 'vehicle_request', 'request_id', new.id, 'vehicle_id', new.vehicle_id);

  if tg_op = 'INSERT' then
    perform public.vehicles_notify(new.dealer_id, 'vehicle_request',
      case new.kind when 'location' then 'Nouvelle demande de location' else 'Nouvelle demande d''achat' end,
      veh || case when new.kind = 'location'
                  then ' — du ' || to_char(new.start_date, 'DD/MM') || ' au ' || to_char(new.end_date, 'DD/MM')
                  else '' end || '. Répondez depuis votre espace annonceur.',
      payload);
    return new;
  end if;

  if new.status is distinct from old.status then
    if new.status = 'annulee' then
      perform public.vehicles_notify(new.dealer_id, 'vehicle_request', 'Demande annulée',
        'Le client a annulé la demande ' || new.reference || ' (' || veh || ').', payload);
    elsif new.status in ('acceptee', 'refusee', 'en_cours', 'terminee') then
      perform public.vehicles_notify(new.client_id, 'vehicle_request',
        case new.status when 'acceptee' then 'Demande acceptée'
                        when 'refusee'  then 'Demande refusée'
                        when 'en_cours' then 'Location commencée'
                        else 'Demande clôturée' end,
        veh || ' — ' || new.reference
          || case when new.status = 'acceptee' then '. Contactez l''annonceur pour finaliser.'
                  when new.status = 'refusee' and new.dealer_note is not null then ' : ' || new.dealer_note
                  else '' end,
        payload);
    end if;
  end if;

  if new.extension_status is distinct from old.extension_status then
    if new.extension_status = 'en_attente' then
      perform public.vehicles_notify(new.dealer_id, 'vehicle_request', 'Demande de prolongation',
        veh || ' — ' || new.extension_days || ' jour(s) de plus demandés.', payload);
    elsif new.extension_status in ('acceptee', 'refusee') then
      perform public.vehicles_notify(new.client_id, 'vehicle_request',
        case new.extension_status when 'acceptee' then 'Prolongation acceptée' else 'Prolongation refusée' end,
        veh || ' — ' || new.reference, payload);
    end if;
  end if;

  return new;
end $$;

create trigger vehicle_requests_notify
  after insert or update on public.vehicle_requests
  for each row execute function public.vehicle_requests_notify();


-- =====================================================================
-- 16. ABONNEMENTS ET MISES EN AVANT
-- =====================================================================
-- Tarif applicable : celui du pays, sinon le tarif par défaut 'XX'.
create or replace function public.vehicle_offer_price(p_country text, p_code text)
returns setof public.vehicle_offers language sql stable security definer set search_path to 'public' as $$
  select o.* from public.vehicle_offers o
   where o.code = p_code and o.is_active and o.country_code in (upper(coalesce(p_country, 'XX')), 'XX')
   order by (o.country_code = 'XX') limit 1;
$$;

-- Offres visibles par un annonceur, dans son pays.
create or replace function public.vehicle_offers_for_me()
returns setof public.vehicle_offers language sql stable security definer set search_path to 'public' as $$
  select distinct on (o.code) o.*
    from public.vehicle_offers o
   where o.is_active
     and o.country_code in (upper(coalesce((select p.country_code from public.profiles p
                                             where p.id = auth.uid()), 'XX')), 'XX')
   order by o.code, (o.country_code = 'XX');
$$;

-- Accorde un abonnement ou une mise en avant. Interne : appelée par le
-- webhook (rôle de service) ou par un superadmin.
create or replace function public.vehicle_grant_offer(
  p_profile uuid, p_code text, p_vehicle uuid, p_by text, p_payment uuid default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  o      public.vehicle_offers;
  v      public.vehicles;
  v_from timestamptz;
  v_until timestamptz;
  v_id   uuid;
begin
  select * into o from public.vehicle_offer_price(
    (select p.country_code from public.profiles p where p.id = p_profile), p_code);
  if o.code is null then raise exception 'OFFER_UNKNOWN'; end if;

  if o.kind = 'dealer_plan' then
    if not exists (select 1 from public.vehicle_dealers d where d.profile_id = p_profile) then
      raise exception 'DEALER_UNKNOWN';
    end if;
    -- Un renouvellement du même abonnement s'ajoute à la suite.
    select greatest(now(), coalesce(max(x.expires_at), now())) into v_from
      from public.vehicle_dealer_plans x
     where x.profile_id = p_profile and x.offer_code = o.code and x.expires_at > now();
    v_until := v_from + make_interval(days => o.duration_days);

    insert into public.vehicle_dealer_plans
      (profile_id, offer_code, label, vehicle_quota, starts_at, expires_at, granted_by, payment_id)
    values (p_profile, o.code, o.label, o.vehicle_quota, v_from, v_until, p_by, p_payment)
    returning id into v_id;

    perform public.vehicles_notify(p_profile, 'vehicle_offer', 'Abonnement ' || o.label || ' activé',
      'Valable jusqu''au ' || to_char(v_until, 'DD/MM/YYYY') || '.',
      jsonb_build_object('route', 'vehicle_dealer'));

  else
    select * into v from public.vehicles where id = p_vehicle for update;
    if v.id is null or v.dealer_id <> p_profile then raise exception 'VEHICLE_UNKNOWN'; end if;
    v_from  := greatest(now(), coalesce(v.boosted_until, now()));
    v_until := v_from + make_interval(days => o.duration_days);

    insert into public.vehicle_boosts
      (vehicle_id, profile_id, offer_code, starts_at, ends_at, granted_by, payment_id)
    values (v.id, p_profile, o.code, v_from, v_until, p_by, p_payment)
    returning id into v_id;

    update public.vehicles set boosted_until = v_until where id = v.id;

    perform public.vehicles_notify(p_profile, 'vehicle_offer', v.title || ' est à la une',
      'Jusqu''au ' || to_char(v_until, 'DD/MM/YYYY') || '.',
      jsonb_build_object('route', 'vehicle', 'vehicle_id', v.id));
  end if;

  return jsonb_build_object('id', v_id, 'kind', o.kind, 'until', v_until);
end $$;

-- Appelée par payment-webhook une fois le paiement confirmé. Rejouable
-- sans effet : un webhook reçu deux fois n'accorde rien de plus.
create or replace function public.vehicles_apply_payment(p_payment uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare p public.payments;
begin
  select * into p from public.payments where id = p_payment for update;
  if not found then raise exception 'PAYMENT_UNKNOWN'; end if;
  if p.status <> 'success' then raise exception 'PAYMENT_NOT_SUCCESS'; end if;
  if p.purpose::text not in ('dealer_plan', 'vehicle_boost') then raise exception 'PAYMENT_PURPOSE'; end if;

  if exists (select 1 from public.vehicle_dealer_plans where payment_id = p.id)
     or exists (select 1 from public.vehicle_boosts where payment_id = p.id) then
    return jsonb_build_object('already', true);
  end if;

  return public.vehicle_grant_offer(
    p.profile_id, p.metadata->>'offer_code',
    nullif(p.metadata->>'vehicle_id', '')::uuid, 'payment', p.id);
end $$;

-- Paiement reçu hors application (espèces, Mobile Money direct).
create or replace function public.admin_grant_vehicle_offer(p_profile uuid, p_code text, p_vehicle uuid default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.is_superadmin() then raise exception 'FORBIDDEN'; end if;
  return public.vehicle_grant_offer(p_profile, p_code, p_vehicle, 'admin', null);
end $$;


-- =====================================================================
-- 17. DROITS D'EXÉCUTION
-- =====================================================================
revoke all on function public.vehicles_notify(uuid, text, text, text, jsonb)          from public, anon, authenticated;
revoke all on function public.vehicles_notify_moderators(text, text, jsonb)           from public, anon, authenticated;
revoke all on function public.vehicle_is_busy(uuid, date, date, uuid)                 from public, anon, authenticated;
revoke all on function public.vehicle_grant_offer(uuid, text, uuid, text, uuid)       from public, anon, authenticated;
revoke all on function public.vehicles_apply_payment(uuid)                            from public, anon, authenticated;
revoke all on function public.vehicle_offer_price(text, text)                         from public, anon;
revoke all on function public.vehicles_expire()                                       from public, anon, authenticated;
revoke all on function public.vehicle_media_limit()                                   from public, anon, authenticated;
revoke all on function public.vehicle_requests_notify()                               from public, anon, authenticated;
grant execute on function public.vehicles_apply_payment(uuid)  to service_role;
grant execute on function public.vehicle_offer_price(text, text) to service_role, authenticated;
grant execute on function public.vehicles_expire()             to service_role;

revoke all on function public.vehicle_dealer_quota(uuid)                         from public, anon;
revoke all on function public.vehicle_dealer_save(jsonb)                         from public, anon;
revoke all on function public.vehicle_dealer_save_conditions(jsonb)              from public, anon;
revoke all on function public.my_vehicle_dealer()                                from public, anon;
revoke all on function public.admin_vehicle_dealers(text)                        from public, anon;
revoke all on function public.admin_review_vehicle_dealer(uuid, text, text)      from public, anon;
revoke all on function public.vehicle_submit(uuid)                               from public, anon;
revoke all on function public.admin_review_vehicle(uuid, boolean, text)          from public, anon;
revoke all on function public.admin_suspend_vehicle(uuid, text)                  from public, anon;
revoke all on function public.vehicle_set_status(uuid, text)                     from public, anon;
revoke all on function public.vehicle_dealer_contact(uuid)                       from public, anon;
revoke all on function public.vehicle_request_rental(uuid, boolean, date, date, text, text, text) from public, anon;
revoke all on function public.vehicle_request_purchase(uuid, numeric, text, text) from public, anon;
revoke all on function public.vehicle_request_respond(uuid, boolean, text)       from public, anon;
revoke all on function public.vehicle_request_cancel(uuid)                       from public, anon;
revoke all on function public.vehicle_request_progress(uuid, text)               from public, anon;
revoke all on function public.vehicle_request_extension(uuid, integer)           from public, anon;
revoke all on function public.vehicle_request_answer_extension(uuid, boolean)    from public, anon;
revoke all on function public.vehicle_request_set_documents(uuid, jsonb)         from public, anon;
revoke all on function public.vehicle_request_inspection(uuid, text, jsonb)      from public, anon;
revoke all on function public.vehicle_offers_for_me()                            from public, anon;
revoke all on function public.admin_grant_vehicle_offer(uuid, text, uuid)        from public, anon;

grant execute on function
  public.vehicle_dealer_quota(uuid),
  public.vehicle_dealer_save(jsonb),
  public.vehicle_dealer_save_conditions(jsonb),
  public.my_vehicle_dealer(),
  public.admin_vehicle_dealers(text),
  public.admin_review_vehicle_dealer(uuid, text, text),
  public.vehicle_submit(uuid),
  public.admin_review_vehicle(uuid, boolean, text),
  public.admin_suspend_vehicle(uuid, text),
  public.vehicle_set_status(uuid, text),
  public.vehicle_dealer_contact(uuid),
  public.vehicle_request_rental(uuid, boolean, date, date, text, text, text),
  public.vehicle_request_purchase(uuid, numeric, text, text),
  public.vehicle_request_respond(uuid, boolean, text),
  public.vehicle_request_cancel(uuid),
  public.vehicle_request_progress(uuid, text),
  public.vehicle_request_extension(uuid, integer),
  public.vehicle_request_answer_extension(uuid, boolean),
  public.vehicle_request_set_documents(uuid, jsonb),
  public.vehicle_request_inspection(uuid, text, jsonb),
  public.vehicle_offers_for_me(),
  public.admin_grant_vehicle_offer(uuid, text, uuid)
to authenticated;

-- Consultation ouverte avant connexion, comme le reste du catalogue.
grant execute on function public.vehicles_browse(text, text, text, text, numeric, boolean, text, uuid, integer, integer)
  to anon, authenticated;
grant execute on function public.vehicle_busy_dates(uuid) to anon, authenticated;
grant execute on function public.vehicle_register_view(uuid) to anon, authenticated;


-- =====================================================================
-- 18. TÂCHE DE NUIT : expiration des annonces
-- =====================================================================
select cron.schedule('ticonnect-vehicles-expire', '10 3 * * *', $$ select public.vehicles_expire(); $$);
