import 'package:flutter/material.dart';
import 'package:flutter_html_latex/flutter_html_latex.dart';
import 'package:flutter_html_latex/src/helper/trim_latex.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('trimLatex', () {
    test('trims surrounding whitespace', () {
      expect(trimLatex('  x+1 \n'), 'x+1');
    });

    test('drops a trailing control space instead of leaving a lone backslash', () {
      expect(trimLatex(r'\overrightarrow{c}.\ '), r'\overrightarrow{c}.');
    });

    test('drops several trailing control spaces', () {
      expect(trimLatex(r'a\ \ '), 'a');
    });

    test('keeps a trailing row break', () {
      expect(trimLatex(r'a \\ '), r'a \\');
    });

    test('keeps inner control spaces', () {
      expect(trimLatex(r'a,\ b'), r'a,\ b');
    });
  });

  testWidgets('trailing control space does not widen the inline formula', (tester) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<double> mathWidth(String tex) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HtmlLatex(
            'x \$$tex\$ y',
            style: const TextStyle(fontSize: 16),
            mathJaxSupported: false,
            // Measure the whole formula: keep it in one span.
            autoLineBreakDisplayOnly: true,
            enableFallback: true,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return tester.getSize(find.byType(Math)).width;
    }

    final withSpace = await mathWidth(r'\overrightarrow{AD}=\overrightarrow{c}.\ ');
    final withoutSpace = await mathWidth(r'\overrightarrow{AD}=\overrightarrow{c}.');

    expect(withSpace, closeTo(withoutSpace, 0.5));
  });
}
