import 'package:flutter/material.dart';
import 'package:flutter_math_fork/ast.dart' show EquationRowNode, SyntaxTree;
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_tex/flutter_tex.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:fwfh_svg/fwfh_svg.dart';

import 'flutter_html_latex_runtime.dart';
import 'helper/array_column_spec.dart';
import 'helper/inline_fraction.dart';
import 'helper/left_aligned_blocks.dart';
import 'helper/scroll_baseline.dart';
import 'helper/trim_latex.dart';
import 'latex_style_data.dart';
import 'latex_widget_factory_config.dart';
import 'style_parser.dart';

/// Widget factory that renders LaTeX elements with comprehensive customization support.
///
/// Supports rendering elements with the following classes:
/// - `math-tex`: General math rendering (inline or display based on delimiters)
/// - `math-display`: Display mode math (large, centered)
/// - `math-inline`: Inline mode math (small, integrated with text)
///
/// Also supports these HTML tags:
/// - `<math>`: Standard HTML5 math element
///
/// This supports common delimiters such as `\(...\)`, `\[...\]`,
/// `$...$`, and `$$...$$`.
///
/// Example usage with customization:
/// ```dart
/// final config = LatexHtmlWidgetFactoryConfig(
///   baseFontSize: 14,
///   defaultColor: Colors.blue,
///   customStylesBuilder: (element) {
///     if (element.classes.contains('important')) {
///       return {'color': 'red', 'font-size': '16px'};
///     }
///     return null;
///   },
/// );
///
/// final factory = LatexHtmlWidgetFactory(config: config);
/// HtmlWidget(html, factoryBuilder: () => factory);
/// ```
class LatexHtmlWidgetFactory extends WidgetFactory with SvgFactory {
  /// Creates a [LatexHtmlWidgetFactory] with optional customization config.
  LatexHtmlWidgetFactory({LatexHtmlWidgetFactoryConfig? config}) : config = config ?? const LatexHtmlWidgetFactoryConfig();

  /// The configuration for this factory instance.
  final LatexHtmlWidgetFactoryConfig config;

  /// [SvgFactory] sets no error builder, so a broken SVG would load forever.
  @override
  Widget? buildImageWidget(BuildTree meta, ImageSource src) {
    final built = super.buildImageWidget(meta, src);
    if (built is! SvgPicture) return built;

    return SvgPicture(
      built.bytesLoader,
      width: built.width,
      height: built.height,
      fit: built.fit,
      allowDrawingOutsideViewBox: built.allowDrawingOutsideViewBox,
      placeholderBuilder: built.placeholderBuilder,
      semanticsLabel: built.semanticsLabel,
      excludeFromSemantics: built.excludeFromSemantics,
      errorBuilder: (context, error, _) => onErrorBuilder(context, meta, error, src) ?? widget0,
    );
  }

  @override
  void parse(BuildTree tree) {
    // Support multiple element classes
    if (tree.element.classes.contains('math-tex') ||
        tree.element.classes.contains('math-display') ||
        tree.element.classes.contains('math-inline') ||
        tree.element.localName == 'math') {
      // Determine if this should be display mode
      bool forceDisplayMode = tree.element.classes.contains('math-display');
      bool forceInlineMode = tree.element.classes.contains('math-inline');
      final inlineAlignment =
          _shouldCenterInlineMath(
            rawText: tree.element.text,
            forceInlineMode: forceInlineMode,
          )
          ? PlaceholderAlignment.middle
          : PlaceholderAlignment.baseline;

      final inlineParts = _splitInlineMath(
        rawText: tree.element.text,
        forceDisplayMode: forceDisplayMode,
        forceInlineMode: forceInlineMode,
      );

      tree.register(
        inlineParts == null
            ? BuildOp.inline(
                alignment: inlineAlignment,
                onRenderInlineBlock: (mathTree, _) => _MathWidgetBuilder(
                  config: config,
                  tree: mathTree,
                  forceDisplayMode: forceDisplayMode,
                  forceInlineMode: forceInlineMode,
                ).build(),
              )
            : _inlinePartsOp(parts: inlineParts, alignment: inlineAlignment),
      );
    }

    if (tree.element.localName == 'table') {
      _fillWidth(tree);
    }

    super.parse(tree);
  }

  static final _width = RegExp(
    r'(^|;)\s*width\s*:[^;]*',
    caseSensitive: false,
  );
  static final _pxWidth = RegExp(
    r'(^|;)\s*width\s*:\s*[\d.]+px',
    caseSensitive: false,
  );

  /// Makes a table fill the available width, whatever width was saved with it.
  /// Borders, alignment and colors are kept.
  static void _fillWidth(BuildTree tree) {
    final table = tree.element;
    final cells = table.querySelectorAll('td, th').where((cell) {
      var parent = cell.parent;
      while (parent != null && parent.localName != 'table') {
        parent = parent.parent;
      }
      return parent == table;
    }).toList();

    // px widths are the columns saved by the editor: a table width would make
    // them all equal.
    if (cells.any((c) => _pxWidth.hasMatch(c.attributes['style'] ?? ''))) {
      return;
    }

    _replaceWidth(table.attributes, 'width: 100%');
    for (final cell in cells) {
      // Same padding as the editor. A % width would be applied twice and break
      // the text into letters.
      _replaceWidth(cell.attributes, 'padding: 5px 3px');
    }
  }

  /// Drops the saved width and adds [css] at the end, where it wins over the
  /// other inline styles. `width: auto` instead would lose centering on resize.
  static void _replaceWidth(Map<Object, String> attributes, String css) {
    final style = (attributes['style'] ?? '').replaceAll(_width, '');
    attributes['style'] = '$style; $css';
  }

  /// Splits a long inline formula at its TeX break points (after top-level
  /// relations and binary operators) so each part becomes its own inline
  /// span and the paragraph can wrap between them like normal text.
  ///
  /// Returns null when the formula should stay a single span.
  List<SyntaxTree>? _splitInlineMath({
    required String rawText,
    required bool forceDisplayMode,
    required bool forceInlineMode,
  }) {
    if (!config.autoLineBreak ||
        !config.responsiveLayout ||
        config.autoLineBreakDisplayOnly ||
        config.customMathBuilder != null) {
      return null;
    }

    final parsed = _parseLatex(rawText);
    if (parsed == null) {
      return null;
    }

    final displayMode =
        (parsed.displayMode || forceDisplayMode) && !forceInlineMode;
    if (displayMode) {
      return null;
    }

    final tex = _prepareTex(parsed.tex, displayMode: false, config: config);
    if (tex.length < _kInlineBreakMinTexLength) {
      return null;
    }

    if (config.enableFallback &&
        _shouldPreferMath2Svg(config, tex, isDisplayMode: false)) {
      return null;
    }

    final math = Math.tex(
      tex,
      mathStyle: MathStyle.text,
      settings: const TexParserSettings(strict: Strict.ignore),
    );
    if (math.parseError != null) {
      return null;
    }

    final List<Math> parts;
    try {
      parts = math
          .texBreak(
            relPenalty: config.lineBreakRelPenalty,
            binOpPenalty: config.lineBreakBinOpPenalty,
            enforceNoBreak: config.enforceNoBreak,
          )
          .parts;
    } on Object {
      return null;
    }

    final asts = [for (final part in parts) part.ast];
    if (asts.length <= 1 || asts.contains(null)) {
      return null;
    }

    return [
      for (var i = 0; i < asts.length; i++)
        i < asts.length - 1 ? _withTrailingOrd(asts[i]!) : asts[i]!,
    ];
  }

  BuildOp _inlinePartsOp({
    required List<SyntaxTree> parts,
    required PlaceholderAlignment alignment,
  }) {
    return BuildOp.v2(
      debugLabel: 'math-inline-parts',
      onParsed: (mathTree) {
        final parent = mathTree.parent;
        final sub = parent.sub();
        for (final part in parts) {
          sub.append(
            WidgetBit.inline(
              parent,
              _MathWidgetBuilder(
                config: config,
                tree: mathTree,
                forceDisplayMode: false,
                forceInlineMode: true,
              ).buildPart(part),
              alignment: alignment,
            ),
          );
        }
        return sub;
      },
      priority: kPriorityInlineBlockDefault,
    );
  }
}

bool _shouldPreferMath2Svg(
  LatexHtmlWidgetFactoryConfig config,
  String tex, {
  required bool isDisplayMode,
}) {
  if (!config.mathJaxSupported) {
    return false;
  }

  // Keep flutter_math_fork as default renderer for quality/performance.
  // Only pre-route known risky patterns that can trigger layout asserts.
  final hasAlignedEnv = RegExp(r'\\begin\{(?:aligned|align\*?|gather\*?|multline\*?)\}', caseSensitive: false).hasMatch(tex);
  final hasEquationEnv = RegExp(r'\\begin\{equation\*?\}', caseSensitive: false).hasMatch(tex);

  final hasAlignmentMarker = tex.contains('&');
  final hasLatexLineBreak = tex.contains(r'\\');
  final rightArrowCount = RegExp(r'\\Rightarrow').allMatches(tex).length;

  // Primary freeze pattern (like ID:1438): inline-delimited, multiline aligned,
  // heavy chained transformations.
  final riskyInlineAligned = !isDisplayMode && hasAlignedEnv && hasLatexLineBreak && hasAlignmentMarker;
  final denseChainedInline = !isDisplayMode && hasAlignedEnv && rightArrowCount >= 3;

  // Equation blocks embedded in inline delimiters are also risky.
  final inlineEquationEnv = !isDisplayMode && hasEquationEnv;

  return riskyInlineAligned || denseChainedInline || inlineEquationEnv;
}

/// Inline formulas shorter than this (in TeX source characters) stay in one
/// span, so short ones such as `a = 2` are never split across lines.
const _kInlineBreakMinTexLength = 20;

/// Appends an empty ord (`{}` in TeX) to a broken part so its trailing
/// relation or binary operator keeps the spacing it had before the split:
/// a binary operator at the end of a row turns into an ord and loses its
/// spacing, and a relation loses the space on its right.
SyntaxTree _withTrailingOrd(SyntaxTree part) {
  return SyntaxTree(
    greenRoot: EquationRowNode(
      children: [...part.greenRoot.children, EquationRowNode.empty()],
    ),
  );
}

String _prepareTex(
  String tex, {
  required bool displayMode,
  required LatexHtmlWidgetFactoryConfig config,
}) {
  final normalizedTex = shrinkScriptFractions(
    normalizeLeftAlignedBlocks(expandArrayColumnRepeats(tex)),
  );
  return !displayMode && config.inlineFracAsDisplay
      ? promoteInlineFractions(normalizedTex)
      : normalizedTex;
}

/// Helper class that encapsulates the math widget building logic.
class _MathWidgetBuilder {
  _MathWidgetBuilder({
    required this.config,
    required this.tree,
    required this.forceDisplayMode,
    required this.forceInlineMode,
  });

  final LatexHtmlWidgetFactoryConfig config;
  final BuildTree tree;
  final bool forceDisplayMode;
  final bool forceInlineMode;

  /// Builds one inline part of a formula already split by
  /// `LatexHtmlWidgetFactory._splitInlineMath`.
  Widget buildPart(SyntaxTree ast) {
    final styleData = LatexStyleData(
      color: config.defaultColor,
      fontSize: config.baseFontSize,
      fontFamily: config.defaultFontFamily,
    ).merge(_extractStyles());
    final mathFontSize = (styleData.fontSize ?? config.baseFontSize) * config.primaryScaleInline;

    return Builder(
      builder: (context) {
        final color = styleData.color ?? config.defaultColor ?? (Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black);
        final widget = Math(
          ast: ast,
          mathStyle: MathStyle.text,
          textScaleFactor: 1,
          options: MathOptions(style: MathStyle.text, color: color, fontSize: mathFontSize),
          textStyle: styleData.toTextStyle().copyWith(fontSize: mathFontSize),
        );

        // A single part can still be wider than the line (e.g. a long root).
        return _wrapResponsive(child: widget, maxWidth: double.infinity, contentMaxWidth: double.infinity);
      },
    );
  }

  Widget build() {
    final rawText = tree.element.text;
    final parsed = _parseLatex(rawText);
    if (parsed == null) {
      return Text(rawText);
    }

    // Extract styles from HTML attributes and custom builders
    final styleData = LatexStyleData(
      color: config.defaultColor,
      fontSize: config.baseFontSize,
      fontFamily: config.defaultFontFamily,
    ).merge(_extractStyles());

    final fontSize = styleData.fontSize ?? config.baseFontSize;

    // Determine display mode
    bool displayMode = parsed.displayMode;
    if (forceDisplayMode) displayMode = true;
    if (forceInlineMode) displayMode = false;

    final tex = _prepareTex(parsed.tex, displayMode: displayMode, config: config);

    return LayoutBuilder(
      builder: (context, constraints) {
        final color = styleData.color ?? config.defaultColor ?? (Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black);

        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : MediaQuery.sizeOf(context).width;
        // Check for custom math builder first
        final customWidget = config.customMathBuilder?.call(tex, styleData);
        if (customWidget != null) {
          final dynamicWidth = _calculateLatexWidth(tex, fontSize, width);
          return config.responsiveLayout
              ? _wrapResponsive(
                  child: customWidget,
                  maxWidth: width,
                  contentMaxWidth: dynamicWidth,
                )
              : customWidget;
        }

        if (config.enableFallback && _shouldPreferMath2Svg(config, tex, isDisplayMode: displayMode)) {
          final dynamicWidth = _calculateLatexWidth(tex, fontSize, width);
          final earlyFallback = _buildMath2SvgFallback(
            tex: tex,
            rawText: rawText,
            styleData: styleData,
            dynamicWidth: dynamicWidth,
            dynamicHeight: _calculateLatexHeight(
              tex,
              styleData.fontSize ?? config.baseFontSize,
            ),
            isDisplayMode: displayMode,
          );

          return config.responsiveLayout
              ? _wrapResponsive(
                  child: earlyFallback,
                  maxWidth: width,
                  contentMaxWidth: dynamicWidth,
                )
              : earlyFallback;
        }

        final primaryScale = displayMode ? config.primaryScaleBlock : config.primaryScaleInline;
        final mathFontSize = fontSize * primaryScale;
        final dynamicWidth = _calculateLatexWidth(tex, mathFontSize, width);
        final mathOptions = MathOptions(
          style: displayMode ? MathStyle.display : MathStyle.text,
          color: color,
          fontSize: mathFontSize,
        );

        final widget = _buildPrimaryMath(
          tex: tex,
          rawText: rawText,
          styleData: styleData,
          displayMode: displayMode,
          mathOptions: mathOptions,
          mathFontSize: mathFontSize,
          dynamicWidth: dynamicWidth,
          width: width,
        );

        return config.responsiveLayout
            ? _wrapResponsive(
                child: widget,
                maxWidth: width,
                contentMaxWidth: dynamicWidth,
              )
            : widget;
      },
    );
  }

  Widget _buildMathErrorFallback({
    required FlutterMathException error,
    required String tex,
    required String rawText,
    required LatexStyleData styleData,
    required double dynamicWidth,
    required double width,
  }) {
    if (!config.enableFallback) {
      final customError = config.onMathError?.call(error, tex);
      return customError ?? Text(rawText, style: styleData.toTextStyle());
    }

    final fallback = _buildMath2SvgFallback(
      tex: tex,
      rawText: rawText,
      styleData: styleData,
      dynamicWidth: dynamicWidth,
      dynamicHeight: _calculateLatexHeight(tex, styleData.fontSize ?? config.baseFontSize),
      isDisplayMode: _isDisplayMath(tex),
    );

    return config.responsiveLayout
        ? _wrapResponsive(
            child: fallback,
            maxWidth: width,
            contentMaxWidth: dynamicWidth,
          )
        : fallback;
  }

  Widget _buildMath2SvgFallback({
    required String tex,
    required String rawText,
    required LatexStyleData styleData,
    required double dynamicWidth,
    required double dynamicHeight,
    required bool isDisplayMode,
  }) {
    final scale = isDisplayMode ? config.fallbackScaleBlock : config.fallbackScaleInline;
    final verticalPadding = config.fallbackVerticalPadding;

    return FutureBuilder<void>(
      future: FlutterHtmlLatexRuntime.ensureInitialized(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error ?? Exception('Unknown fallback error');
          final customError = config.onMathError?.call(error, tex);
          return customError ?? Text(rawText, style: styleData.toTextStyle());
        }

        if (snapshot.connectionState != ConnectionState.done) {
          return Text(rawText, style: styleData.toTextStyle());
        }

        return Padding(
          padding: EdgeInsets.symmetric(vertical: verticalPadding),
          child: Align(
            alignment: isDisplayMode ? Alignment.centerLeft : Alignment.centerLeft,
            child: Transform.scale(
              alignment: Alignment.centerLeft,
              scale: scale,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: 0, maxHeight: dynamicHeight, maxWidth: dynamicWidth),
                child: Math2SVG(
                  math: tex,
                  loadingWidgetBuilder: (_) => Text(rawText, style: styleData.toTextStyle()),
                  errorWidgetBuilder: (_, error) {
                    final fallbackError = error ?? Exception('Math2SVG render error');
                    final customError = config.onMathError?.call(fallbackError, tex);
                    return customError ?? Text(rawText, style: styleData.toTextStyle());
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  bool _isDisplayMath(String tex) {
    if (_shouldPreferMath2Svg(config, tex, isDisplayMode: true)) {
      return true;
    }

    return tex.contains(r'\\') || tex.contains(r'\sum') || tex.contains(r'\int') || tex.contains(r'\prod');
  }

  LatexStyleData _extractStyles() {
    var styles = <String, String>{};

    // 1. Parse inline style attribute
    final inlineStyle = tree.element.attributes['style'];
    if (inlineStyle != null && inlineStyle.isNotEmpty) {
      final parsed = StyleParser.parseInlineStyle(inlineStyle);
      styles = _styleDataToMap(parsed);
    }

    // 2. Apply custom styles builder
    final customStyles = config.customStylesBuilder?.call(tree.element);
    if (customStyles != null) {
      styles.addAll(customStyles);
    }

    // 3. Build final LatexStyleData
    return StyleParser.parseStyleMap(styles);
  }

  Map<String, String> _styleDataToMap(LatexStyleData data) {
    final map = <String, String>{};

    if (data.color != null) {
      map['color'] = _colorToHex(data.color!);
    }
    if (data.fontSize != null) {
      map['font-size'] = '${data.fontSize!.toInt()}px';
    }
    if (data.fontFamily != null) {
      map['font-family'] = data.fontFamily!;
    }
    if (data.fontWeight != null) {
      map['font-weight'] = _fontWeightToString(data.fontWeight!);
    }
    if (data.fontStyle != null) {
      map['font-style'] = data.fontStyle == FontStyle.italic ? 'italic' : 'normal';
    }

    return map;
  }

  String _colorToHex(Color color) {
    // ignore: deprecated_member_use
    final value = color.value;
    return '#${value.toRadixString(16).padLeft(8, '0').toUpperCase()}';
  }

  String _fontWeightToString(FontWeight weight) {
    if (weight == FontWeight.w100) return '100';
    if (weight == FontWeight.w200) return '200';
    if (weight == FontWeight.w300) return '300';
    if (weight == FontWeight.w400) return '400';
    if (weight == FontWeight.w500) return '500';
    if (weight == FontWeight.w600) return '600';
    if (weight == FontWeight.w700) return '700';
    if (weight == FontWeight.w800) return '800';
    if (weight == FontWeight.w900) return '900';
    return '400'; // default
  }

  double _calculateLatexHeight(String tex, double baseFontSize) {
    double height = baseFontSize * 1.2;

    final lineBreaks = RegExp(r'\\\\').allMatches(tex).length;
    final fractions = RegExp(r'\\frac').allMatches(tex).length;
    final binomials = RegExp(r'\\binom|\\choose').allMatches(tex).length;
    final matrices = RegExp(r'\\begin\{(matrix|pmatrix|bmatrix|vmatrix|Vmatrix)\}').allMatches(tex).length;
    final arrays = RegExp(r'\\begin\{array\}').allMatches(tex).length;
    final align = RegExp(r'\\begin\{align').allMatches(tex).length;
    final cases = RegExp(r'\\begin\{cases\}').allMatches(tex).length;
    final sqrts = RegExp(r'\\sqrt').allMatches(tex).length;
    final sums = RegExp(r'\\sum|\\int|\\prod|\\iint|\\iiint').allMatches(tex).length;
    final partials = RegExp(r'\\partial|\\frac\{d|\\frac\{\\partial').allMatches(tex).length;
    final limits = RegExp(r'\\limits|_\{|\^\{').allMatches(tex).length;

    if (lineBreaks > 0) {
      height += lineBreaks * (baseFontSize * 1.35);

      if (sums > 0) {
        height += lineBreaks * sums * (baseFontSize * 0.4);
      }

      if (cases > 0 || align > 0) {
        height += lineBreaks * (baseFontSize * 0.3);
      }
    }

    if (fractions > 0) {
      height += fractions * (baseFontSize * 0.8);
    }

    if (binomials > 0) {
      height += binomials * (baseFontSize * 0.6);
    }

    final nestedFracs = _countNestedStructures(tex, r'\frac');
    if (nestedFracs > fractions) {
      height += (nestedFracs - fractions) * (baseFontSize * 0.6);
    }

    if (matrices > 0 || arrays > 0) {
      final matrixCount = matrices + arrays;
      final estimatedRows = lineBreaks > 0 ? lineBreaks + 1 : 2;
      height += matrixCount * estimatedRows * (baseFontSize * 0.88);
    }

    if (sqrts > 0) {
      height += sqrts * (baseFontSize * 0.32);
    }

    if (partials > 0) {
      height += partials * (baseFontSize * 0.4);
    }

    if (sums > 0) {
      height += sums * (baseFontSize * 0.8);

      if (limits > 0) {
        height += baseFontSize * 0.32 * limits;
      }
    }

    if (lineBreaks >= 2 && (fractions > 1 || sums > 1)) {
      height *= 1.15;
    }

    final length = tex.length;
    if (length > 50 && lineBreaks == 0) {
      height += (length - 50) * 0.096;
    }

    return height.clamp(baseFontSize * 1.2, 125.0);
  }

  double _calculateLatexWidth(String tex, double baseFontSize, double availableWidth) {
    final lineBreaks = RegExp(r'\\\\').allMatches(tex).length;
    final fractions = RegExp(r'\\frac').allMatches(tex).length;
    final binomials = RegExp(r'\\binom|\\choose').allMatches(tex).length;
    final matrices = RegExp(r'\\begin\{(matrix|pmatrix|bmatrix|vmatrix|Vmatrix)\}').allMatches(tex).length;
    final arrays = RegExp(r'\\begin\{array\}').allMatches(tex).length;
    final sums = RegExp(r'\\sum|\\int|\\prod|\\iint|\\iiint').allMatches(tex).length;
    final partials = RegExp(r'\\partial|\\frac\{d|\\frac\{\\partial').allMatches(tex).length;
    final limits = RegExp(r'\\limits|_\{|\^\{').allMatches(tex).length;

    double width = tex.length * (baseFontSize * 0.58);
    width += fractions * (baseFontSize * 2.4);
    width += binomials * (baseFontSize * 1.5);
    width += (matrices + arrays) * (baseFontSize * 10);
    width += sums * (baseFontSize * 5);
    width += partials * (baseFontSize * 3.5);
    width += limits * (baseFontSize * 1.8);

    final nestedFracs = _countNestedStructures(tex, r'\frac');
    if (nestedFracs > 1) {
      width += (nestedFracs - 1) * (baseFontSize * 3);
    }

    // Multi-line formulas generally need less width.
    if (lineBreaks > 0) {
      width *= 0.78;
    }

    final minWidth = availableWidth * 0.35;
    final maxWidth = availableWidth * 2.2;
    return width.clamp(minWidth, maxWidth);
  }

  int _countNestedStructures(String tex, String command) {
    var depth = 0;
    var maxDepth = 0;

    var i = 0;
    while (i < tex.length) {
      if (i <= tex.length - command.length && tex.substring(i, i + command.length) == command) {
        depth++;
        maxDepth = maxDepth > depth ? maxDepth : depth;
        i += command.length;
      } else if (tex[i] == '}') {
        if (depth > 0) {
          depth--;
        }
        i++;
      } else {
        i++;
      }
    }

    return maxDepth;
  }

  Widget _buildPrimaryMath({
    required String tex,
    required String rawText,
    required LatexStyleData styleData,
    required bool displayMode,
    required MathOptions mathOptions,
    required double mathFontSize,
    required double dynamicWidth,
    required double width,
  }) {
    final widget = Math.tex(
      tex,
      mathStyle: displayMode ? MathStyle.display : MathStyle.text,
      textScaleFactor: 1,
      settings: const TexParserSettings(strict: Strict.ignore),
      options: mathOptions,
      textStyle: styleData.toTextStyle().copyWith(fontSize: mathFontSize),
      onErrorFallback: (error) => _buildMathErrorFallback(
        error: error,
        tex: tex,
        rawText: rawText,
        styleData: styleData,
        dynamicWidth: dynamicWidth,
        width: width,
      ),
    );

    if (!_shouldAutoLineBreak(
      tex: tex,
      displayMode: displayMode,
      dynamicWidth: dynamicWidth,
      width: width,
    )) {
      return widget;
    }

    try {
      final breakResult = widget.texBreak(
        relPenalty: config.lineBreakRelPenalty,
        binOpPenalty: config.lineBreakBinOpPenalty,
        enforceNoBreak: config.enforceNoBreak,
      );

      if (breakResult.parts.length <= 1) {
        return widget;
      }

      return _LineBrokenMath(maxWidth: width, parts: breakResult.parts);
    } catch (_) {
      return widget;
    }
  }

  bool _shouldAutoLineBreak({required String tex, required bool displayMode, required double dynamicWidth, required double width}) {
    if (!config.autoLineBreak || !config.responsiveLayout) {
      return false;
    }

    // Inline formulas are split into separate inline spans at parse time
    // (see `_splitInlineMath`); a Wrap block here would sit inside the text
    // as one rectangle and let following words float beside it.
    if (!displayMode) {
      return false;
    }

    if (!width.isFinite || width <= 0 || dynamicWidth <= width) {
      return false;
    }

    return tex.contains('+') ||
        tex.contains('-') ||
        tex.contains('=') ||
        tex.contains(r'\le') ||
        tex.contains(r'\ge') ||
        tex.contains(r'\lt') ||
        tex.contains(r'\gt') ||
        tex.contains(r'\times') ||
        tex.contains(r'\cdot');
  }
}

class _LineBrokenMath extends StatelessWidget {
  const _LineBrokenMath({required this.maxWidth, required this.parts});

  final double maxWidth;
  final List<Math> parts;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Wrap(
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: parts,
      ),
    );
  }
}

Widget _wrapResponsive({
  required Widget child,
  required double maxWidth,
  required double contentMaxWidth,
}) {
  if (child is _LineBrokenMath) {
    return child;
  }

  return ScrollBaseline(
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: ScrollBaselineSource(child: child),
    ),
  );
}

class _LatexPayload {
  const _LatexPayload({required this.tex, required this.displayMode});

  final String tex;
  final bool displayMode;
}

bool _shouldCenterInlineMath({required String rawText, required bool forceInlineMode}) {
  if (!forceInlineMode) {
    return false;
  }

  final parsed = _parseLatex(rawText);
  if (parsed == null || parsed.displayMode) {
    return false;
  }

  // Only fractions sit symmetrically around the math axis, so centering them
  // looks right. Everything else (overlines, primes, sub/superscripts, and
  // fractions inside scripts) is asymmetric: centering pushes its baseline
  // below the surrounding text.
  return hasFractionOutsideScripts(parsed.tex);
}

_LatexPayload? _parseLatex(String rawText) {
  final raw = rawText.trim();
  if (raw.isEmpty) {
    return null;
  }

  final wrappers = <({String open, String close, bool displayMode})>[
    (open: r'\[', close: r'\]', displayMode: true),
    (open: r'\(', close: r'\)', displayMode: false),
    (open: r'$$', close: r'$$', displayMode: true),
    (open: r'$', close: r'$', displayMode: false),
  ];

  for (final wrapper in wrappers) {
    if (raw.startsWith(wrapper.open) && raw.endsWith(wrapper.close)) {
      final start = wrapper.open.length;
      final end = raw.length - wrapper.close.length;
      final inner = trimLatex(raw.substring(start, end));
      if (inner.isEmpty) {
        return null;
      }

      return _LatexPayload(tex: inner, displayMode: wrapper.displayMode);
    }
  }

  return _LatexPayload(tex: raw, displayMode: false);
}
