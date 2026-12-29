/// Splits a person's name into at most two lines so it is never cut off:
/// after the last 「·」 of a transliterated name, otherwise at the last space.
List<String> personNameLines(String name) {
  final text = name.trim();
  for (var i = text.length - 2; i > 0; i--) {
    final c = text[i];
    if (c == '·' || c == '・') {
      return [text.substring(0, i + 1).trim(), text.substring(i + 1).trim()];
    }
    if (c.trim().isEmpty) {
      return [text.substring(0, i).trim(), text.substring(i + 1).trim()];
    }
  }
  return [text];
}
