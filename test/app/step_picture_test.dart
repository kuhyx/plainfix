import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/app/step_picture.dart';
import 'package:plainfix/core/repair.dart';

import '../repairs.dart';
import 'screens.dart';
import 'support.dart';

/// One clear dot.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  const file = 'step-1-7.png';
  late FakePc pc;
  late AppController app;

  /// Shows step 1 of [repair], which a PC takes care of.
  Future<void> open(WidgetTester t, Repair repair) async {
    pc = FakePc()..repairs['repair-1'] = repair;
    app = controller(pc: pc);
    await app.connect(FakePc.address);
    await show(
      t,
      ListenableBuilder(
        listenable: app,
        builder: (_, _) =>
            StepPicture(app: app, repair: app.repair('repair-1')!, step: 0),
      ),
    );
    await t.pump();
  }

  testWidgets('holds the place while Claude draws, then shows it', (t) async {
    await open(t, aRepair(pictures: {}));
    expect(find.textContaining('Claude draws this step'), findsOne);
    final place = t.getSize(find.byType(AspectRatio));
    expect(place.aspectRatio, closeTo(4 / 3, 0.01));

    pc
      ..files[file] = _png
      ..repairs['repair-1'] = aRepair(pictures: {0: file});
    await app.sync();
    await t.pump();
    expect(find.text('Loads the picture'), findsOne);
    await t.pump();
    expect(find.byType(Image), findsOne);
    expect(t.getSize(find.byType(AspectRatio)), place);

    await t.tap(find.bySemanticsLabel('Picture of this step'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(InteractiveViewer), findsOne);
    await unlink(t, app);
  });

  testWidgets('a picture that did not come can be asked for again', (t) async {
    await open(t, aRepair(pictures: {0: file, 1: 'step-2-7.png'}));
    await t.pumpAndSettle();
    pc.files[file] = _png;
    await tap(t, 'Load the picture');
    expect(find.byType(Image), findsOne);
    await unlink(t, app);
  });

  testWidgets('tells why there is none, and has it drawn again', (t) async {
    await open(t, aRepair(pictures: {}, pictureError: 'Your plan is used up.'));
    expect(find.text('No picture. Your plan is used up.'), findsOne);
    await t.tap(find.text('Draw again'));
    await t.pump();
    expect(app.repair('repair-1')!.isDrawing, isTrue);
    expect(find.textContaining('Claude draws this step'), findsOne);
    await unlink(t, app);
  });

  testWidgets('takes no room when nobody draws', (t) async {
    await open(t, aRepair());
    expect(t.getSize(find.byType(StepPicture)), Size.zero);
    await unlink(t, app);

    app = controller();
    await app.addLocal(aRepair(pictures: {}));
    await show(
      t,
      StepPicture(app: app, repair: app.repair('repair-1')!, step: 0),
    );
    expect(find.textContaining('Claude draws'), findsNothing);
  });
}
