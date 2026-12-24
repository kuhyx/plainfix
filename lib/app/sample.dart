import '../core/guide.dart';
import '../core/repair.dart';

/// An invented, harmless repair that shows what a guide looks like.
Repair sampleRepair(String id, DateTime at) => Repair(
  id: id,
  createdAt: at,
  updatedAt: at,
  device: const Device(name: 'Bed room door'),
  status: Status.ready,
  messages: [
    Message(
      id: 'first',
      fromUser: true,
      at: at,
      text: 'My door makes a high, loud noise when I move it.',
    ),
    Message(
      id: 'claude-1',
      fromUser: false,
      at: at,
      text:
          'The pins of your door are dry. This is a sample guide: no one '
          'looked at a real door for it.',
    ),
  ],
  guide: sampleGuide,
);

const sampleGuide = Guide(
  title: 'Loud door',
  cause: 'The hinge pins have no oil.',
  sureness: Sureness.likely,
  steps: [
    GuideStep(
      'You open the door half way.',
      done: 'You see the hinge on the side.',
    ),
    GuideStep(
      'You push a thin book under the door.',
      done: 'You feel that the door stands still.',
      warning: 'You keep your hand off the hinge.',
      uses: ['Thin book'],
    ),
    GuideStep(
      'You put an old cloth on the floor.',
      done: 'You see the cloth lie close to the door.',
      uses: ['Old cloth'],
    ),
    GuideStep(
      'You put one drop of oil on the top pin.',
      done: 'You see the oil run down the pin.',
      uses: ['Thin oil'],
    ),
    GuideStep(
      'You put one drop of oil on the low pin.',
      done: 'You see the oil run down the pin.',
      uses: ['Thin oil'],
    ),
    GuideStep(
      'You pull the book out.',
      done: 'You feel that the door is free.',
    ),
    GuideStep('You swing the door ten times.', done: 'You hear no noise.'),
    GuideStep(
      'You wipe the wet oil off with the cloth.',
      done: 'You see a dry hinge.',
      uses: ['Old cloth'],
    ),
  ],
  glossary: [
    GlossaryEntry(
      'hinge',
      'It lets the door swing from its side.',
      forms: ['hinges'],
    ),
    GlossaryEntry('open', 'You move a door out of its frame.'),
    GlossaryEntry('under', 'It means right at the base of a thing.'),
  ],
  parts: [
    Part(
      what: 'Thin oil',
      why: 'The oil makes the pins slide.',
      exactName: 'light machine oil 100 ml',
    ),
    Part(
      what: 'Old cloth',
      why: 'It takes up the oil that runs down.',
      exactName: 'cotton cleaning cloth',
    ),
    Part(
      what: 'Thin book',
      why: 'It holds the door still.',
      exactName: 'rubber door wedge',
    ),
  ],
);
