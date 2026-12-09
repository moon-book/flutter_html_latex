import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Reports the baseline of a [ScrollBaselineSource] placed somewhere inside
/// [child].
///
/// Scroll views never report a baseline, so a formula wrapped in a horizontal
/// [SingleChildScrollView] loses its baseline: a `PlaceholderAlignment.baseline`
/// span or a `CrossAxisAlignment.baseline` row then aligns the formula by its
/// box instead of its text, making it sit too high or too low next to text.
///
/// Only meant for horizontal scrolling, where the content is never shifted
/// vertically, so the source's baseline is also this box's baseline.
class ScrollBaseline extends SingleChildRenderObjectWidget {
  /// Creates a widget that forwards the baseline of the [ScrollBaselineSource]
  /// found in [child].
  const ScrollBaseline({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScrollBaseline();
}

/// Records the baseline of [child] during layout so an ancestor
/// [ScrollBaseline] can report it past a scroll view.
class ScrollBaselineSource extends SingleChildRenderObjectWidget {
  /// Creates a widget that records the baseline of [child].
  const ScrollBaselineSource({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScrollBaselineSource();
}

class _RenderScrollBaselineSource extends RenderProxyBox {
  final Map<TextBaseline, double?> _baselines = {};

  double? baselineFor(TextBaseline baseline) => _baselines[baseline];

  @override
  void performLayout() {
    super.performLayout();
    final child = this.child;
    _baselines.clear();
    if (child == null) {
      return;
    }
    for (final baseline in TextBaseline.values) {
      _baselines[baseline] = child.getDistanceToBaseline(baseline, onlyReal: true);
    }
  }
}

class _RenderScrollBaseline extends RenderProxyBox {
  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    return _findSource(this)?.baselineFor(baseline) ?? super.computeDistanceToActualBaseline(baseline);
  }

  static _RenderScrollBaselineSource? _findSource(RenderObject root) {
    _RenderScrollBaselineSource? found;
    void visit(RenderObject node) {
      if (found != null) {
        return;
      }
      if (node is _RenderScrollBaselineSource) {
        found = node;
        return;
      }
      node.visitChildren(visit);
    }

    root.visitChildren(visit);
    return found;
  }
}
