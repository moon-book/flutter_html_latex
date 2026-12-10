/// Trims whitespace around a LaTeX expression without breaking it.
///
/// A plain `trim()` turns a trailing control space (`x.\ `) into a dangling
/// backslash (`x.\`), which flutter_math cannot parse: the formula then drops
/// to the SVG fallback, sized from an estimate, leaving a wide blank gap after
/// it. A trailing control space adds nothing at the end of an inline formula
/// (the text after it carries its own space), so it is dropped together with
/// the whitespace. An even run of backslashes (`\\`, a row break) is kept.
String trimLatex(String latex) {
  var result = latex.trim();
  while (_endsWithLoneBackslash(result)) {
    result = result.substring(0, result.length - 1).trimRight();
  }
  return result;
}

bool _endsWithLoneBackslash(String text) {
  var count = 0;
  for (var i = text.length - 1; i >= 0 && text[i] == r'\'; i--) {
    count++;
  }
  return count.isOdd;
}
