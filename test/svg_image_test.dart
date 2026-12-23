import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_html_latex/flutter_html_latex.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

const _svg =
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50">'
    '<rect width="100" height="50" fill="red"/></svg>';

final _dataUri = 'data:image/svg+xml;base64,${base64Encode(utf8.encode(_svg))}';

const _png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

Future<void> _pump(WidgetTester tester, String html) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: HtmlLatex(html))));

void main() {
  testWidgets('renders a base64 SVG image at its own size', (tester) async {
    await tester.runAsync(() async {
      await _pump(tester, '<p>a <img src="$_dataUri"> b</p>');
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(SvgPicture)), const Size(100, 50));
    expect(find.textContaining('❌'), findsNothing);
  });

  testWidgets('loads a .svg link with the SVG network loader', (tester) async {
    const url = 'https://example.com/a/pic.SVG?token=1';
    await _pump(tester, '<p><img src="$url" width="80" height="40"> \$x^2\$</p>');

    final picture = tester.widget<SvgPicture>(find.byType(SvgPicture));
    expect((picture.bytesLoader as SvgNetworkLoader).url, url);
  });

  testWidgets('keeps using Image for other formats', (tester) async {
    await _pump(tester, '<p><img src="$_png"></p>');

    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(SvgPicture), findsNothing);
  });

  testWidgets('shows the alt text when the SVG is broken', (tester) async {
    await tester.runAsync(() async {
      await _pump(tester, '<p><img src="data:image/svg+xml;base64,YWJj" alt="hình lỗi"></p>');
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.text('hình lỗi'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
