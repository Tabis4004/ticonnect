-- =====================================================================
-- 75_employment_payment_purpose.sql — Objet de paiement du module Emplois
--
-- Migration à part : PostgreSQL refuse d'employer une valeur d'enum dans
-- la transaction qui l'a créée.
-- =====================================================================

alter type public.payment_purpose add value if not exists 'employment';
