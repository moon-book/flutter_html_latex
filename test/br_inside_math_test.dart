import 'package:flutter/material.dart';
import 'package:flutter_html_latex/flutter_html_latex.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tex/flutter_tex.dart';

/// Solution part b) of question 21679191 after the source replaced every
/// `\n` with `<br/>`, including the line breaks inside `$...$`.
const _systemWithBr =
    r'Khi đó $\left\{ \begin{aligned}<br/>  &amp; C\in \left( Oxy \right):z=0'
    r' \\ <br/> &amp; C\in AB \\ <br/>\end{aligned} \right.$ suy ra '
    r'$\Leftrightarrow \left\{ \begin{aligned}<br/>  &amp; \frac{x-8}{2}=4 \\ '
    r'<br/> &amp; \frac{y-8}{-2}=4 \\ <br/>\end{aligned} \right.$';

String _mathOf(String html) => RegExp(
  r'<span class="math-inline">([\s\S]*?)</span>',
).allMatches(convertMarkdownToHtmlLatex(html)).map((m) => m.group(1)!).join();

void main() {
  group('br tags inside math', () {
    test('are dropped from inline math', () {
      final math = _mathOf(r'$a<br/>+b$ và $c<br>+<BR />d$');

      expect(math, isNot(contains('br')));
      expect(math, contains(r'\(a +b\)'));
      expect(math, contains(r'\(c + d\)'));
    });

    test('are dropped from block math', () {
      final html = convertMarkdownToHtmlLatex(r'$$x<br/>=1$$');

      expect(html, isNot(contains('br/')));
      expect(html, contains(r'\[x =1\]'));
    });

    test('outside math are kept as line breaks', () {
      final html = convertMarkdownToHtmlLatex(r'Dòng 1<br/>Dòng 2 $x$');

      expect(html, contains('<br/>'));
    });
  });

  testWidgets('renders MathType systems containing <br/> with flutter_math', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HtmlLatex(
              _systemWithBr,
              style: TextStyle(fontSize: 15),
              enableFallback: true,
              primaryScaleInline: 1.18,
              primaryScaleBlock: 1.0,
              mathJaxSupported: true,
              // Count whole formulas: keep each inline formula in one span.
              autoLineBreakDisplayOnly: true,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(Math2SVG), findsNothing);
    expect(find.textContaining('br/'), findsNothing);
    final formulas = tester.widgetList<Math>(find.byType(Math)).toList();
    expect(formulas, hasLength(2));
    for (final math in formulas) {
      expect(math.parseError, isNull);
      expect(math.options!.fontSize, closeTo(15 * 1.18, 0.001));
    }
  });
}
