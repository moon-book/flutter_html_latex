import 'package:flutter_html_latex/src/helper/inline_fraction.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('promoteInlineFractions', () {
    test('promotes a top-level \\frac to \\dfrac', () {
      expect(promoteInlineFractions(r'\frac{3}{10}.'), r'\dfrac{3}{10}.');
    });

    test('promotes every top-level fraction in an expression', () {
      expect(
        promoteInlineFractions(r'P = \frac{0,3}{0,5} + \frac{1}{2}'),
        r'P = \dfrac{0,3}{0,5} + \dfrac{1}{2}',
      );
    });

    test('keeps nested fractions in text style', () {
      expect(
        promoteInlineFractions(r'\frac{1}{1+\frac{1}{x}}'),
        r'\dfrac{1}{1+\frac{1}{x}}',
      );
    });

    test('keeps fractions inside superscripts and subscripts', () {
      expect(promoteInlineFractions(r'x^{\frac{1}{2}}'), r'x^{\frac{1}{2}}');
      expect(promoteInlineFractions(r'x^\frac12'), r'x^\frac12');
      expect(promoteInlineFractions(r'a_ \frac12'), r'a_ \frac12');
    });

    test('leaves \\dfrac, \\tfrac and other commands untouched', () {
      expect(promoteInlineFractions(r'\dfrac{1}{2}'), r'\dfrac{1}{2}');
      expect(promoteInlineFractions(r'\tfrac{1}{2}'), r'\tfrac{1}{2}');
      expect(promoteInlineFractions(r'\fracture'), r'\fracture');
    });

    test('ignores escaped braces when tracking depth', () {
      expect(
        promoteInlineFractions(r'\{ \frac{1}{2} \}'),
        r'\{ \dfrac{1}{2} \}',
      );
    });

    test('promotes fractions with double-braced arguments (q21833805)', () {
      expect(
        promoteInlineFractions(
          r'\Delta :\frac{{x - 2}}{1} = \frac{{y - 3}}{1} = \frac{{z + 1}}{2}',
        ),
        r'\Delta :\dfrac{{x - 2}}{1} = \dfrac{{y - 3}}{1} = \dfrac{{z + 1}}{2}',
      );
    });

    test('promotes solution fractions after \\left...\\right groups', () {
      const tex =
          r'\sin \left( {\Delta ,(P)} \right) = '
          r'\frac{{|1.1 + 1.2 + 2.( - 1)|}}'
          r'{{\sqrt {{1^2} + {1^2} + {2^2}} .\sqrt {{1^2} + {2^2} + {{( - 1)}^2}} }}'
          r' = \frac{1}{6}.';
      final result = promoteInlineFractions(tex);
      expect(RegExp(r'\\dfrac').allMatches(result).length, 2);
      expect(result, isNot(contains(r' \frac')));
    });

    test(
      'promotes \\frac after \\lim _{...} and keeps nested ones (q21803664)',
      () {
        expect(
          promoteInlineFractions(
            r'\lim _{x \rightarrow \pm \infty} '
            r'\frac{x\left(2+\frac{1}{x}\right)}{|x| \sqrt{m+\frac{1}{x}}}',
          ),
          r'\lim _{x \rightarrow \pm \infty} '
          r'\dfrac{x\left(2+\frac{1}{x}\right)}{|x| \sqrt{m+\frac{1}{x}}}',
        );
      },
    );

    test('promotes \\frac inside \\left(...\\right) at top level', () {
      expect(
        promoteInlineFractions(
          r'D=\left(-\frac{1}{\sqrt{-m}} ; \frac{1}{\sqrt{-m}}\right)',
        ),
        r'D=\left(-\dfrac{1}{\sqrt{-m}} ; \dfrac{1}{\sqrt{-m}}\right)',
      );
    });

    test('promotes \\frac inside a bare wrapping group (q11805299)', () {
      expect(
        promoteInlineFractions(r'{y=\frac{x-1}{\sqrt{x^2-2 x+3}}}'),
        r'{y=\dfrac{x-1}{\sqrt{x^2-2 x+3}}}',
      );
      expect(
        promoteInlineFractions(
          r'{y=\frac{\sqrt{2024-1012 x}}{|2 x-1|-x}}',
        ),
        r'{y=\dfrac{\sqrt{2024-1012 x}}{|2 x-1|-x}}',
      );
      expect(
        promoteInlineFractions(
          r'{D=(-\infty ; 2] \backslash\left\{1 ; \frac{1}{3}\right\}}',
        ),
        r'{D=(-\infty ; 2] \backslash\left\{1 ; \dfrac{1}{3}\right\}}',
      );
    });

    test('promotes \\frac inside nested bare groups', () {
      expect(
        promoteInlineFractions(r'a={{\frac{1}{2}}}'),
        r'a={{\dfrac{1}{2}}}',
      );
    });

    test('keeps \\frac inside command arguments small', () {
      expect(
        promoteInlineFractions(r'\sqrt{\frac{1}{2}}'),
        r'\sqrt{\frac{1}{2}}',
      );
      expect(
        promoteInlineFractions(r'\sqrt {\frac{1}{2}}'),
        r'\sqrt {\frac{1}{2}}',
      );
      expect(
        promoteInlineFractions(r'\sqrt[3]{\frac{1}{2}}'),
        r'\sqrt[3]{\frac{1}{2}}',
      );
      expect(
        promoteInlineFractions(r'\text{a}{\frac{1}{2}}'),
        r'\text{a}{\frac{1}{2}}',
      );
    });

    test('keeps \\frac inside a group used as script base small', () {
      expect(promoteInlineFractions(r'{\frac{1}{2}}^2'), r'{\frac{1}{2}}^2');
      expect(promoteInlineFractions(r'{\frac{1}{2}} _n'), r'{\frac{1}{2}} _n');
    });

    test('returns input unchanged when it has no fraction', () {
      expect(promoteInlineFractions(r'P(A|B)=0,5'), r'P(A|B)=0,5');
    });
  });

  group('shrinkScriptFractions', () {
    test('rewrites \\dfrac inside a braced subscript to \\frac', () {
      expect(
        shrinkScriptFractions(r'\log_{3}\left(x^{2}+4x\right)+\log_{\dfrac{1}{3}}5=0'),
        r'\log_{3}\left(x^{2}+4x\right)+\log_{\frac{1}{3}}5=0',
      );
    });

    test('rewrites \\dfrac right after a script marker', () {
      expect(shrinkScriptFractions(r'2^ \dfrac{1}{3}'), r'2^ \frac{1}{3}');
    });

    test('rewrites \\dfrac nested deeper in a superscript', () {
      expect(
        shrinkScriptFractions(r'e^{x+\sqrt{\dfrac{1}{2}}}'),
        r'e^{x+\sqrt{\frac{1}{2}}}',
      );
    });

    test('keeps \\dfrac outside scripts and other commands untouched', () {
      expect(
        shrinkScriptFractions(r'\dfrac{1}{x_1}+a_{\dfracx}+{x}^{2}\dfrac{1}{2}'),
        r'\dfrac{1}{x_1}+a_{\dfracx}+{x}^{2}\dfrac{1}{2}',
      );
    });
  });

  group('hasFractionOutsideScripts', () {
    test('ignores fractions inside scripts', () {
      expect(hasFractionOutsideScripts(r'\log_{\dfrac{1}{3}}5=0'), isFalse);
      expect(hasFractionOutsideScripts(r'2^\frac{1}{3}+x'), isFalse);
    });

    test('detects fractions outside scripts', () {
      expect(hasFractionOutsideScripts(r'y=\frac{1}{x_1}'), isTrue);
      expect(hasFractionOutsideScripts(r'a_{1}+\left(\tfrac{1}{2}\right)'), isTrue);
      expect(hasFractionOutsideScripts(r'{x}^{2}+\dbinom{n}{k}'), isTrue);
    });

    test('does not treat \\overline as a fraction', () {
      expect(hasFractionOutsideScripts(r'\overline{AB}'), isFalse);
    });
  });
}
