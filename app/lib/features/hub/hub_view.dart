import 'dart:math' as math;

import 'package:homemade/design/hub_header.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/hub_sections.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:homemade/theme/window_class.dart';
import 'package:material_ui/material_ui.dart';

/// The layout of the hub for the class of the window (`docs/spec/hub.md`):
/// header, house and sections, without scrolling as long as there is room.
///
/// The values come ready to show.
class HubView extends StatelessWidget {
  const new({
    required this.header,
    required this.sections,
    this.unclassified = 0,
    this.onOpenFinance,
    super.key,
  });

  final HubHeader header;
  final List<HubSection> sections;

  /// Number on the badge of the house.
  final int unclassified;

  /// What the house opens.
  final VoidCallback? onOpenFinance;

  /// Widest column of a medium window, and of an expanded one without the
  /// house.
  static const double maxColumnWidth = 720;

  /// Part of the width of an expanded window that the house takes.
  static const double houseFraction = 0.55;

  static const double _gap = AppSpacing.md;

  @override
  Widget build(BuildContext context) {
    final large = WindowClass.of(context) == WindowClass.expanded;
    return SafeArea(
      child: AppTextScale.clamp(
        maxScaleFactor: AppTextScale.hubMax,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final rowHeight = HubSections.rowHeightFor(
              sections.length,
              available: size.height,
              large: large,
            );
            return large
                ? _expanded(context, size, rowHeight)
                : _column(context, size, rowHeight);
          },
        ),
      ),
    );
  }

  double _headerHeight(BuildContext context) =>
      HubHeader.heightOf(context, hasStatus: header.status != null);

  /// Compact and medium windows: one column, with the house in the middle
  /// when it fits.
  Widget _column(BuildContext context, Size size, double rowHeight) {
    const padding = EdgeInsets.fromLTRB(
      AppSpacing.screenMargin,
      AppSpacing.screenMargin,
      AppSpacing.screenMargin,
      AppSpacing.xl,
    );
    final houseHeight =
        size.height -
        padding.vertical -
        _headerHeight(context) -
        HubSections.heightOf(sections.length, rowHeight) -
        2 * _gap;
    return _centered(
      padding: padding,
      child: houseHeight >= HubHouse.minHeight
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [
                header,
                Expanded(child: _house(large: false)),
                _sections(rowHeight, large: false),
              ],
            )
          : _withoutHouse(
              context,
              height: size.height - padding.vertical,
              rowHeight: rowHeight,
              large: false,
            ),
    );
  }

  /// Expanded windows: the house on the left when it fits, the rest on the
  /// right.
  Widget _expanded(BuildContext context, Size size, double rowHeight) {
    const padding = EdgeInsets.all(AppSpacing.xl);
    final height = size.height - padding.vertical;
    final column = _withoutHouse(
      context,
      height: height,
      rowHeight: rowHeight,
      large: true,
    );
    if (height < HubHouse.minHeight) {
      return _centered(padding: padding, child: column);
    }
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.xl,
        children: [
          SizedBox(
            width: (size.width - padding.horizontal) * houseFraction,
            child: _house(large: true),
          ),
          Expanded(child: column),
        ],
      ),
    );
  }

  Widget _centered({required EdgeInsets padding, required Widget child}) =>
      Padding(
        padding: padding,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxColumnWidth),
            child: child,
          ),
        ),
      );

  /// Header at the top and sections at the bottom of [height]. Without room
  /// the rows shrink together, then the column scrolls.
  Widget _withoutHouse(
    BuildContext context, {
    required double height,
    required double rowHeight,
    required bool large,
  }) {
    final count = sections.length;
    final room = math.max<double>(0, height - _headerHeight(context) - _gap);
    final smallest =
        HubSections.minRowFactor *
        HubSections.baseRowHeight(count, large: large);
    final fitting = math.min(rowHeight, HubSections.rowHeightIn(count, room));
    if (fitting < smallest) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: _gap,
          children: [
            header,
            _sections(smallest, large: large),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        header,
        _sections(fitting, large: large),
      ],
    );
  }

  Widget _house({required bool large}) => HubHouse(
    unclassified: unclassified,
    largeLabel: large,
    onOpenFinance: onOpenFinance,
  );

  Widget _sections(double rowHeight, {required bool large}) =>
      HubSections(sections: sections, rowHeight: rowHeight, large: large);
}
