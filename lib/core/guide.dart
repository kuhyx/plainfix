import 'json_read.dart';

/// Kinds of harm. The app shows its own fixed warning for each.
enum Danger { mains, gas, battery, heat, sharp, spring, chemical }

/// Fixed warnings, so that no guide can leave one out or soften it.
const dangerWarnings = {
  Danger.mains: 'Wall power can kill you. Pull the plug out first.',
  Danger.gas: 'Gas can blow up. Shut the gas off. Let fresh air in.',
  Danger.battery: 'A bent or cut battery can burn. Stop if it is puffed up.',
  Danger.heat: 'Hot parts burn skin. Let the thing cool down first.',
  Danger.sharp: 'Sharp parts cut skin. Wear gloves.',
  Danger.spring: 'A tight spring can hit you. Wear eye guards.',
  Danger.chemical: 'Some stuff in it can harm skin and eyes. Wear gloves.',
};

enum Sureness {
  sure('Claude is sure of this.'),
  likely('This is likely, but not sure.'),
  guess('This is a guess. It may be wrong.');

  const Sureness(this.line);

  /// What the user reads.
  final String line;
}

/// A hard word and what it means, in plain words.
class GlossaryEntry {
  const GlossaryEntry(this.word, this.meaning, {this.forms = const []});

  factory GlossaryEntry.fromJson(Json j) =>
      GlossaryEntry(j.str('word'), j.str('meaning'), forms: j.strings('forms'));

  final String word;
  final String meaning;

  /// Other forms of [word] that this entry also covers, such as plurals.
  final List<String> forms;

  Json toJson() => {'word': word, 'meaning': meaning, 'forms': forms};
}

/// One small thing to do.
class GuideStep {
  const GuideStep(
    this.text, {
    required this.done,
    this.warning = '',
    this.uses = const [],
  });

  factory GuideStep.fromJson(Json j) => GuideStep(
    j.str('text'),
    done: j.str('done'),
    warning: j.optStr('warning'),
    uses: j.strings('uses'),
  );

  final String text;

  /// What the user sees, hears or feels once the step is done.
  final String done;
  final String warning;

  /// The things the user must have at hand for it, each by its [Part.what].
  final List<String> uses;

  Json toJson() => {
    'text': text,
    'done': done,
    'warning': warning,
    'uses': uses,
  };
}

/// A thing the user needs, whether it is bought or in the house already.
class Part {
  const Part({
    required this.what,
    required this.why,
    required this.exactName,
    this.price,
    this.currency = '',
    this.shop = '',
    this.url = '',
    this.checkedOn = '',
    this.seen = false,
    this.optional = false,
  });

  factory Part.fromJson(Json j) => Part(
    what: j.str('what'),
    why: j.str('why'),
    exactName: j.str('exactName'),
    price: j.optNum('price'),
    currency: j.optStr('currency'),
    shop: j.optStr('shop'),
    url: j.optStr('url'),
    checkedOn: j.optStr('checkedOn'),
    seen: j.flag('seen'),
    optional: j.flag('optional'),
  );

  /// Its name in plain words.
  final String what;
  final String why;

  /// What to type into a shop's search, part number included. Free of the
  /// word rules.
  final String exactName;
  final double? price;
  final String currency;
  final String shop;
  final String url;

  /// The day the price was looked up.
  final String checkedOn;

  /// Whether Claude opened the shop page itself and saw this price there.
  final bool seen;
  final bool optional;

  /// [url] when it is a web address, else null.
  Uri? get link => webLink(url);

  Json toJson() => {
    'what': what,
    'why': why,
    'exactName': exactName,
    'price': price,
    'currency': currency,
    'shop': shop,
    'url': url,
    'checkedOn': checkedOn,
    'seen': seen,
    'optional': optional,
  };
}

/// A page the guide is based on.
class Source {
  const Source(this.title, this.url);

  factory Source.fromJson(Json j) => Source(j.str('title'), j.str('url'));

  final String title;
  final String url;

  Uri? get link => webLink(url);

  Json toJson() => {'title': title, 'url': url};
}

/// [text] as a link that is safe to open, or null.
Uri? webLink(String text) {
  final uri = Uri.tryParse(text);
  final web =
      uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty;
  return web ? uri : null;
}

class Guide {
  const Guide({
    required this.title,
    required this.cause,
    required this.sureness,
    required this.steps,
    this.dangers = const [],
    this.glossary = const [],
    this.parts = const [],
    this.sources = const [],
    this.brokenRules = const [],
  });

  factory Guide.fromJson(Json j) {
    final steps = j.objects('steps', GuideStep.fromJson);
    if (steps.isEmpty) throw const FormatException('"steps" must not be empty');
    return Guide(
      title: j.str('title'),
      cause: j.str('cause'),
      sureness: j.oneOf('sureness', Sureness.values),
      dangers: [
        for (final d in j.strings('dangers'))
          <String, Object?>{'dangers': d}.oneOf('dangers', Danger.values),
      ],
      steps: steps,
      glossary: j.objects('glossary', GlossaryEntry.fromJson),
      parts: j.objects('parts', Part.fromJson),
      sources: j.objects('sources', Source.fromJson),
      brokenRules: j.strings('brokenRules'),
    );
  }

  final String title;

  /// What is wrong with the thing.
  final String cause;
  final Sureness sureness;
  final List<Danger> dangers;
  final List<GuideStep> steps;
  final List<GlossaryEntry> glossary;
  final List<Part> parts;
  final List<Source> sources;

  /// Word rules this guide still breaks after every retry; empty for a good one.
  final List<String> brokenRules;

  /// Things a step uses that are not in [parts]: the user would find out in
  /// the middle of the work that one is not there.
  List<String> get unlisted {
    final listed = {for (final p in parts) p.what.toLowerCase()};
    return [
      for (final (i, s) in steps.indexed)
        for (final u in s.uses)
          if (!listed.contains(u.toLowerCase()))
            'step ${i + 1} uses "$u", but no part has that "what"',
    ];
  }

  Guide withBrokenRules(List<String> rules) =>
      Guide.fromJson({...toJson(), 'brokenRules': rules});

  /// The same guide, called a guess whatever its writer thinks of it.
  Guide get asGuess =>
      Guide.fromJson({...toJson(), 'sureness': Sureness.guess.name});

  Json toJson() => {
    'title': title,
    'cause': cause,
    'sureness': sureness.name,
    'dangers': [for (final d in dangers) d.name],
    'steps': [for (final s in steps) s.toJson()],
    'glossary': [for (final g in glossary) g.toJson()],
    'parts': [for (final p in parts) p.toJson()],
    'sources': [for (final s in sources) s.toJson()],
    'brokenRules': brokenRules,
  };
}
