import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/services/premium.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/common.dart';

/// What Premium gives and whether this player has it. Buying it is not in
/// the app yet (it will come through Google Play), so for now this page
/// only explains, and thanks the players who were given Premium.
class PremiumScreen extends StatelessWidget {
  const PremiumScreen({super.key});

  static String _date(DateTime d) =>
      '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}';

  @override
  Widget build(BuildContext context) {
    final premium = Services.of(context).premium;
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: const Text('Premium')),
      extendBodyBehindAppBar: true,
      body: GameBackground(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([premium]),
            builder: (context, _) {
              final active = premium?.active ?? false;
              final until = premium?.until;
              return ListView(
                padding: const EdgeInsets.all(Space.lg),
                children: [
                  const SizedBox(height: Space.md),
                  const Text(
                    '👑',
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontSize: 56),
                  ),
                  const GoldText(
                    'ChitPlay Premium',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    active
                        ? until == null
                              ? 'You have Premium. Thank you!'
                              : 'You have Premium until ${_date(until)}. '
                                    'Thank you!'
                        : 'Coming soon to Google Play. Every game stays '
                              'free to play.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: active ? c.marigold : c.muted,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: Space.xl),
                  Panel(
                    padding: const EdgeInsets.symmetric(vertical: Space.xs),
                    child: Column(
                      children: [
                        for (final (emoji, title, text) in premiumPerks)
                          ListTile(
                            leading: Text(
                              emoji,
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(fontSize: 28),
                            ),
                            title: Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            subtitle: Text(
                              text,
                              style: TextStyle(color: c.muted),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
