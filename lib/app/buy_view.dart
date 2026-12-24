import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/guide.dart';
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

/// All the user has to buy, with what it costs and where.
class BuyView extends StatelessWidget {
  const BuyView({required this.guide, super.key});

  final Guide guide;

  @override
  Widget build(BuildContext context) {
    if (guide.parts.isEmpty) {
      return const EmptyState(
        icon: Icons.shopping_basket_outlined,
        title: 'Nothing to buy',
        message: 'You need no new parts or tools.',
      );
    }
    final total = totalPrice(guide.parts);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        if (total.isNotEmpty)
          Text(
            'About $total in all',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        for (final p in guide.parts) _PartCard(p, guide.glossary),
      ],
    );
  }
}

class _PartCard extends StatelessWidget {
  const _PartCard(this.part, this.glossary);

  final Part part;
  final List<GlossaryEntry> glossary;

  @override
  Widget build(BuildContext context) {
    final price = part.price;
    final link = part.link;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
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
            SelectableText(part.exactName),
            Text(
              price == null
                  ? 'No price found'
                  : [
                      '${price.toStringAsFixed(2)} ${part.currency}',
                      if (part.shop.isNotEmpty) part.shop,
                      if (part.checkedOn.isNotEmpty) part.checkedOn,
                    ].join(' · '),
            ),
            if (price != null && !part.seen)
              Text(
                'Price not checked in the shop',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (part.optional) const Text('You can do without it.'),
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                link ??
                    Uri.https('www.google.com', '/search', {
                      'q': part.exactName,
                    }),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new),
              label: Text(link == null ? 'Search the web' : 'Open the shop'),
            ),
          ],
        ),
      ),
    );
  }
}
