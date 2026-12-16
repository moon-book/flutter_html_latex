import 'package:flutter/material.dart';
import 'package:flutter_html_latex/flutter_html_latex.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, Widget child) {
  return tester.pumpWidget(
    MaterialApp(home: Scaffold(body: Center(child: child))),
  );
}

WidgetSpan? _firstWidgetSpan(WidgetTester tester) {
  for (final richText in tester.widgetList<RichText>(find.byType(RichText))) {
    WidgetSpan? found;
    richText.text.visitChildren((span) {
      if (span is WidgetSpan) {
        found = span;
        return false;
      }
      return true;
    });
    if (found != null) return found;
  }
  return null;
}

/// Global y of [finder]'s alphabetic baseline. Baselines may only be queried
/// during layout, so borrow the intrinsics flag to read it from a test.
double _baselineY(WidgetTester tester, Finder finder) {
  final box = tester.renderObject<RenderBox>(finder);
  RenderObject.debugCheckingIntrinsics = true;
  try {
    final baseline = box.getDistanceToBaseline(
      TextBaseline.alphabetic,
      onlyReal: true,
    )!;
    return box.localToGlobal(Offset(0, baseline)).dy;
  } finally {
    RenderObject.debugCheckingIntrinsics = false;
  }
}

void main() {
  group('inline math placeholder alignment', () {
    testWidgets('aligns overline formula to text baseline', (tester) async {
      await _pump(
        tester,
        const HtmlLatex(r"x <span class='math-inline'>\(\overline{A'C}\)</span>"),
      );

      expect(_firstWidgetSpan(tester)?.alignment, PlaceholderAlignment.baseline);
    });

    testWidgets('aligns sub/superscript formula to text baseline', (
      tester,
    ) async {
      await _pump(
        tester,
        const HtmlLatex(r'x <span class="math-inline">\(x_1^2 + y\)</span>'),
      );

      expect(_firstWidgetSpan(tester)?.alignment, PlaceholderAlignment.baseline);
    });

    testWidgets('keeps fractions centered on the text line', (tester) async {
      await _pump(
        tester,
        const HtmlLatex(r'x <span class="math-inline">\(\frac{1}{2}\)</span>'),
      );

      expect(_firstWidgetSpan(tester)?.alignment, PlaceholderAlignment.middle);
    });

    testWidgets('keeps promoted dfrac centered on the text line', (
      tester,
    ) async {
      await _pump(
        tester,
        const HtmlLatex(
          r'x <span class="math-inline">\(x = \dfrac{a}{b}\)</span>',
        ),
      );

      expect(_firstWidgetSpan(tester)?.alignment, PlaceholderAlignment.middle);
    });

    testWidgets('aligns formula with fraction only in subscript to text baseline', (
      tester,
    ) async {
      await _pump(
        tester,
        const HtmlLatex(
          r'x <span class="math-inline">\(\log_{3}\left(x^{2}+4x\right)+\log_{\dfrac{1}{3}}5=0\)</span>',
        ),
      );

      expect(_firstWidgetSpan(tester)?.alignment, PlaceholderAlignment.baseline);
    });

    testWidgets('does not treat \\overline as a fraction command', (
      tester,
    ) async {
      await _pump(
        tester,
        const HtmlLatex(r'x <span class="math-inline">\(\overrightarrow{CB}\)</span>'),
      );

      expect(_firstWidgetSpan(tester)?.alignment, PlaceholderAlignment.baseline);
    });

    testWidgets('formula-only content shares baseline with a label in a baseline row', (
      tester,
    ) async {
      await _pump(
        tester,
        const Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('A.', style: TextStyle(fontSize: 16)),
            SizedBox(width: 8),
            Flexible(
              child: HtmlLatex(
                r"<span class='math-inline'>\(\overline{A'C}\)</span>",
                style: TextStyle(fontSize: 16),
                primaryScaleInline: 1.18,
              ),
            ),
          ],
        ),
      );

      final labelBaseline = _baselineY(tester, find.text('A.'));
      final mathBaseline = _baselineY(tester, find.byType(Math));
      final htmlBaseline = _baselineY(tester, find.byType(HtmlLatex));

      // The horizontal scroll wrapper must not swallow the formula baseline.
      expect(htmlBaseline, closeTo(mathBaseline, 0.5));
      expect(mathBaseline, closeTo(labelBaseline, 0.5));
    });
  });
}
