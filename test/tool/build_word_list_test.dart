import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/build_word_list.dart' as tool;
import '../../tool/build_word_list.dart' hide main;

void main() {
  test('syllables are the vowel sounds, comments and variants aside', () {
    expect(
      oneSyllableWords([
        'fire F AY1 ER0',
        'fire(2) F AY1 R',
        'screw S K R UW1 # a tool',
        'battery B AE1 T ER0 IY0',
        'hmm HH M',
      ]),
      {'fire', 'screw'},
    );
  });

  test('only words count toward the most used ones', () {
    expect(commonWords(["it's 9", 'the 8', '7 7', 'cat 6', 'dog 5'], 2), {
      'the',
      'cat',
    });
  });

  test('plain words are common, short, or a short form of such a word', () {
    final common = {
      'a', 'i', 'b', 'clip', 'do', 'don', 'it', 'use', 'we', 'cat', 'far', //
    };
    final oneSyllable = {
      'a', 'i', 'b', 'clip', 'clips', 'clipped', 'do', "don't", 'it', //
      "it's", 'use', 'used', 'we', "we'll", 'cat', "cat's", 'cats', 'catted',
      'rare', 'rares', 'bs', 'bed', "they'll", 'x-ray',
    };
    expect(plainWords(common, oneSyllable), [
      'a', 'cat', 'cats', 'catted', 'clip', 'clipped', 'clips', 'do', //
      "don't", 'i', 'it', "it's", 'use', 'used', 'we', "we'll",
    ]);
  });

  test('long lists are split into files that join up', () {
    final words = [for (var i = 0; i < 40; i++) 'word$i'];
    final files = dartSources(words, linesPerFile: 2);
    expect(files.keys, [
      'plain_words_1.dart',
      'plain_words_2.dart',
      'plain_words.dart',
    ]);
    expect(files['plain_words_1.dart'], contains('const plainWords1'));
    expect(files['plain_words.dart'], contains('/// 40 words'));
    expect(files['plain_words_2.dart'], contains('word39'));
  });

  test('the program writes the files', () {
    final dir = Directory.systemTemp.createTempSync('plainfix-words');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/cmu').writeAsStringSync('cat K AE1 T\n');
    File('${dir.path}/freq').writeAsStringSync('cat 6\n');
    tool.main(['${dir.path}/cmu', '${dir.path}/freq', dir.path]);
    expect(
      File('${dir.path}/plain_words_1.dart').readAsStringSync(),
      contains('cat"""'),
    );
  });
}
