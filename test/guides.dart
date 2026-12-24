import 'package:plainfix/core/guide.dart';

/// A guide that keeps every rule; tests bend one part of it.
Guide goodGuide({
  String title = 'Fix the port',
  String cause = 'The port is bent.',
  List<GuideStep> steps = const [
    GuideStep('You turn the screw.', done: 'You see the screw move.'),
    GuideStep(
      'You lift the battery.',
      done: 'You hold it.',
      warning: 'You do not bend it.',
    ),
  ],
  List<GlossaryEntry> glossary = const [
    GlossaryEntry('battery', 'It holds charge.', forms: ['batteries']),
  ],
  List<Part> parts = const [
    Part(
      what: 'new port',
      why: 'The old port is bent.',
      exactName: 'HP 837846-001',
      price: 12.5,
      currency: 'USD',
      shop: 'eBay',
      url: 'https://example.com/port',
      checkedOn: '2026-12-24',
      seen: true,
    ),
  ],
}) =>
    Guide(
      title: title,
      cause: cause,
      sureness: Sureness.likely,
      dangers: const [Danger.battery],
      steps: steps,
      glossary: glossary,
      parts: parts,
      sources: const [Source('Service guide', 'https://example.com/guide')],
    );
