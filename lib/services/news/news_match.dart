// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import '../../models/channel.dart';
import '../channel_name_events.dart';
import 'news_bank.dart';
import 'news_story.dart';

/// Words that say nothing about which story it is, in the app's languages.
const _stopWords = {
  // en
  'the', 'and', 'for', 'with', 'from', 'that', 'this', 'what', 'after',
  'over', 'into', 'about', 'says', 'said', 'will', 'have', 'has', 'are',
  'was', 'were', 'his', 'her', 'their', 'new', 'news', 'live', 'update',
  'updates', 'how', 'why', 'who', 'when', 'than', 'more', 'just', 'out',
  'its', 'not', 'but', 'you', 'they', 'can', 'could', 'would', 'amid',
  'video', 'watch', 'breaking', 'latest', 'first', 'year', 'years', 'day',
  'today', 'week', 'report', 'reports',
  // fr
  'les', 'des', 'une', 'pour', 'dans', 'sur', 'avec', 'par', 'est', 'qui',
  'que', 'aux', 'son', 'ses', 'pas', 'plus', 'apres', 'selon', 'direct',
  // es / pt / it
  'los', 'las', 'del', 'por', 'para', 'con', 'una', 'como', 'tras', 'sus',
  'dos', 'das', 'nos', 'nas', 'uma', 'com', 'pelo', 'pela', 'della',
  'delle', 'degli', 'nel', 'nella', 'alla', 'sono', 'dopo', 'anche',
  // de
  'der', 'die', 'und', 'den', 'dem', 'mit', 'von', 'auf', 'fur',
  'ist', 'nach', 'bei', 'aus', 'ein', 'eine', 'nicht', 'sich', 'auch',
  // pl
  'oraz', 'jest', 'nie', 'jak', 'przez', 'dla', 'czy', 'tak',
};

const _accents = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'ą': 'a',
  'ç': 'c',
  'ć': 'c',
  'č': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ę': 'e',
  'ě': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ł': 'l',
  'ñ': 'n',
  'ń': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ő': 'o',
  'ś': 's',
  'š': 's',
  'ș': 's',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ű': 'u',
  'ý': 'y',
  'ź': 'z',
  'ż': 'z',
  'ž': 'z',
  'ß': 'ss',
  'ά': 'α',
  'έ': 'ε',
  'ή': 'η',
  'ί': 'ι',
  'ό': 'ο',
  'ύ': 'υ',
  'ώ': 'ω',
};

/// Lower case, accents off: "Québec" = "quebec".
String newsFold(String s) {
  final lower = s.toLowerCase();
  final out = StringBuffer();
  for (final r in lower.runes) {
    final ch = String.fromCharCode(r);
    out.write(_accents[ch] ?? ch);
  }
  return out.toString();
}

final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

/// The words that tell stories apart: folded, 3+ letters (2+ for
/// numbers), stop words out. A plural "s" is dropped so "strike" and
/// "strikes" meet.
Set<String> significantWords(String text) {
  final out = <String>{};
  for (final m in _word.allMatches(newsFold(text))) {
    var w = m.group(0)!;
    final digits = w.codeUnits.every((c) => c >= 48 && c <= 57);
    if (!digits && w.length < 3) continue;
    if (_stopWords.contains(w)) continue;
    if (!digits && w.length > 4 && w.endsWith('s')) {
      w = w.substring(0, w.length - 1);
    }
    out.add(w);
  }
  return out;
}

/// Shared significant words of two headlines.
int sharedWords(Set<String> a, Set<String> b) => a.length < b.length
    ? a.where(b.contains).length
    : b.where(a.contains).length;

/// Two headlines tell the same story: 3 shared words, or 2 when either
/// headline has at most 3 (short headlines), and at least 30 % of the
/// shorter one's words.
bool sameStory(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return false;
  final shared = sharedWords(a, b);
  final shorter = a.length < b.length ? a.length : b.length;
  final needed = shorter <= 3 ? 2 : 3;
  return shared >= needed && shared / shorter >= 0.3;
}

/// A story several of the viewer's outlets carry at the top at once.
class BreakingStory {
  BreakingStory(this.stories);

  /// One per outlet, newest first.
  final List<NewsStory> stories;

  NewsStory get lead => stories.first;
  int get outlets => stories.length;

  /// The same story on the next check (seen once a day only).
  String get fingerprint {
    final words = significantWords(lead.title).toList()..sort();
    return words.take(6).join(' ');
  }
}

/// Breaking news (owner, 2026-12-15): 3+ different outlets of the viewer's
/// own have the same story among their top 3, published within 30 minutes of
/// each other and the newest in the last hour. [tops] = each outlet's top
/// feed, newest first.
List<BreakingStory> findBreaking(Map<String, List<NewsStory>> tops,
    {required DateTime now,
    int minOutlets = 3,
    Duration window = const Duration(minutes: 30),
    Duration fresh = const Duration(hours: 1)}) {
  final candidates = <(NewsStory, Set<String>)>[];
  for (final e in tops.entries) {
    for (final s in e.value.take(3)) {
      final at = s.published;
      if (at == null || now.difference(at) > fresh + window) continue;
      candidates.add((s, significantWords(s.title)));
    }
  }
  final used = <NewsStory>{};
  final out = <BreakingStory>[];
  for (final (seed, words) in candidates) {
    if (used.contains(seed)) continue;
    final byOutlet = <String, NewsStory>{seed.outletId: seed};
    var first = seed.published!, last = seed.published!;
    for (final (other, otherWords) in candidates) {
      if (byOutlet.containsKey(other.outletId) || used.contains(other)) {
        continue;
      }
      if (!sameStory(words, otherWords)) continue;
      // All of them within [window] of each other.
      final at = other.published!;
      final from = at.isBefore(first) ? at : first;
      final to = at.isAfter(last) ? at : last;
      if (to.difference(from) > window) continue;
      first = from;
      last = to;
      byOutlet[other.outletId] = other;
    }
    if (byOutlet.length < minOutlets) continue;
    final stories = byOutlet.values.toList()
      ..sort((a, b) => b.published!.compareTo(a.published!));
    if (now.difference(stories.first.published!) > fresh) continue;
    used.addAll(stories);
    out.add(BreakingStory(stories));
  }
  out.sort((a, b) => b.outlets.compareTo(a.outlets));
  return out;
}

/// A live channel for a story (Watch live).
class NewsChannelMatch {
  const NewsChannelMatch(this.channel, this.score, this.why);

  final Channel channel;
  final int score;

  /// name / guide / outlet / network
  final String why;
}

/// The viewer's live channels for [story] (owner, 2026-12-15: "should also
/// look for channel names similar to sports. Some 24/7 only list their
/// program on the channel name not their guide"), best first:
/// 1. a channel whose NAME names the story (an event-style name, "NEWS 03:
///    White House briefing @ 15 Dec 2:00 PM ET", or a 24/7 one with the
///    programme in it);
/// 2. a channel whose guide shows a programme on now naming it ([nowTitle]);
/// 3. the story's own outlet's channel ([outlet]: its name / aliases);
/// 4. the country's news networks ([networks]).
/// Idle event slots ("NO EVENT") never. [channels] = the viewer's visible
/// live channels (hidden groups and channels already out).
List<NewsChannelMatch> newsChannelsFor(
  NewsStory story,
  List<Channel> channels, {
  NewsOutlet? outlet,
  List<NewsOutlet> networks = const [],
  String? Function(Channel channel)? nowTitle,
  int max = 6,
}) {
  final words = significantWords(story.title);
  List<String> phrases(NewsOutlet o) => [
        for (final n in [...o.channels, if (o.channels.isEmpty) o.name])
          if (newsFold(n).trim().length >= 3) newsFold(n).trim()
      ];
  final own = outlet == null ? const <String>[] : phrases(outlet);
  final others = [
    for (final n in networks)
      if (n.id != outlet?.id) ...phrases(n)
  ];
  final out = <NewsChannelMatch>[];
  for (final c in channels) {
    if (!c.isLive) continue;
    final name = c.name;
    if (isIdleEventChannelName(name)) continue;
    final folded = newsFold(name);
    var score = 0;
    var why = '';
    final event = parseChannelNameEvent(name);
    final nameWords = significantWords(event?.title ?? name);
    final byName = sharedWords(words, nameWords);
    if (byName >= 2 && sameStory(words, nameWords)) {
      score = 100 + byName * 10;
      why = 'name';
    }
    if (score == 0 && nowTitle != null) {
      final title = nowTitle(c);
      if (title != null && title.isNotEmpty) {
        final titleWords = significantWords(title);
        final byGuide = sharedWords(words, titleWords);
        if (byGuide >= 2 && sameStory(words, titleWords)) {
          // Always under a name match (100+).
          score = 60 + (byGuide > 3 ? 3 : byGuide) * 10;
          why = 'guide';
        }
      }
    }
    if (score == 0 && own.any((p) => _hasPhrase(folded, p))) {
      score = 50;
      why = 'outlet';
    }
    if (score == 0 && others.any((p) => _hasPhrase(folded, p))) {
      score = 30;
      why = 'network';
    }
    if (score > 0) out.add(NewsChannelMatch(c, score, why));
  }
  out.sort((a, b) {
    final s = b.score.compareTo(a.score);
    return s != 0 ? s : a.channel.name.length.compareTo(b.channel.name.length);
  });
  return out.take(max).toList();
}

/// [phrase] in [text] as whole words ("cbc news" in "ca| cbc news hd", not
/// "abc" in "abcd").
bool _hasPhrase(String text, String phrase) {
  var from = 0;
  while (true) {
    final i = text.indexOf(phrase, from);
    if (i < 0) return false;
    final before = i == 0 ? ' ' : text[i - 1];
    final end = i + phrase.length;
    final after = end >= text.length ? ' ' : text[end];
    if (!_isWordChar(before) && !_isWordChar(after)) return true;
    from = i + 1;
  }
}

bool _isWordChar(String ch) => _word.hasMatch(ch);
