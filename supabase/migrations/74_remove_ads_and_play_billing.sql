-- =====================================================================
-- 74_remove_ads_and_play_billing.sql — Fin de la publicité et de Google Play
--
-- Décision du 9 décembre 2026 : la publicité AdMob n'a rien rapporté
-- depuis le lancement, et le modèle ne convient pas à nos marchés. Le
-- revenu repose désormais sur les annonceurs (module Véhicules,
-- migration 73), payés par FedaPay / GeniusPay.
--
-- PUBLICITÉ — coupée, pas encore supprimée
--   Les versions de l'application déjà installées lisent `ad_placements`
--   au démarrage. Éteindre chaque emplacement arrête la publicité chez
--   elles aussi, sans attendre la mise à jour. Les tables et fonctions
--   publicitaires restent en place tant que ces versions circulent : les
--   supprimer ferait échouer leurs appels. Une migration ultérieure les
--   retirera.
--
-- GOOGLE PLAY BILLING — supprimé
--   Le socle n'a jamais servi (catalogue vide, aucun achat, aucune Edge
--   Function de vérification). Aucune version publiée ne l'appelle.
--   La valeur 'google_play' de l'enum payment_provider reste : PostgreSQL
--   ne sait pas retirer une valeur d'enum, et elle est inoffensive.
-- =====================================================================

-- 1. Réglages publicitaires : neutres pour les anciennes versions, et
--    retirés de l'écran des réglages.
update public.app_settings set value = '"off"'::jsonb
 where key in ('client_job_ad_placement', 'worker_apply_ad_placement');
update public.app_settings set value = 'false'::jsonb
 where key = 'worker_apply_ad_enabled';
update public.app_settings set is_visible = false
 where group_name = 'Publicité'
    or key in ('boost_duration_hours', 'boost_max_hours');

-- 2. Tous les emplacements éteints.
update public.ad_placements set is_enabled = false where is_enabled;

-- 3. L'immobilier ne s'ouvre plus contre une vidéo.
update public.app_settings set value = '"gratuit"'::jsonb
 where key = 'realty_unlock_mode' and value = '"video"'::jsonb;
update public.app_settings set
  choices = '[{"value":"gratuit","label":"Gratuit"},
              {"value":"payant","label":"Payant"}]'::jsonb,
  description = 'Comment un acheteur ouvre une annonce. Gratuit : d''un geste. '
                'Payant : non branché.'
 where key = 'realty_unlock_mode';

-- 4. Google Play Billing.
drop function if exists public.apply_play_purchase(text, timestamptz, boolean, jsonb);
drop function if exists public.record_play_purchase(text, text, text);
drop function if exists public.reject_play_purchase(text, text);
drop table if exists public.play_purchases;
drop table if exists public.play_products;
