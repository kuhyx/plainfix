import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/buy_view.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/core/guide.dart';

import '../guides.dart';
import '../repairs.dart';
import 'screens.dart';
import 'support.dart';

const _port = Part(
  what: 'New port',
  why: 'The old one is bent.',
  exactName: 'HP 837846-001',
  price: 12.5,
  currency: 'USD',
  shop: 'eBay',
  url: 'https://example.com/port',
  checkedOn: '2026-12-24',
  seen: true,
);
const _unseen = Part(
  what: 'Cross tip',
  why: 'It turns the screws.',
  exactName: 'PH0 bit',
  price: 9,
  currency: 'PLN',
);
const _extra = Part(
  what: 'Mat',
  why: 'It holds the screws.',
  exactName: 'magnet mat',
  optional: true,
);

void main() {
  late AppController app;

  /// Shows what a guide with [parts] needs.
  Future<void> open(WidgetTester t, List<Part> parts) async {
    app = controller();
    await app.addLocal(aRepair(guide: goodGuide(parts: parts)));
    await show(
      t,
      ListenableBuilder(
        listenable: app,
        builder: (_, _) => BuyView(app: app, repair: app.repair('repair-1')!),
      ),
    );
  }

  test('adds up the needed parts for each currency', () {
    expect(totalPrice([_port, _port, _unseen, _extra]), '25.00 USD + 9.00 PLN');
    expect(totalPrice([_extra]), '');
  });

  testWidgets('shows price, shop and day, and opens the shop', (t) async {
    final links = FakeLauncher();
    await open(t, const [_port]);
    expect(find.text('≈ 12.50 USD'), findsOne);
    expect(find.text('12.50 USD · eBay · 2026-12-24'), findsOne);
    expect(find.text('Unchecked'), findsNothing);
    await tap(t, 'Shop');
    expect(links.opened, ['https://example.com/port']);
  });

  testWidgets('tells an unchecked price, and searches with no link', (t) async {
    final links = FakeLauncher();
    await open(t, const [_unseen]);
    expect(find.text('9.00 PLN'), findsOne);
    expect(find.text('Unchecked'), findsOne);
    await tap(t, 'Search');
    expect(links.opened, ['https://www.google.com/search?q=PH0+bit']);
  });

  testWidgets('tells which part is not a must', (t) async {
    await open(t, const [_extra]);
    expect(find.textContaining('in all'), findsNothing);
    expect(find.text('Unpriced'), findsOne);
    expect(find.text('Optional'), findsOne);
  });

  testWidgets('what is in the house is ticked off, not bought', (t) async {
    await open(t, const [_port, _unseen]);
    expect(find.text('0/2'), findsOne);
    expect(find.text('≈ 12.50 USD + 9.00 PLN'), findsOne);
    await tap(t, find.text('Have').first);
    expect(app.repair('repair-1')!.have, {'New port'});
    expect(find.text('1/2'), findsOne);
    expect(find.text('≈ 9.00 PLN'), findsOne);
    expect(find.text('Shop'), findsNothing);
    await tap(t, find.text('Have').last);
    expect(find.text('2/2'), findsOne);
    await tap(t, find.text('Have').first);
    expect(app.repair('repair-1')!.have, {'Cross tip'});
    expect(find.text('Shop'), findsOne);
  });

  testWidgets('says so when the guide names no things', (t) async {
    await open(t, const []);
    expect(find.text('Nothing'), findsOne);
  });
}
