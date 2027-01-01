import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/guide.dart';
import '../core/ops.dart';
import '../core/repair.dart';
import 'controller.dart';
import 'plain_text.dart';

/// What the needed parts cost in all, per currency: "12.50 USD + 30.00 PLN".
String totalPrice(List<Part> parts) {
  final sums = <String, double>{};
  for (final p in parts) {
    if (p.optional || p.price == null) continue;
    sums[p.currency] = (sums[p.currency] ?? 0) + p.price!;
  }
  return [
    for (final MapEntry(:key, :value) in sums.entries)
      '${value.toStringAsFixed(2)} $key',
  ].join(' + ');
}

/// All the user needs, with what it costs and where. What is in the house
/// already is ticked off; the rest is to buy.
class BuyView extends StatelessWidget {
  const BuyView({required this.app, required this.repair, super.key});

  final AppController app;
  final Repair repair;

  @override
  Widget build(BuildContext context) {
    final guide = repair.guide!;
    if (guide.parts.isEmpty) {
      return const EmptyState(
        icon: Icons.shopping_basket_outlined,
        title: 'Nothing',
        message: '',
      );
    }
    final missing = repair.missing;
    final needed = guide.parts.where((p) => !p.optional).length;
    final total = totalPrice(missing);
    final style = Theme.of(context).textTheme.titleMedium;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md) + AppPage.room,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(
              missing.isEmpty
                  ? Icons.check_circle_outline
                  : Icons.shopping_basket_outlined,
            ),
            if (needed > 0)
              Text('${needed - missing.length}/$needed', style: style),
            if (total.isNotEmpty) Text('≈ $total', style: style),
          ],
        ),
        for (final p in guide.parts)
          _PartCard(
            p,
            guide.glossary,
            have: repair.have.contains(p.what),
            onHave: (have) => app.act(
              SetHave(
                repairId: repair.id,
                at: app.now().toUtc(),
                what: p.what,
                have: have,
              ),
            ),
          ),
      ],
    );
  }
}

class _PartCard extends StatelessWidget {
  const _PartCard(
    this.part,
    this.glossary, {
    required this.have,
    required this.onHave,
  });

  final Part part;
  final List<GlossaryEntry> glossary;
  final bool have;
  final ValueChanged<bool> onHave;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: const EdgeInsets.all(AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.xs,
        children: [
          PlainText(
            part.what,
            glossary: glossary,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          PlainText(part.why, glossary: glossary),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Have'),
            value: have,
            onChanged: (now) => onHave(now!),
          ),
          if (!have) ..._shop(context),
        ],
      ),
    );
  }

  /// What to buy, for how much and where.
  List<Widget> _shop(BuildContext context) {
    final price = part.price;
    final link = part.link;
    return [
      SelectableText(part.exactName),
      Text(
        price == null
            ? 'Unpriced'
            : [
                '${price.toStringAsFixed(2)} ${part.currency}',
                if (part.shop.isNotEmpty) part.shop,
                if (part.checkedOn.isNotEmpty) part.checkedOn,
              ].join(' · '),
      ),
      if (price != null && !part.seen)
        Text(
          'Unchecked',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (part.optional) const Text('Optional'),
      OutlinedButton.icon(
        onPressed: () => launchUrl(
          link ?? Uri.https('www.google.com', '/search', {'q': part.exactName}),
          mode: LaunchMode.externalApplication,
        ),
        icon: const Icon(Icons.open_in_new),
        label: Text(link == null ? 'Search' : 'Shop'),
      ),
    ];
  }
}
