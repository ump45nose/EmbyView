// dart format width=120
import 'package:pinyin/pinyin.dart';

typedef Transliterate = String Function(String text);

/// Platform-independent keys; tests can inject a transliteration operation.
class TitleKey {
  TitleKey(String title, Transliterate transliterate) : latin = transliterate(title).toLowerCase().trim() {
    final words = latin.split(RegExp(r'[^a-z0-9]+')).where((e) => e.isNotEmpty);
    initials = words.map((e) => e[0]).join();
    sort = words.join();
    letter = sort.isNotEmpty && RegExp('[a-z]').hasMatch(sort[0]) ? sort[0].toUpperCase() : '#';
  }
  final String latin;
  late final String initials;
  late final String sort;
  late final String letter;
}

/// One bundled phrase-aware pronunciation map on Mac and TV.
abstract final class SharedPinyin {
  static String transliterate(String text) => PinyinHelper.getPinyinE(text);
}
