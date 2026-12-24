import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/guide.dart';

final _pieces = RegExp(r"[\p{L}\p{N}']+|[^\p{L}\p{N}']+", unicode: true);

/// Text in which each word of the [glossary] can be tapped for its meaning.
class PlainText extends StatefulWidget {
  const PlainText(this.text, {required this.glossary, this.style, super.key});

  final String text;
  final List<GlossaryEntry> glossary;
  final TextStyle? style;

  @override
  State<PlainText> createState() => _PlainTextState();
}

class _PlainTextState extends State<PlainText> {
  final _taps = <TapGestureRecognizer>[];

  void _drop() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _drop();
    final entryOf = {
      for (final e in widget.glossary)
        for (final w in [e.word, ...e.forms]) w.toLowerCase(): e,
    };
    TextSpan piece(String text) {
      final entry = entryOf[text.toLowerCase()];
      if (entry == null) return TextSpan(text: text);
      final tap = TapGestureRecognizer()
        ..onTap = () => showMeaning(context, entry, widget.glossary);
      _taps.add(tap);
      return TextSpan(
        text: text,
        recognizer: tap,
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          decoration: TextDecoration.underline,
        ),
      );
    }

    return Text.rich(
      TextSpan(
        children: [
          for (final m in _pieces.allMatches(widget.text)) piece(m[0]!),
        ],
      ),
      style: widget.style,
    );
  }
}

/// Shows what a hard word means; hard words in the meaning can be tapped too.
Future<void> showMeaning(
  BuildContext context,
  GlossaryEntry entry,
  List<GlossaryEntry> glossary,
) => showModalBottomSheet<void>(
  context: context,
  builder: (context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.sm,
        children: [
          Text(entry.word, style: Theme.of(context).textTheme.titleLarge),
          PlainText(entry.meaning, glossary: glossary),
        ],
      ),
    ),
  ),
);
