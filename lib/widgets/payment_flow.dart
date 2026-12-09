import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/formatters.dart';
import '../services/billing_service.dart';
import 'common.dart';

/// Paiement d'un tarif de la plateforme (annonceurs auto, emplois…) :
/// choix du moyen, page de paiement externe, puis attente de la
/// confirmation du webhook.
///
/// Rend `true` si le paiement est confirmé. Le droit acheté est posé par
/// le serveur, jamais par l'application.
Future<bool> runCheckout(
  BuildContext context, {
  required String label,
  required num amount,
  required String currency,
  required Future<CheckoutSession> Function(String provider) start,
  required String Function(Object error) errorText,
}) async {
  final provider = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
          child: Text('$label — ${Fmt.money(amount, currency)}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text('Comment veux-tu payer ?', style: TextStyle(color: Colors.black54)),
        ),
        ListTile(
          leading: const Icon(Icons.account_balance_wallet_outlined),
          title: const Text('Mobile Money et carte'),
          subtitle: const Text('Wave, Orange, MTN, Moov, carte bancaire'),
          onTap: () => Navigator.pop(ctx, 'geniuspay'),
        ),
        ListTile(
          leading: const Icon(Icons.phone_android_outlined),
          title: const Text('FedaPay'),
          subtitle: const Text('Flooz, Mixx, MTN, carte'),
          onTap: () => Navigator.pop(ctx, 'fedapay'),
        ),
        const SizedBox(height: 12),
      ]),
    ),
  );
  if (provider == null || !context.mounted) return false;

  CheckoutSession? session;
  try {
    session = await start(provider);
    final opened =
        await launchUrl(Uri.parse(session.checkoutUrl), mode: LaunchMode.externalApplication);
    if (!opened) throw Exception('Impossible d\'ouvrir la page de paiement.');
  } catch (e) {
    if (context.mounted) showError(context, errorText(e));
    return false;
  }
  if (!context.mounted) return false;
  final reference = session.reference;

  var confirmed = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      () async {
        for (var i = 0; i < 40; i++) {
          await Future.delayed(const Duration(seconds: 3));
          String? status;
          try {
            status = await BillingService.paymentStatus(reference);
          } catch (_) {}
          if (status == 'success') {
            confirmed = true;
            break;
          }
          if (status == 'failed') break;
          if (!ctx.mounted) return;
        }
        if (ctx.mounted) Navigator.pop(ctx);
      }();
      return AlertDialog(
        title: const Text('Paiement en cours'),
        content: const Column(mainAxisSize: MainAxisSize.min, children: [
          Loading(),
          SizedBox(height: 14),
          Text(
            'Termine le paiement dans la fenêtre qui vient de s\'ouvrir. '
            'Cet écran se met à jour tout seul.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        ],
      );
    },
  );

  if (context.mounted) {
    if (confirmed) {
      showOk(context, 'Paiement confirmé. $label activé.');
    } else {
      showError(context,
          'Paiement non confirmé pour l\'instant. S\'il a abouti, l\'achat s\'activera de lui-même.');
    }
  }
  return confirmed;
}
