import 'package:material_ui/material_ui.dart';

/// Touch buttons in rows that fill the width exactly and touch each other, to save space.
/// The number of columns follows from [minItemWidth].
class ButtonGrid extends StatelessWidget {
  const ButtonGrid({
    required this.minItemWidth,
    required this.itemHeight,
    required this.children,
    this.columns,
    super.key,
  });

  final double minItemWidth;
  final double itemHeight;
  final List<Widget> children;

  /// A fixed number of columns instead of the one derived from [minItemWidth].
  final int? columns;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final count =
            columns ??
            (constraints.maxWidth / minItemWidth).floor().clamp(
              1,
              children.isEmpty ? 1 : children.length,
            );
        final width = constraints.maxWidth / count;
        return Wrap(
          children: [
            for (final child in children)
              SizedBox(width: width, height: itemHeight, child: child),
          ],
        );
      },
    );
  }
}
