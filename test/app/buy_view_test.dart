import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/app/buy_view.dart';
import 'package:plainfix/core/guide.dart';

import '../guides.dart';
import 'screens.dart';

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
  test('adds up the needed parts for each currency', () {
    expect(totalPrice([_port, _port, _unseen, _extra]), '25.00 USD + 9.00 PLN');
    expect(totalPrice([_extra]), '');
  });

  testWidgets('shows price, shop and day, and opens the shop', (t) async {
    final links = FakeLauncher();
    await show(t, BuyView(guide: goodGuide(parts: const [_port])));
    expect(find.text('About 12.50 USD in all'), findsOne);
    expect(find.text('12.50 USD · eBay · 2026-12-24'), findsOne);
    expect(find.text('Price not checked in the shop'), findsNothing);
    await tap(t, 'Open the shop');
    expect(links.opened, ['https://example.com/port']);
  });

  testWidgets('tells an unchecked price, and searches with no link', (t) async {
    final links = FakeLauncher();
    await show(t, BuyView(guide: goodGuide(parts: const [_unseen])));
    expect(find.text('9.00 PLN'), findsOne);
    expect(find.text('Price not checked in the shop'), findsOne);
    await tap(t, 'Search the web');
    expect(links.opened, ['https://www.google.com/search?q=PH0+bit']);
  });

  testWidgets('tells which part is not a must', (t) async {
    await show(t, BuyView(guide: goodGuide(parts: const [_extra])));
    expect(find.textContaining('in all'), findsNothing);
    expect(find.text('No price found'), findsOne);
    expect(find.text('You can do without it.'), findsOne);
  });

  testWidgets('says so when there is nothing to buy', (t) async {
    await show(t, BuyView(guide: goodGuide(parts: const [])));
    expect(find.text('Nothing to buy'), findsOne);
  });
}
