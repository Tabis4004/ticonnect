// =====================================================================
// create-payment — Initie un paiement (abonnement ouvrier ou offre annonceur)
//
// Cette fonction existe pour une raison simple : les clés secrètes des
// fournisseurs ne doivent jamais atteindre le téléphone. Un APK se
// décompile, et une clé `sk_live_…` extraite d'une application permet de
// créer des transactions au nom du marchand.
//
// Le montant n'est pas non plus transmis par le client : il est relu en
// base côté serveur (`plan_prices` pour les ouvriers, `vehicle_offers`
// pour les annonceurs). Sans cette précaution, une requête modifiée
// achèterait un abonnement pour un franc.
//
// Corps attendu :
//   { purpose: 'subscription', plan, billing_period, provider }
//   { purpose: 'dealer_plan',   offer_code, provider }
//   { purpose: 'vehicle_boost', offer_code, vehicle_id, provider }
//   { purpose: 'employment',    offer_code, job_offer_id?, provider }
//     (offre d'emploi, pass recruteur ou abonnement Recruteur Pro)
// `purpose` absent = 'subscription' (compatibilité avec les versions
// déjà installées de l'application).
//
// Déploiement :
//   supabase functions deploy create-payment
// (avec vérification du JWT : seul un utilisateur connecté peut payer)
// =====================================================================

import { createClient } from 'jsr:@supabase/supabase-js@2';
import { initPayment, type Provider } from '../_shared/providers.ts';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json' },
  });

interface Charge {
  amount: number;
  currency: string;
  description: string;
  metadata: Record<string, string>;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'Méthode non autorisée' }, 405);

  try {
    const authHeader = req.headers.get('Authorization') ?? '';
    if (!authHeader) return json({ error: 'Non authentifié' }, 401);

    // Client « utilisateur » : sert uniquement à savoir qui appelle.
    const asUser = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_ANON_KEY')!,
      { global: { headers: { Authorization: authHeader } },
        auth: { persistSession: false } },
    );

    const { data: userData } = await asUser.auth.getUser();
    const user = userData?.user;
    if (!user) return json({ error: 'Non authentifié' }, 401);

    const body = await req.json();
    const purpose = String(body.purpose ?? 'subscription');
    const provider = String(body.provider ?? 'geniuspay') as Provider;

    if (!['subscription', 'dealer_plan', 'vehicle_boost', 'employment'].includes(purpose)) {
      return json({ error: 'Objet de paiement inconnu' }, 400);
    }
    if (!['fedapay', 'geniuspay'].includes(provider)) {
      return json({ error: 'Fournisseur inconnu' }, 400);
    }

    const admin = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
      { auth: { persistSession: false } },
    );

    const { data: profile } = await admin
      .from('profiles')
      .select('id, full_name, country_code, is_suspended')
      .eq('id', user.id)
      .maybeSingle();

    if (!profile) return json({ error: 'Profil introuvable' }, 404);
    if (profile.is_suspended) return json({ error: 'Compte suspendu' }, 403);

    let charge: Charge;

    if (purpose === 'subscription') {
      const plan = String(body.plan ?? '');
      const period = String(body.billing_period ?? 'monthly');
      if (!['pro', 'premium'].includes(plan)) {
        return json({ error: 'Plan inconnu' }, 400);
      }
      if (!['monthly', 'annual'].includes(period)) {
        return json({ error: 'Périodicité inconnue' }, 400);
      }

      // Le tarif vient de la base, jamais de la requête.
      const { data: priceRows } = await admin.rpc('plan_price', {
        p_country: profile.country_code,
        p_plan: plan,
        p_period: period,
      });
      const price = Array.isArray(priceRows) ? priceRows[0] : priceRows;
      if (!price?.amount) {
        return json({ error: 'Aucun tarif défini pour ce pays' }, 404);
      }

      const label = plan === 'premium' ? 'Premium' : 'Pro';
      const periodLabel = period === 'annual' ? 'annuel' : 'mensuel';
      charge = {
        amount: Number(price.amount),
        currency: String(price.currency),
        description: `TiConnect ${label} — abonnement ${periodLabel}`,
        metadata: { plan, billing_period: period },
      };
    } else if (purpose === 'employment') {
      // Module Emplois : offre d'emploi, pass recruteur, Recruteur Pro.
      const code = String(body.offer_code ?? '');
      const { data: offerRows } = await admin.rpc('vehicle_offer_price', {
        p_country: profile.country_code,
        p_code: code,
      });
      const offer = Array.isArray(offerRows) ? offerRows[0] : offerRows;
      if (!offer?.amount || !['job_offer', 'recruiter_pass', 'recruiter_pro'].includes(offer.kind)) {
        return json({ error: 'Offre inconnue' }, 404);
      }

      const metadata: Record<string, string> = { offer_code: code };
      let description = `TiConnect — ${offer.label}`;

      if (offer.kind === 'job_offer') {
        const jobOfferId = String(body.job_offer_id ?? '');
        const { data: jobOffer } = await admin
          .from('employment_offers')
          .select('id, employer_id, status, title')
          .eq('id', jobOfferId)
          .maybeSingle();
        if (!jobOffer || jobOffer.employer_id !== user.id) {
          return json({ error: 'Offre d\'emploi introuvable' }, 404);
        }
        if (!['en_attente_paiement', 'retiree', 'expiree', 'publiee'].includes(jobOffer.status)) {
          return json({ error: 'Cette offre ne peut pas être payée' }, 409);
        }
        metadata.job_offer_id = jobOffer.id;
        description = `TiConnect — Offre d'emploi : ${jobOffer.title}`;
      }

      charge = {
        amount: Number(offer.amount),
        currency: String(offer.currency),
        description,
        metadata,
      };
    } else {
      // Offres annonceurs du module Véhicules.
      const code = String(body.offer_code ?? '');
      const { data: offerRows } = await admin.rpc('vehicle_offer_price', {
        p_country: profile.country_code,
        p_code: code,
      });
      const offer = Array.isArray(offerRows) ? offerRows[0] : offerRows;
      if (!offer?.amount || offer.kind !== purpose) {
        return json({ error: 'Offre inconnue' }, 404);
      }

      const { data: dealer } = await admin
        .from('vehicle_dealers')
        .select('profile_id, status')
        .eq('profile_id', user.id)
        .maybeSingle();
      if (!dealer) return json({ error: 'Espace annonceur introuvable' }, 404);
      if (dealer.status !== 'valide') {
        return json({ error: 'Compte annonceur pas encore validé' }, 403);
      }

      const metadata: Record<string, string> = { offer_code: code };
      let description = `TiConnect — ${offer.label}`;

      if (purpose === 'vehicle_boost') {
        const vehicleId = String(body.vehicle_id ?? '');
        const { data: vehicle } = await admin
          .from('vehicles')
          .select('id, dealer_id, status, title')
          .eq('id', vehicleId)
          .maybeSingle();
        if (!vehicle || vehicle.dealer_id !== user.id) {
          return json({ error: 'Véhicule introuvable' }, 404);
        }
        if (vehicle.status !== 'publiee') {
          return json({ error: 'Seul un véhicule en ligne peut être mis à la une' }, 409);
        }
        metadata.vehicle_id = vehicle.id;
        description = `TiConnect — ${offer.label} : ${vehicle.title}`;
      }

      charge = {
        amount: Number(offer.amount),
        currency: String(offer.currency),
        description,
        metadata,
      };
    }

    const { data: contact } = await admin
      .from('contact_details')
      .select('phone, email')
      .eq('profile_id', user.id)
      .maybeSingle();

    const init = await initPayment({
      provider,
      amount: charge.amount,
      currency: charge.currency,
      description: charge.description,
      customerName: profile.full_name,
      customerPhone: contact?.phone ?? null,
      customerEmail: contact?.email ?? null,
      countryCode: profile.country_code,
      successUrl: Deno.env.get('PAYMENT_SUCCESS_URL') ?? null,
      errorUrl: Deno.env.get('PAYMENT_ERROR_URL') ?? null,
      metadata: { profile_id: user.id, purpose, ...charge.metadata },
    });

    // La ligne de paiement n'est écrite qu'une fois la référence connue :
    // `payments` impose l'unicité de (provider, provider_ref), un
    // marqueur temporaire créerait des collisions.
    const { error: insertError } = await admin.from('payments').insert({
      profile_id: user.id,
      provider,
      provider_ref: init.reference,
      amount: charge.amount,
      currency: charge.currency,
      purpose,
      status: 'pending',
      metadata: charge.metadata,
    });

    if (insertError) {
      console.error('create-payment insert', insertError);
      return json({ error: "Impossible d'enregistrer le paiement" }, 500);
    }

    return json({
      reference: init.reference,
      checkout_url: init.checkoutUrl,
      amount: charge.amount,
      currency: charge.currency,
    });
  } catch (e) {
    console.error('create-payment', e);
    return json({ error: (e as Error).message ?? 'Erreur interne' }, 500);
  }
});
