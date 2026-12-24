// Made by tool/build_word_list.dart. Do not edit by hand.
//
// This list is NOT under the MIT license of the rest of the repo. It is
// derived from FrequencyWords (CC BY-SA 4.0) and shared under the same
// license, and from the CMU Pronouncing Dictionary (BSD style). Both notices:
// DOCS-third-party.md.

import 'plain_words_1.dart';
import 'plain_words_2.dart';
import 'plain_words_3.dart';

/// 4777 words that are common (top 10000) and one syllable long.
final Set<String> plainWords = [
  plainWords1,
  plainWords2,
  plainWords3,
].expand((part) => part.split(RegExp(r'\s+'))).toSet();
