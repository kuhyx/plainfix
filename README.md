# Plainfix

Show what is broken. Claude finds the fault, and you get a repair guide in tiny
steps and very plain words.

[Try it in the browser](https://kuhy.duckdns.org/apps/plainfix/)

## What it does

1. You send photos, videos (with sound) and a few words: what is wrong, the
   name, the model, the serial number, whatever you can find.
2. Claude reads all of it and searches the web: service manuals, repair sites,
   forums, shops. If something is missing, it asks you for it.
   Meanwhile you see each step live: what it searches, reads and thinks.
3. You get a list of every single thing you need, down to soap and a cloth.
   You tick what is in the house; the rest has prices, shops and links. Each
   price says whether Claude really saw it on the shop's page.
4. You get a guide. One step is one move of the hand. Claude draws a picture of
   each one that shows what to do, with no words in it.
5. You tick each step. You can also send a photo, a video or a message, and
   Claude checks whether the step was done right.

If the work could kill you (open mains power, gas, a swollen battery), there is
no guide. Claude tells you who to call.

## The word rules

A guide may use only words that are among the 10,000 most used and have one
syllable, in short sentences: who, does, what. Any other word needs an entry in
the guide's glossary, and that entry must keep the same rules. A program checks
this, not Claude: a guide that breaks a rule goes back with the exact words that
broke it.

## The pictures

Claude draws each step as shapes (SVG) and looks at your photos for it, so the
thing in the picture looks like yours. It then looks at its own pictures and
mends the ones that are not clear. This takes about a minute a step. The
guide is there before the pictures are, and the step you are at comes first.
A program lets only plain shapes through: no text, no links.

The pictures are plain technical drawings: thin lines, light grey faces, and
orange only for the arrow and the part you work on. Most show no person, since
[clear assembly pictures](https://graphics.stanford.edu/papers/assembly_instructions)
show the part and where it goes. Where the grip or the spot on the body matters,
there is a flat sign of a hand or a head, like the ones the
[ISO standard for safety signs](https://cdn.standards.iteh.ai/samples/iso/iso-3864-3-2024/b44bb44e082a4a58a58b615da8a6b40b/iso-3864-3-2024.pdf)
builds from set parts. Claude does not draw these signs: they are ready
(`lib/host/figures.dart`), and it only places them.

## Set it up

Claude runs on your own PC, on your normal Claude plan. No API key is needed.

You need [Flutter](https://docs.flutter.dev/get-started/install), the
[`claude` program](https://code.claude.com/docs) signed in to your plan,
`ffmpeg`, `rsvg-convert` (from librsvg) for the pictures, and, for speech,
`whisper-cli` from [whisper.cpp](https://github.com/ggerganov/whisper.cpp).

```sh
flutter pub get
scripts/get_speech_model.sh           # once, 466 MB, only for speech
dart run bin/plainfix_host.dart --lan # prints an address and a code
flutter run                           # the app, on a phone or on the PC
```

In the app, open "Your PC" and type the address and the code. The host needs no
other setup; `--help` lists the model, the effort and the port. The phone
reaches it in one of three ways:

- **Same network:** type the address the host prints.
- **USB cable:** run `adb reverse tcp:8790 tcp:8790` (again after each unplug)
  and type `127.0.0.1`.
- **From anywhere:** put a web server with HTTPS in front of the host and type
  its name. With [Caddy](https://caddyserver.com) that is
  `pc.example.org { reverse_proxy 127.0.0.1:8790 }`. The host answers nothing
  without the code.

To keep the host running, also after a restart of the PC, run
`scripts/install_host.sh` (Linux with systemd). It lets in only this PC, so use
it with the cable or with HTTPS.
Run it again to update the host: Claude goes on with its work meanwhile, and
the app sends on what was on its way.

Without a PC, the app still works by copy and paste: you put its question into
your own Claude chat and paste the answer back. There are no pictures then.

## When your PC is off

On Android, with the Phone Claude app set up, Claude on the phone answers while
your PC cannot be reached. With no internet for it, a small model on the phone
may answer: that is marked, and Claude can be asked to look at it. A repair your
PC may already be working on is left to your PC, so nothing is asked twice. Your
PC takes in the phone's answers when it is back, and draws the steps. Only your
PC can look at videos.

## Without a screen

The program `plainfix` does all that the app does, in a terminal or a script.
`scripts/install_host.sh` installs it on the PC with the host; without that,
type `dart run bin/plainfix.dart` instead of `plainfix`.

```sh
plainfix list
plainfix new "It hums, but does not spin" --name "Desk fan" --file fan.mp4 --wait
plainfix show fan                  # what you need, and all steps
plainfix have fan "dish soap"
plainfix send fan "Is this right?" --step 3 --file photo.jpg --wait
plainfix tick fan 1 2 3
plainfix redraw fan 4              # a new picture for step 4
plainfix save fan ~/fan            # the pictures and your files
plainfix help                      # all commands
```

You name a guide by a part of its title or by its id. `--json` prints it all as
JSON. The answer goes to the output and the progress to the error output; the
program ends with 1 when something went wrong and with 64 when it was called
wrongly. From another PC, put the code in `PLAINFIX_CODE` and give the address
with `--url`.

## Test it

```sh
flutter test --coverage && scripts/check_coverage.sh
```

Every line of `lib/` is tested, and the night run fails on one that is not.

## License

MIT, except the word list in `lib/rules/plain_words*.dart`, which is CC BY-SA
4.0. See [DOCS-third-party.md](DOCS-third-party.md).
