-- =====================================================================
-- 72_vehicles_payment_purposes.sql — Deux nouveaux objets de paiement
--
-- Les annonceurs du module Véhicules paient deux choses : un abonnement
-- (un quota de véhicules en ligne) et une mise en avant (un véhicule « à
-- la une »). Ces valeurs sont ajoutées dans une migration à part :
-- PostgreSQL refuse d'employer une valeur d'enum dans la transaction qui
-- l'a créée.
-- =====================================================================

alter type public.payment_purpose add value if not exists 'dealer_plan';
alter type public.payment_purpose add value if not exists 'vehicle_boost';
