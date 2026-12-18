import 'package:flutter/material.dart';
import 'package:flutter_html_latex/flutter_html_latex.dart';
import 'package:flutter_math_fork/ast.dart' show EquationRowNode;
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';

const _longFormula =
    r'\left| \overrightarrow{AB} + \overrightarrow{AC} \right| = \sqrt{\left(2\overrightarrow{AB} + \overrightarrow{AD}\right)^2} = \sqrt{4AB^2 + AD^2} = \sqrt{4 \cdot 2^2 + 2^2} = \sqrt{20} = 2\sqrt{5}';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 300,
  bool? autoLineBreakDisplayOnly,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlLatex(
              html,
              style: const TextStyle(fontSize: 16),
              autoLineBreakDisplayOnly: autoLineBreakDisplayOnly,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

int _widgetSpanCount(WidgetTester tester) {
  var count = 0;
  for (final richText in tester.widgetList<RichText>(find.byType(RichText))) {
    richText.text.visitChildren((span) {
      if (span is WidgetSpan) count++;
      return true;
    });
  }
  return count;
}

void main() {
  group('inline math line break', () {
    testWidgets('splits a long inline formula into one span per part', (
      tester,
    ) async {
      await _pump(tester, 'Thay số, ta có \$$_longFormula\$. Đối chiếu.');

      expect(tester.takeException(), isNull);
      // 6 dấu = ở cấp ngoài cùng -> 6 phần.
      expect(find.byType(Math).evaluate().length, 6);
      expect(_widgetSpanCount(tester), 6);
      expect(find.byType(Wrap), findsNothing);
    });

    testWidgets('wraps the parts over several lines on a narrow width', (
      tester,
    ) async {
      await _pump(tester, 'Thay số, ta có \$$_longFormula\$. Đối chiếu.');

      final tops = [
        for (final element in find.byType(Math).evaluate())
          tester.getTopLeft(find.byWidget(element.widget)).dy,
      ];
      expect(tops.last, greaterThan(tops.first));
    });

    testWidgets('keeps the operator spacing at each break point', (
      tester,
    ) async {
      await _pump(tester, 'Ta có \$$_longFormula\$.');

      final maths = tester.widgetList<Math>(find.byType(Math)).toList();
      for (final math in maths.take(maths.length - 1)) {
        final last = math.ast!.greenRoot.children.last;
        expect(last, isA<EquationRowNode>());
        expect((last as EquationRowNode).children, isEmpty);
      }
      expect(
        maths.last.ast!.greenRoot.children.last,
        isNot(isA<EquationRowNode>()),
      );
    });

    testWidgets('keeps a short inline formula in one span', (tester) async {
      await _pump(tester, r'Ta được $a = 2$.');

      expect(find.byType(Math), findsOneWidget);
    });

    testWidgets('keeps a long formula without top-level break points whole', (
      tester,
    ) async {
      await _pump(
        tester,
        r'Xét $\left(a_1 + a_2 + a_3 + a_4 + a_5 + a_6 + a_7 + a_8 + a_9 + a_{10}\right)^2$.',
      );

      expect(find.byType(Math), findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });

    testWidgets('does not split when autoLineBreakDisplayOnly is true', (
      tester,
    ) async {
      await _pump(
        tester,
        'Ta có \$$_longFormula\$.',
        autoLineBreakDisplayOnly: true,
      );

      expect(find.byType(Math), findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });

    testWidgets('does not split when every break point is \\nobreak', (
      tester,
    ) async {
      await _pump(
        tester,
        r'Ta có $x^2 + y^2 =\nobreak 25 =\nobreak 5^2 =\nobreak 5 \cdot 5$.',
      );

      // Còn lại các điểm ngắt + và \cdot ở cấp ngoài cùng.
      expect(find.byType(Math).evaluate().length, 3);
    });

    testWidgets('display formulas still use the Wrap line breaking', (
      tester,
    ) async {
      await _pump(tester, 'Ta có \$\$$_longFormula\$\$');

      expect(tester.takeException(), isNull);
      expect(find.byType(Wrap), findsOneWidget);
    });
  });
}
