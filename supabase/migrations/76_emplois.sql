-- =====================================================================
-- 76_emplois.sql — Emplois : employés de maison, restauration, hôtellerie
--
-- Module SÉPARÉ des missions d'ouvriers, à dessein : une mission est
-- gratuite à publier, une offre d'emploi est payante. Dans un même écran,
-- les employeurs publieraient leurs emplois comme des missions gratuites.
--
-- LE MODÈLE
--   · Candidat (domestique, cuisinière, serveur, barman…) : tout gratuit —
--     profil, recherche, candidatures.
--   · Employeur : la recherche est gratuite ; deux façons d'aller plus loin,
--     au même ordre de prix pour qu'aucune ne contourne l'autre :
--       - publier une OFFRE (job_offer) : reçoit des candidatures, et le
--         numéro de chaque candidat qui a postulé ;
--       - acheter un PASS recruteur (recruiter_pass) : contacter directement
--         les profils pendant quelques jours, sans publier.
--   · Professionnel (bar, restaurant, hôtel, agence) : ABONNEMENT
--     (recruiter_pro) — offres illimitées et contacts illimités.
--   Réglages : première offre gratuite (amorçage), et un interrupteur qui
--   rend toute publication gratuite tant que le module se lance.
--
-- Les tarifs vivent dans la même table que ceux des Véhicules
-- (`vehicle_offers`, devenue la table des tarifs de la plateforme) : un seul
-- écran « Tarifs » dans les réglages admin.
-- =====================================================================


-- =====================================================================
-- 1. MÉTIERS DE L'HÔTELLERIE ET DE LA RESTAURATION
-- =====================================================================
insert into public.trade_categories (slug, name_fr, name_en, icon, sort_order)
values ('hotellerie', 'Hôtellerie & Restauration', 'Hospitality & Catering', 'utensils', 9)
on conflict (slug) do nothing;

insert into public.trades (category_id, slug, name_fr, name_en, search_terms, sort_order)
select c.id, t.slug, t.name_fr, t.name_en, t.terms, t.ord
  from public.trade_categories c
  cross join (values
    ('barman',              'Barman / Barmaid',              'Bartender',           'bar barman barmaid boissons cocktail', 1),
    ('cuisinier-restaurant','Cuisinier(ère) de restaurant',  'Restaurant cook',     'cuisine cuisinier cuisiniere chef restaurant maquis', 2),
    ('commis-cuisine',      'Commis / Aide-cuisinier',       'Kitchen assistant',   'commis aide cuisine', 3),
    ('plongeur',            'Plongeur / Plongeuse',          'Dishwasher',          'plonge vaisselle plongeur', 4),
    ('receptionniste',      'Réceptionniste',                'Receptionist',        'reception accueil hotel', 5),
    ('caissier',            'Caissier / Caissière',          'Cashier',             'caisse caissier caissiere boutique supermarche', 6),
    ('femme-de-chambre',    'Femme / Valet de chambre',      'Room attendant',      'chambre hotel menage femme de chambre', 7),
    ('gouvernante',         'Gouvernant(e) de maison',       'Housekeeper',         'gouvernante maison domestique', 8)
  ) as t(slug, name_fr, name_en, terms, ord)
 where c.slug = 'hotellerie'
on conflict (slug) do nothing;


-- =====================================================================
-- 2. TARIFS : la table des Véhicules accueille les offres Emplois
-- =====================================================================
alter table public.vehicle_offers drop constraint if exists vehicle_offers_kind_check;
alter table public.vehicle_offers add constraint vehicle_offers_kind_check
  check (kind in ('dealer_plan', 'vehicle_boost', 'job_offer', 'recruiter_pass', 'recruiter_pro'));

comment on table public.vehicle_offers is
  'Tarifs de la plateforme (Véhicules et Emplois), par pays — XX = défaut. '
  'Lus par create-payment ; modifiables dans Réglages → Tarifs.';

insert into public.vehicle_offers
  (code, country_code, kind, label, description, amount, currency, duration_days, vehicle_quota, sort_order)
values
  ('emploi_offre_30j', 'XX', 'job_offer', 'Offre d''emploi — 30 jours',
   'Ton offre en ligne 30 jours ; tu reçois les candidatures et le numéro des candidats', 2000, 'XOF', 30, null, 60),
  ('emploi_pass_7j', 'XX', 'recruiter_pass', 'Pass recruteur — 7 jours',
   'Contacte directement les candidats pendant 7 jours, sans publier d''offre', 1000, 'XOF', 7, null, 70),
  ('emploi_pro_30j', 'XX', 'recruiter_pro', 'Recruteur Pro — 30 jours',
   'Bars, restaurants, hôtels, agences : offres et contacts illimités pendant 30 jours', 7500, 'XOF', 30, null, 80)
on conflict (code, country_code) do nothing;


-- =====================================================================
-- 3. CANDIDATS
-- =====================================================================
create table public.employment_candidates (
  profile_id       uuid primary key references public.profiles(id) on delete cascade,
  trade_ids        smallint[] not null check (cardinality(trade_ids) between 1 and 5),
  headline         text not null check (length(btrim(headline)) >= 3),
  bio              text,
  years_experience smallint check (years_experience is null or years_experience between 0 and 60),
  contract_types   text[] not null default array['temps_plein']
                   check (contract_types <@ array['temps_plein', 'temps_partiel', 'journalier', 'week_end']
                          and cardinality(contract_types) >= 1),
  housed_ok        boolean not null default false,
  salary_expected  numeric(12,0) check (salary_expected is null or salary_expected >= 0),
  currency         text not null default 'XOF',
  country_code     text not null,
  city             text not null,
  neighborhood     text,
  available_from   date,
  is_visible       boolean not null default true,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index employment_candidates_browse_idx
  on public.employment_candidates (country_code, city) where is_visible;
create index employment_candidates_trades_idx
  on public.employment_candidates using gin (trade_ids);

create trigger employment_candidates_touch before update on public.employment_candidates
  for each row execute function public.set_updated_at();


-- =====================================================================
-- 4. OFFRES D'EMPLOI
-- =====================================================================
create table public.employment_offers (
  id              uuid primary key default gen_random_uuid(),
  employer_id     uuid not null references public.profiles(id) on delete cascade,
  employer_kind   text not null default 'particulier' check (employer_kind in ('particulier', 'professionnel')),
  employer_name   text,
  trade_id        smallint not null references public.trades(id),
  title           text not null check (length(btrim(title)) >= 3),
  description     text,
  contract_type   text not null default 'temps_plein'
                  check (contract_type in ('temps_plein', 'temps_partiel', 'journalier', 'week_end')),
  salary_min      numeric(12,0) check (salary_min is null or salary_min >= 0),
  salary_max      numeric(12,0) check (salary_max is null or salary_max >= 0),
  salary_period   text not null default 'mois' check (salary_period in ('mois', 'semaine', 'jour')),
  currency        text not null default 'XOF',
  housed          boolean not null default false,
  fed             boolean not null default false,
  schedule        text,
  start_date      date,
  positions       smallint not null default 1 check (positions between 1 and 50),
  country_code    text not null,
  city            text not null,
  neighborhood    text,

  status          text not null default 'en_attente_paiement' check (status in
                    ('en_attente_paiement', 'publiee', 'pourvue', 'expiree', 'retiree', 'suspendue')),
  admin_notes     text,
  published_at    timestamptz,
  expires_at      timestamptz,
  last_payment_id uuid unique references public.payments(id) on delete set null,
  views_count     integer not null default 0,
  applications_count integer not null default 0,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),

  constraint employment_offers_salary check (salary_min is null or salary_max is null or salary_min <= salary_max)
);

create index employment_offers_browse_idx on public.employment_offers (country_code, status, published_at desc);
create index employment_offers_trade_idx  on public.employment_offers (trade_id, status);
create index employment_offers_employer_idx on public.employment_offers (employer_id, created_at desc);

create trigger employment_offers_touch before update on public.employment_offers
  for each row execute function public.set_updated_at();


-- =====================================================================
-- 5. CANDIDATURES, PASS, CONTACTS
-- =====================================================================
create table public.employment_applications (
  id            uuid primary key default gen_random_uuid(),
  offer_id      uuid not null references public.employment_offers(id) on delete cascade,
  candidate_id  uuid not null references public.profiles(id) on delete cascade,
  employer_id   uuid not null references public.profiles(id) on delete cascade,
  message       text,
  status        text not null default 'envoyee' check (status in ('envoyee', 'retenue', 'refusee', 'retiree')),
  employer_note text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  unique (offer_id, candidate_id)
);

create index employment_applications_candidate_idx on public.employment_applications (candidate_id, created_at desc);
create index employment_applications_employer_idx  on public.employment_applications (employer_id, created_at desc);

create trigger employment_applications_touch before update on public.employment_applications
  for each row execute function public.set_updated_at();

-- Pass recruteur et abonnement Recruteur Pro.
create table public.employment_passes (
  id          uuid primary key default gen_random_uuid(),
  profile_id  uuid not null references public.profiles(id) on delete cascade,
  kind        text not null check (kind in ('recruiter_pass', 'recruiter_pro')),
  offer_code  text not null,
  label       text not null,
  starts_at   timestamptz not null,
  expires_at  timestamptz not null,
  granted_by  text not null check (granted_by in ('payment', 'admin')),
  payment_id  uuid unique references public.payments(id) on delete set null,
  created_at  timestamptz not null default now()
);

create index employment_passes_profile_idx on public.employment_passes (profile_id, expires_at desc);

-- Qui a obtenu le numéro de quel candidat, et comment (indicateur de mise
-- en relation, et droit de revoir le numéro plus tard).
create table public.employment_contacts (
  employer_id  uuid not null references public.profiles(id) on delete cascade,
  candidate_id uuid not null references public.profiles(id) on delete cascade,
  via          text not null check (via in ('candidature', 'pass', 'pro')),
  created_at   timestamptz not null default now(),
  primary key (employer_id, candidate_id)
);

create index employment_contacts_candidate_idx on public.employment_contacts (candidate_id);


-- =====================================================================
-- 6. DROITS ET POLITIQUES
-- =====================================================================
revoke all on public.employment_candidates, public.employment_offers,
              public.employment_applications, public.employment_passes,
              public.employment_contacts
  from anon, authenticated;

grant select on public.employment_candidates to authenticated;
grant insert, update, delete on public.employment_candidates to authenticated;

grant select on public.employment_offers to anon, authenticated;
grant insert (employer_id, employer_kind, employer_name, trade_id, title, description, contract_type,
              salary_min, salary_max, salary_period, currency, housed, fed, schedule, start_date,
              positions, country_code, city, neighborhood)
  on public.employment_offers to authenticated;
grant update (employer_kind, employer_name, trade_id, title, description, contract_type,
              salary_min, salary_max, salary_period, currency, housed, fed, schedule, start_date,
              positions, country_code, city, neighborhood)
  on public.employment_offers to authenticated;
grant delete on public.employment_offers to authenticated;

grant select on public.employment_applications to authenticated;
grant select on public.employment_passes       to authenticated;
grant select on public.employment_contacts     to authenticated;

alter table public.employment_candidates   enable row level security;
alter table public.employment_offers       enable row level security;
alter table public.employment_applications enable row level security;
alter table public.employment_passes       enable row level security;
alter table public.employment_contacts     enable row level security;

create policy employment_candidates_read on public.employment_candidates
  for select to authenticated
  using (is_visible or profile_id = (select auth.uid()) or (select public.is_admin()));
create policy employment_candidates_insert_own on public.employment_candidates
  for insert to authenticated with check (profile_id = (select auth.uid()));
create policy employment_candidates_update_own on public.employment_candidates
  for update to authenticated
  using (profile_id = (select auth.uid())) with check (profile_id = (select auth.uid()));
create policy employment_candidates_delete_own on public.employment_candidates
  for delete to authenticated using (profile_id = (select auth.uid()) or (select public.can_moderate()));

create policy employment_offers_read on public.employment_offers
  for select using (
    (status = 'publiee' and (expires_at is null or expires_at > now()))
    or employer_id = (select auth.uid())
    or (select public.is_admin()));
create policy employment_offers_insert_own on public.employment_offers
  for insert to authenticated with check (employer_id = (select auth.uid()));
create policy employment_offers_update_own on public.employment_offers
  for update to authenticated
  using (employer_id = (select auth.uid()) or (select public.can_moderate()))
  with check (employer_id = (select auth.uid()) or (select public.can_moderate()));
create policy employment_offers_delete_own on public.employment_offers
  for delete to authenticated
  using ((employer_id = (select auth.uid()) and status in ('en_attente_paiement', 'retiree', 'expiree'))
         or (select public.can_moderate()));

create policy employment_applications_read on public.employment_applications
  for select to authenticated
  using (candidate_id = (select auth.uid()) or employer_id = (select auth.uid()) or (select public.is_admin()));

create policy employment_passes_read on public.employment_passes
  for select to authenticated using (profile_id = (select auth.uid()) or (select public.is_admin()));

create policy employment_contacts_read on public.employment_contacts
  for select to authenticated
  using (employer_id = (select auth.uid()) or candidate_id = (select auth.uid()) or (select public.is_admin()));


-- =====================================================================
-- 7. RÉGLAGES
-- =====================================================================
insert into public.app_settings (key, value, description, control, label, group_name, sort_order, is_visible)
values
  ('emplois_enabled', 'false'::jsonb,
   'Affiche le module Emplois (employés de maison, restauration, hôtellerie).',
   'switch', 'Module Emplois', 'Emplois', 10, true),
  ('emplois_publication_payante', 'true'::jsonb,
   'À Non, publier une offre d''emploi est gratuit pour tous (utile au lancement). '
   'À Oui, l''offre est payante, sauf pour les abonnés Recruteur Pro.',
   'switch', 'Offres d''emploi payantes', 'Emplois', 20, true),
  ('emplois_premiere_offre_gratuite', 'true'::jsonb,
   'La toute première offre d''un employeur est publiée gratuitement.',
   'switch', 'Première offre gratuite', 'Emplois', 30, true),
  ('emplois_duree_offre', '30'::jsonb,
   'Durée d''une offre publiée gratuitement (une offre payée prend la durée de son tarif).',
   'number', 'Durée d''une offre gratuite', 'Emplois', 40, true)
on conflict (key) do nothing;

update public.app_settings set min_value = 7, max_value = 120, step = 1, suffix = 'jours'
 where key = 'emplois_duree_offre';


-- =====================================================================
-- 8. OUTILS
-- =====================================================================
create or replace function public.employment_active_pass(p_profile uuid, p_kind text default null)
returns public.employment_passes language sql stable security definer set search_path to 'public' as $$
  select p.* from public.employment_passes p
   where p.profile_id = p_profile and p.expires_at > now() and p.starts_at <= now()
     and (p_kind is null or p.kind = p_kind)
   order by (p.kind = 'recruiter_pro') desc, p.expires_at desc
   limit 1;
$$;

-- Prévient les candidats du métier, dans la ville de l'offre.
create or replace function public.employment_notify_candidates(p_offer uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
declare o public.employment_offers; t text; c record;
begin
  select * into o from public.employment_offers where id = p_offer;
  if o.id is null then return; end if;
  select name_fr into t from public.trades where id = o.trade_id;
  for c in
    select ec.profile_id from public.employment_candidates ec
     where ec.is_visible and o.trade_id = any(ec.trade_ids)
       and ec.country_code = o.country_code
       and lower(btrim(ec.city)) = lower(btrim(o.city))
       and ec.profile_id <> o.employer_id
     limit 300
  loop
    perform public.vehicles_notify(c.profile_id, 'employment_offer',
      'Nouvelle offre : ' || coalesce(t, 'emploi'),
      o.title || ' — ' || o.city || '. Postule gratuitement.',
      jsonb_build_object('route', 'job_offer', 'offer_id', o.id));
  end loop;
end $$;

-- Met une offre en ligne pour p_days jours (renouvelable : la durée s'ajoute).
create or replace function public.employment_activate_offer(p_offer uuid, p_days integer, p_payment uuid default null)
returns timestamptz language plpgsql security definer set search_path to 'public' as $$
declare o public.employment_offers; v_from timestamptz; v_until timestamptz;
begin
  select * into o from public.employment_offers where id = p_offer for update;
  if o.id is null then raise exception 'OFFER_UNKNOWN'; end if;
  v_from  := case when o.status = 'publiee' and o.expires_at > now() then o.expires_at else now() end;
  v_until := v_from + make_interval(days => greatest(p_days, 1));
  update public.employment_offers
     set status = 'publiee',
         published_at = coalesce(case when o.status = 'publiee' then o.published_at end, now()),
         expires_at = v_until,
         last_payment_id = coalesce(p_payment, last_payment_id)
   where id = o.id;
  if o.status <> 'publiee' then
    perform public.employment_notify_candidates(o.id);
  end if;
  perform public.vehicles_notify(o.employer_id, 'employment_offer', 'Offre en ligne',
    o.title || ' est visible jusqu''au ' || to_char(v_until, 'DD/MM/YYYY') || '.',
    jsonb_build_object('route', 'job_offer', 'offer_id', o.id));
  return v_until;
end $$;


-- =====================================================================
-- 9. EMPLOYEUR
-- =====================================================================
-- Publie l'offre si elle est gratuite (lancement, première offre,
-- abonné Pro) ; sinon rend 'paiement' et l'application ouvre le paiement.
create or replace function public.employment_publish(p_offer uuid)
returns text language plpgsql security definer set search_path to 'public' as $$
declare
  o       public.employment_offers;
  payante boolean;
  premiere boolean;
  days    integer;
begin
  select * into o from public.employment_offers where id = p_offer;
  if o.id is null or o.employer_id <> auth.uid() then raise exception 'OFFER_UNKNOWN'; end if;
  if o.status not in ('en_attente_paiement', 'retiree', 'expiree') then raise exception 'OFFER_STATUS'; end if;
  if (select is_suspended from public.profiles where id = auth.uid()) then raise exception 'ACCOUNT_SUSPENDED'; end if;

  payante  := coalesce((public.app_setting('emplois_publication_payante', 'true'::jsonb))::text::boolean, true);
  premiere := coalesce((public.app_setting('emplois_premiere_offre_gratuite', 'true'::jsonb))::text::boolean, true)
              and not exists (select 1 from public.employment_offers x
                               where x.employer_id = o.employer_id and x.published_at is not null);
  days     := coalesce((public.app_setting('emplois_duree_offre', '30'::jsonb) #>> '{}')::int, 30);

  -- `.id is not null` et non `is not null` : sur un type composite, ce
  -- dernier exige que TOUS les champs soient renseignés.
  if not payante or premiere or (public.employment_active_pass(o.employer_id, 'recruiter_pro')).id is not null then
    perform public.employment_activate_offer(o.id, days);
    return 'publiee';
  end if;

  update public.employment_offers set status = 'en_attente_paiement' where id = o.id;
  return 'paiement';
end $$;

-- L'employeur déclare le poste pourvu, ou retire l'offre.
create or replace function public.employment_set_offer_status(p_offer uuid, p_status text)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if p_status not in ('pourvue', 'retiree') then raise exception 'STATUS_UNKNOWN'; end if;
  update public.employment_offers set status = p_status
   where id = p_offer and employer_id = auth.uid() and status in ('publiee', 'en_attente_paiement');
  if not found then raise exception 'OFFER_STATUS'; end if;
end $$;

create or replace function public.employment_answer_application(p_application uuid, p_status text, p_note text default null)
returns void language plpgsql security definer set search_path to 'public' as $$
declare a public.employment_applications; o public.employment_offers;
begin
  if p_status not in ('retenue', 'refusee') then raise exception 'STATUS_UNKNOWN'; end if;
  select * into a from public.employment_applications where id = p_application for update;
  if a.id is null or a.employer_id <> auth.uid() then raise exception 'APPLICATION_UNKNOWN'; end if;
  if a.status = 'retiree' then raise exception 'APPLICATION_WITHDRAWN'; end if;
  update public.employment_applications
     set status = p_status, employer_note = nullif(btrim(coalesce(p_note, '')), '')
   where id = a.id;
  select * into o from public.employment_offers where id = a.offer_id;
  perform public.vehicles_notify(a.candidate_id, 'employment_application',
    case p_status when 'retenue' then 'Candidature retenue' else 'Candidature non retenue' end,
    o.title || case when p_status = 'retenue'
                    then ' — l''employeur va te contacter. Tu peux aussi voir son numéro.'
                    else coalesce(' — ' || nullif(btrim(coalesce(p_note, '')), ''), '') end,
    jsonb_build_object('route', 'job_application', 'application_id', a.id, 'offer_id', o.id));
end $$;

-- Numéro d'un candidat : si tu es le candidat, un admin, un employeur
-- chez qui il a postulé, ou un recruteur avec un pass actif.
create or replace function public.employment_candidate_contact(p_candidate uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); pass public.employment_passes; cd public.contact_details;
begin
  if me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from public.employment_candidates c where c.profile_id = p_candidate) then
    raise exception 'CANDIDATE_UNKNOWN';
  end if;

  if me <> p_candidate and not public.is_admin()
     and not exists (select 1 from public.employment_contacts x
                      where x.employer_id = me and x.candidate_id = p_candidate) then
    pass := public.employment_active_pass(me);
    if pass.id is null then raise exception 'PASS_REQUIRED'; end if;
    insert into public.employment_contacts (employer_id, candidate_id, via)
    values (me, p_candidate, case pass.kind when 'recruiter_pro' then 'pro' else 'pass' end)
    on conflict do nothing;
  end if;

  select * into cd from public.contact_details where profile_id = p_candidate;
  return jsonb_build_object('phone', cd.phone, 'whatsapp', cd.whatsapp,
    'full_name', (select full_name from public.profiles where id = p_candidate));
end $$;


-- =====================================================================
-- 10. CANDIDAT
-- =====================================================================
create or replace function public.employment_apply(p_offer uuid, p_message text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare o public.employment_offers; a public.employment_applications; who text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from public.employment_candidates c where c.profile_id = auth.uid()) then
    raise exception 'CANDIDATE_PROFILE_REQUIRED';
  end if;
  select * into o from public.employment_offers where id = p_offer;
  if o.id is null or o.status <> 'publiee' or (o.expires_at is not null and o.expires_at <= now()) then
    raise exception 'OFFER_CLOSED';
  end if;
  if o.employer_id = auth.uid() then raise exception 'OFFER_OWN'; end if;

  insert into public.employment_applications (offer_id, candidate_id, employer_id, message)
  values (o.id, auth.uid(), o.employer_id, nullif(btrim(coalesce(p_message, '')), ''))
  on conflict (offer_id, candidate_id) do update
     set status = 'envoyee', message = excluded.message
   where employment_applications.status = 'retiree'
  returning * into a;
  if a.id is null then raise exception 'ALREADY_APPLIED'; end if;

  -- Postuler, c'est accepter que l'employeur voie son numéro.
  insert into public.employment_contacts (employer_id, candidate_id, via)
  values (o.employer_id, auth.uid(), 'candidature') on conflict do nothing;

  update public.employment_offers set applications_count = applications_count + 1 where id = o.id;

  select full_name into who from public.profiles where id = auth.uid();
  perform public.vehicles_notify(o.employer_id, 'employment_application', 'Nouvelle candidature',
    coalesce(split_part(who, ' ', 1), 'Un candidat') || ' a postulé à « ' || o.title || ' ».',
    jsonb_build_object('route', 'job_offer_applications', 'offer_id', o.id));
  return to_jsonb(a);
end $$;

create or replace function public.employment_withdraw(p_application uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  update public.employment_applications set status = 'retiree'
   where id = p_application and candidate_id = auth.uid() and status in ('envoyee', 'retenue');
  if not found then raise exception 'APPLICATION_UNKNOWN'; end if;
end $$;

-- Numéro de l'employeur, une fois la candidature retenue.
create or replace function public.employment_employer_contact(p_application uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare a public.employment_applications; o public.employment_offers; cd public.contact_details;
begin
  select * into a from public.employment_applications where id = p_application;
  if a.id is null or a.candidate_id <> auth.uid() then raise exception 'APPLICATION_UNKNOWN'; end if;
  if a.status <> 'retenue' then raise exception 'APPLICATION_NOT_RETAINED'; end if;
  select * into o from public.employment_offers where id = a.offer_id;
  select * into cd from public.contact_details where profile_id = a.employer_id;
  return jsonb_build_object('phone', cd.phone, 'whatsapp', cd.whatsapp,
    'name', coalesce(o.employer_name, (select full_name from public.profiles where id = a.employer_id)));
end $$;


-- =====================================================================
-- 11. CONSULTATION
-- =====================================================================
create or replace function public.employment_browse_offers(
  p_country text default null, p_city text default null, p_trade smallint default null,
  p_contract text default null, p_query text default null,
  p_limit integer default 40, p_offset integer default 0)
returns table (
  id uuid, employer_id uuid, employer_kind text, employer_name text, trade_id smallint, trade_name text,
  title text, contract_type text, salary_min numeric, salary_max numeric, salary_period text,
  currency text, housed boolean, fed boolean, city text, neighborhood text, country_code text,
  positions smallint, start_date date, published_at timestamptz, applications_count integer)
language sql stable security definer set search_path to 'public' as $$
  select o.id, o.employer_id, o.employer_kind, o.employer_name, o.trade_id, t.name_fr,
         o.title, o.contract_type, o.salary_min, o.salary_max, o.salary_period,
         o.currency, o.housed, o.fed, o.city, o.neighborhood, o.country_code,
         o.positions, o.start_date, o.published_at, o.applications_count
    from public.employment_offers o
    join public.trades t on t.id = o.trade_id
   where o.status = 'publiee' and (o.expires_at is null or o.expires_at > now())
     and (p_country is null or o.country_code = upper(p_country))
     and (p_city is null or btrim(p_city) = '' or o.city ilike btrim(p_city))
     and (p_trade is null or o.trade_id = p_trade)
     and (p_contract is null or o.contract_type = p_contract)
     and (p_query is null or btrim(p_query) = ''
          or (o.title || ' ' || t.name_fr || ' ' || coalesce(o.description, '')) ilike '%' || btrim(p_query) || '%')
   order by o.published_at desc nulls last
   limit least(greatest(coalesce(p_limit, 40), 1), 100)
  offset greatest(coalesce(p_offset, 0), 0);
$$;

-- Profils publics : prénom seulement, jamais le numéro.
create or replace function public.employment_browse_candidates(
  p_country text default null, p_city text default null, p_trade smallint default null,
  p_contract text default null, p_query text default null,
  p_limit integer default 40, p_offset integer default 0)
returns table (
  profile_id uuid, first_name text, avatar_url text, headline text, trade_ids smallint[],
  trade_names text[], years_experience smallint, contract_types text[], housed_ok boolean,
  salary_expected numeric, currency text, city text, neighborhood text, available_from date,
  updated_at timestamptz)
language sql stable security definer set search_path to 'public' as $$
  select c.profile_id, split_part(btrim(p.full_name), ' ', 1), p.avatar_url, c.headline, c.trade_ids,
         array(select t.name_fr from public.trades t where t.id = any(c.trade_ids) order by t.name_fr),
         c.years_experience, c.contract_types, c.housed_ok, c.salary_expected, c.currency,
         c.city, c.neighborhood, c.available_from, c.updated_at
    from public.employment_candidates c
    join public.profiles p on p.id = c.profile_id
   where c.is_visible and not p.is_suspended
     and (p_country is null or c.country_code = upper(p_country))
     and (p_city is null or btrim(p_city) = '' or c.city ilike btrim(p_city))
     and (p_trade is null or p_trade = any(c.trade_ids))
     and (p_contract is null or p_contract = any(c.contract_types))
     and (p_query is null or btrim(p_query) = ''
          or (c.headline || ' ' || coalesce(c.bio, '')) ilike '%' || btrim(p_query) || '%')
   order by c.updated_at desc
   limit least(greatest(coalesce(p_limit, 40), 1), 100)
  offset greatest(coalesce(p_offset, 0), 0);
$$;

create or replace function public.employment_register_view(p_offer uuid)
returns void language sql security definer set search_path to 'public' as $$
  update public.employment_offers set views_count = views_count + 1
   where id = p_offer and status = 'publiee' and employer_id is distinct from auth.uid();
$$;

-- Tout ce que l'espace Emplois affiche en une requête.
create or replace function public.my_employment()
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object(
    'candidate', (select to_jsonb(c) from public.employment_candidates c where c.profile_id = auth.uid()),
    'pass', (select to_jsonb(p) from public.employment_active_pass(auth.uid()) p where p.id is not null),
    'offers', (select count(*) from public.employment_offers o where o.employer_id = auth.uid()),
    'new_applications', (select count(*) from public.employment_applications a
                          where a.employer_id = auth.uid() and a.status = 'envoyee'),
    'my_applications', (select count(*) from public.employment_applications a
                         where a.candidate_id = auth.uid() and a.status <> 'retiree'));
$$;


-- =====================================================================
-- 12. PAIEMENT
-- =====================================================================
create or replace function public.employment_grant_offer(
  p_profile uuid, p_code text, p_job_offer uuid, p_by text, p_payment uuid default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare o public.vehicle_offers; v_from timestamptz; v_until timestamptz; jo public.employment_offers;
begin
  select * into o from public.vehicle_offer_price(
    (select country_code from public.profiles where id = p_profile), p_code);
  if o.code is null or o.kind not in ('job_offer', 'recruiter_pass', 'recruiter_pro') then
    raise exception 'OFFER_UNKNOWN';
  end if;

  if o.kind = 'job_offer' then
    select * into jo from public.employment_offers where id = p_job_offer;
    if jo.id is null or jo.employer_id <> p_profile then raise exception 'OFFER_UNKNOWN'; end if;
    v_until := public.employment_activate_offer(jo.id, o.duration_days, p_payment);
    return jsonb_build_object('kind', o.kind, 'until', v_until);
  end if;

  select greatest(now(), coalesce(max(x.expires_at), now())) into v_from
    from public.employment_passes x
   where x.profile_id = p_profile and x.kind = o.kind and x.expires_at > now();
  v_until := v_from + make_interval(days => o.duration_days);

  insert into public.employment_passes (profile_id, kind, offer_code, label, starts_at, expires_at, granted_by, payment_id)
  values (p_profile, o.kind, o.code, o.label, v_from, v_until, p_by, p_payment);

  perform public.vehicles_notify(p_profile, 'employment_pass', o.label || ' activé',
    'Valable jusqu''au ' || to_char(v_until, 'DD/MM/YYYY') || '.',
    jsonb_build_object('route', 'employment_space'));
  return jsonb_build_object('kind', o.kind, 'until', v_until);
end $$;

-- Appelée par payment-webhook. Rejouable sans effet.
create or replace function public.employment_apply_payment(p_payment uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare p public.payments;
begin
  select * into p from public.payments where id = p_payment for update;
  if not found then raise exception 'PAYMENT_UNKNOWN'; end if;
  if p.status <> 'success' then raise exception 'PAYMENT_NOT_SUCCESS'; end if;
  if p.purpose::text <> 'employment' then raise exception 'PAYMENT_PURPOSE'; end if;
  if exists (select 1 from public.employment_passes where payment_id = p.id)
     or exists (select 1 from public.employment_offers where last_payment_id = p.id) then
    return jsonb_build_object('already', true);
  end if;
  return public.employment_grant_offer(p.profile_id, p.metadata->>'offer_code',
    nullif(p.metadata->>'job_offer_id', '')::uuid, 'payment', p.id);
end $$;

-- Paiement reçu hors application. Le bénéficiaire est désigné par son pseudo.
create or replace function public.admin_grant_employment_offer(p_username text, p_code text, p_job_offer uuid default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pid uuid;
begin
  if not public.is_superadmin() then raise exception 'FORBIDDEN'; end if;
  select id into pid from public.profiles where lower(username) = lower(btrim(p_username));
  if pid is null then raise exception 'PROFILE_NOT_FOUND'; end if;
  return public.employment_grant_offer(pid, p_code, p_job_offer, 'admin', null);
end $$;

create or replace function public.admin_suspend_job_offer(p_offer uuid, p_notes text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare o public.employment_offers;
begin
  if not public.can_moderate() then raise exception 'FORBIDDEN'; end if;
  update public.employment_offers set status = 'suspendue', admin_notes = nullif(btrim(coalesce(p_notes, '')), '')
   where id = p_offer returning * into o;
  if o.id is null then raise exception 'OFFER_UNKNOWN'; end if;
  perform public.vehicles_notify(o.employer_id, 'employment_offer', 'Offre suspendue',
    o.title || coalesce(' — ' || o.admin_notes, ''), jsonb_build_object('route', 'employment_space'));
end $$;

create or replace function public.employment_expire()
returns integer language plpgsql security definer set search_path to 'public' as $$
declare n integer;
begin
  update public.employment_offers set status = 'expiree'
   where status = 'publiee' and expires_at is not null and expires_at <= now();
  get diagnostics n = row_count;
  return n;
end $$;


-- =====================================================================
-- 13. DROITS D'EXÉCUTION
-- =====================================================================
revoke all on function public.employment_active_pass(uuid, text)            from public, anon, authenticated;
revoke all on function public.employment_notify_candidates(uuid)            from public, anon, authenticated;
revoke all on function public.employment_activate_offer(uuid, integer, uuid) from public, anon, authenticated;
revoke all on function public.employment_grant_offer(uuid, text, uuid, text, uuid) from public, anon, authenticated;
revoke all on function public.employment_apply_payment(uuid)                from public, anon, authenticated;
revoke all on function public.employment_expire()                           from public, anon, authenticated;
grant execute on function public.employment_apply_payment(uuid) to service_role;
grant execute on function public.employment_expire()            to service_role;

revoke all on function public.employment_publish(uuid)                          from public, anon;
revoke all on function public.employment_set_offer_status(uuid, text)           from public, anon;
revoke all on function public.employment_answer_application(uuid, text, text)   from public, anon;
revoke all on function public.employment_candidate_contact(uuid)                from public, anon;
revoke all on function public.employment_apply(uuid, text)                      from public, anon;
revoke all on function public.employment_withdraw(uuid)                         from public, anon;
revoke all on function public.employment_employer_contact(uuid)                 from public, anon;
revoke all on function public.employment_browse_candidates(text, text, smallint, text, text, integer, integer) from public, anon;
revoke all on function public.my_employment()                                   from public, anon;
revoke all on function public.admin_grant_employment_offer(text, text, uuid)    from public, anon;
revoke all on function public.admin_suspend_job_offer(uuid, text)               from public, anon;

grant execute on function
  public.employment_publish(uuid),
  public.employment_set_offer_status(uuid, text),
  public.employment_answer_application(uuid, text, text),
  public.employment_candidate_contact(uuid),
  public.employment_apply(uuid, text),
  public.employment_withdraw(uuid),
  public.employment_employer_contact(uuid),
  public.employment_browse_candidates(text, text, smallint, text, text, integer, integer),
  public.my_employment(),
  public.admin_grant_employment_offer(text, text, uuid),
  public.admin_suspend_job_offer(uuid, text)
to authenticated;

grant execute on function public.employment_browse_offers(text, text, smallint, text, text, integer, integer)
  to anon, authenticated;
grant execute on function public.employment_register_view(uuid) to anon, authenticated;


-- =====================================================================
-- 14. TÂCHE DE NUIT
-- =====================================================================
select cron.schedule('ticonnect-employment-expire', '20 3 * * *', $$ select public.employment_expire(); $$);
