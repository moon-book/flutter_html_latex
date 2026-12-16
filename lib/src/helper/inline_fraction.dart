const _fracCommand = r'\frac';
const _displayFracCommand = r'\dfrac';

/// Rewrites top-level `\frac` commands in [tex] to `\dfrac`.
///
/// Inline math is rendered in text style, where `\frac` shrinks its numerator
/// and denominator to script size. Promoting only top-level fractions keeps
/// the fraction readable while leaving nested fractions, fractions inside
/// `^`/`_` scripts and fractions inside command arguments (`\sqrt{...}`, ...)
/// in their natural, smaller size.
///
/// Bare `{...}` groups that only wrap content (e.g. `{y=\frac{1}{2}}`, common
/// in MathType/editor output) do not change the math style, so they are
/// treated as transparent and fractions inside them are promoted too.
String promoteInlineFractions(String tex) {
  if (!tex.contains(_fracCommand)) return tex;

  final closingBraces = _matchBraces(tex);
  final buffer = StringBuffer();
  // One entry per open `{`: true when the group raises the effective depth.
  final groupStack = <bool>[];
  var depth = 0;
  var i = 0;

  while (i < tex.length) {
    final char = tex[i];

    if (char == r'\') {
      if (depth == 0 && _isFracAt(tex, i) && !_followsScriptMarker(tex, i)) {
        buffer.write(_displayFracCommand);
        i += _fracCommand.length;
        continue;
      }
      // Copy the backslash together with the escaped char (e.g. `\{`, `\`).
      final end = i + 2 <= tex.length ? i + 2 : tex.length;
      buffer.write(tex.substring(i, end));
      i = end;
      continue;
    }

    if (char == '{') {
      final isOpaque = !_isTransparentGroup(tex, i, closingBraces[i]);
      groupStack.add(isOpaque);
      if (isOpaque) depth++;
    }
    if (char == '}' && groupStack.isNotEmpty) {
      if (groupStack.removeLast()) depth--;
    }
    buffer.write(char);
    i++;
  }

  return buffer.toString();
}

/// Maps the index of each unescaped `{` to the index of its matching `}`
/// (absent when unbalanced).
Map<int, int> _matchBraces(String tex) {
  final result = <int, int>{};
  final openStack = <int>[];
  var i = 0;
  while (i < tex.length) {
    final char = tex[i];
    if (char == r'\') {
      i += 2;
      continue;
    }
    if (char == '{') openStack.add(i);
    if (char == '}' && openStack.isNotEmpty) result[openStack.removeLast()] = i;
    i++;
  }
  return result;
}

/// A group is transparent when it is neither a command/script argument nor
/// the base of a following `^`/`_`.
bool _isTransparentGroup(String tex, int open, int? close) {
  if (close == null) return false;
  if (_isArgumentGroup(tex, open)) return false;
  final next = _nextNonSpace(tex, close + 1);
  return next < 0 || (tex[next] != '^' && tex[next] != '_');
}

bool _isArgumentGroup(String tex, int open) {
  final prev = _previousNonSpace(tex, open - 1);
  if (prev < 0) return false;
  final char = tex[prev];
  // Script argument, further argument of a command (`\frac{a}{b}`) or
  // argument after an optional one (`\sqrt[3]{x}`).
  if ('^_}]'.contains(char)) return true;
  if (!_isAsciiLetter(tex.codeUnitAt(prev))) return false;

  var start = prev;
  while (start > 0 && _isAsciiLetter(tex.codeUnitAt(start - 1))) {
    start--;
  }
  return start > 0 && tex[start - 1] == r'\';
}

int _previousNonSpace(String tex, int from) {
  var j = from;
  while (j >= 0 && tex[j].trim().isEmpty) {
    j--;
  }
  return j;
}

int _nextNonSpace(String tex, int from) {
  var j = from;
  while (j < tex.length && tex[j].trim().isEmpty) {
    j++;
  }
  return j < tex.length ? j : -1;
}

bool _isFracAt(String tex, int index) {
  if (!tex.startsWith(_fracCommand, index)) return false;
  final next = index + _fracCommand.length;
  if (next >= tex.length) return true;
  return !_isAsciiLetter(tex.codeUnitAt(next));
}

bool _followsScriptMarker(String tex, int index) {
  final j = _previousNonSpace(tex, index - 1);
  return j >= 0 && (tex[j] == '^' || tex[j] == '_');
}

bool _isAsciiLetter(int code) =>
    (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);

const _scriptDisplayFrac = r'\dfrac';
final _anyFraction = RegExp(r'\\(?:[dtc]?frac|[dt]?binom|over)(?![a-zA-Z])');

/// Rewrites `\dfrac` inside `^`/`_` scripts (e.g. `\log_{\dfrac{1}{3}}`) to
/// `\frac`, so the fraction keeps the small script size instead of being
/// forced to display size.
String shrinkScriptFractions(String tex) {
  if (!tex.contains(_scriptDisplayFrac)) return tex;

  final buffer = StringBuffer();
  var copied = 0;
  for (final (index, inScript) in _commands(tex)) {
    if (!inScript || !_isCommandAt(tex, index, _scriptDisplayFrac)) continue;
    buffer
      ..write(tex.substring(copied, index))
      ..write(_fracCommand);
    copied = index + _scriptDisplayFrac.length;
  }
  buffer.write(tex.substring(copied));
  return buffer.toString();
}

/// Whether [tex] has a fraction outside `^`/`_` scripts. A fraction inside a
/// script only adds depth below the baseline, so it does not make the formula
/// symmetric around the math axis.
bool hasFractionOutsideScripts(String tex) {
  for (final (index, inScript) in _commands(tex)) {
    if (!inScript && _anyFraction.matchAsPrefix(tex, index) != null) {
      return true;
    }
  }
  return false;
}

/// Yields the index of every `\` command in [tex] and whether it sits inside
/// a `^`/`_` script (a braced script group, or the command right after the
/// marker as in `_\frac{1}{3}`).
Iterable<(int, bool)> _commands(String tex) sync* {
  final closingBraces = _matchBraces(tex);
  // Closing indexes of the script groups enclosing the cursor, innermost last.
  final scriptEnds = <int>[];
  var i = 0;
  while (i < tex.length) {
    while (scriptEnds.isNotEmpty && i > scriptEnds.last) {
      scriptEnds.removeLast();
    }
    final char = tex[i];
    if (char == r'\') {
      yield (i, scriptEnds.isNotEmpty || _followsScriptMarker(tex, i));
      i += 2;
      continue;
    }
    if (char == '{' && _followsScriptMarker(tex, i)) {
      final close = closingBraces[i];
      if (close != null) scriptEnds.add(close);
    }
    i++;
  }
}

bool _isCommandAt(String tex, int index, String command) {
  if (!tex.startsWith(command, index)) return false;
  final next = index + command.length;
  return next >= tex.length || !_isAsciiLetter(tex.codeUnitAt(next));
}
