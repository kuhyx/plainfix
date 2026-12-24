# plainfix

Show what is broken, get a repair guide in very plain words.

**Early work: only the word-rule checker exists so far.**

Planned: send photos, video or text; Claude researches the fault, asks for what
is missing, then writes one small step at a time, checks your work, and lists
the parts to buy. It will use a signed-in Claude CLI on your own PC, not an API key.

Guide words must be common and one syllable long. Any other word needs a
glossary entry, which `lib/rules/plain_rules.dart` checks.

Test: `flutter test --coverage`. License: MIT.
