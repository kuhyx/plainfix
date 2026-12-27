## Commands

- run: `flutter run`
- test: `flutter test --reporter=compact`
- nightly: `scripts/nightly.sh`
- test-changed: `scripts/test_changed.sh`
- lint: `flutter analyze`
- coverage: `flutter test --coverage --reporter=compact && scripts/check_coverage.sh`
- coverage-gaps: `coverage-gaps coverage/lcov.info`
- build-apk: `scripts/build_apk.sh prep`, then `dart`, `kotlin`, `assemble` (one call each)
- deploy: `~/.claude/scripts/phone_deploy.sh . --release`
- deploy-host: `scripts/install_host.sh` (after a change to the host, the
  command line or `lib/core/`, `lib/rules/`)

## Layout

- `lib/core/`: the repair, its operations, the prompt and the reading of
  Claude's answer. Pure Dart, shared by the app and the host.
- `lib/rules/`: the word rules. `plain_words*.dart` is made by
  `tool/build_word_list.dart`, never edited by hand, and is not MIT
  (DOCS-third-party.md).
- `lib/host/` + `bin/plainfix_host.dart`: the server on the PC. It runs the
  signed-in `claude` program and turns video and sound into pictures and text.
  `step_drawer.dart` has Claude draw the steps, next to its turns in the talk.
  `figures.dart` holds the ready signs of hands and heads for the drawings.
- `lib/cli/` + `bin/plainfix.dart`: the app without a screen, for a terminal or
  a script. What the user can do in the app must work here too.
- `lib/app/`: the screens and the two ways to reach Claude: the linked PC, or
  copy and paste (the only way in the browser version, `SITE_APP=true`).
  While the PC cannot, Claude on the phone answers (`phone_desk.dart`,
  `phone_turn.dart`; package `phone_claude` from kuhyx/utils).

## Project rules

- One repair is never worked on by the PC and the phone at once, and the PC
  starts no turn for what the phone answered (`Batch`, `PhoneAnswered`). The
  small model never ticks a step.
- 100% of the lines in `lib/` are tested; the night run fails on one that is not.
- Claude is used through the plan, never the API: the host drops
  `ANTHROPIC_API_KEY` from what it passes on.
- The word rules are checked in code. A guide that breaks one goes back to
  Claude with the exact words; do not move that check into the prompt.
- Every price in a guide says whether Claude saw it on the shop's page.
