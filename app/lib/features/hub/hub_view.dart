import 'dart:math' as math;

import 'package:homemade/design/hub_header.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/design/hub_sections.dart';
import 'package:homemade/design/pet_sprite.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:homemade/theme/window_class.dart';
import 'package:material_ui/material_ui.dart';

/// The layout of the hub for the class of the window (`docs/spec/hub.md`):
/// header, house, notices and sections, without scrolling as long as there
/// is room.
///
/// The values come ready to show.
class HubView extends StatelessWidget {
  const new({
    required this.header,
    required this.sections,
    this.notices = const [],
    this.onShowNotices,
    this.unclassified = 0,
    this.houseLabels = HubHouseLabels.icons,
    this.skyTime = CasaTime.night,
    this.skyWeather = CasaWeather.clear,
    this.dog,
    this.onOpenFinance,
    super.key,
  });

  final HubHeader header;
  final List<HubSection> sections;

  /// The notices, the most important first; without any their zone is not
  /// there.
  final List<HubNoticeData> notices;

  /// Opens all the notices.
  final VoidCallback? onShowNotices;

  /// Number on the badge of the house.
  final int unclassified;

  final HubHouseLabels houseLabels;

  /// The time of the day of the sky of the house.
  final CasaTime skyTime;

  /// The weather of the sky of the house.
  final CasaWeather skyWeather;

  /// The dog that walks on the lawn of the house.
  final PetSprite? dog;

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
    // Half of the window, from the top of the safe area.
    final half =
        MediaQuery.sizeOf(context).height / 2 -
        MediaQuery.paddingOf(context).top;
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
                : _column(context, size, rowHeight, half: half);
          },
        ),
      ),
    );
  }

  double _headerHeight(BuildContext context) =>
      HubHeader.heightOf(context, hasStatus: header.status != null);

  /// How many notices show: the others are in the sheet.
  static int _maxNotices({required bool large}) => large ? 3 : 1;

  /// Height of the notices and of the gap that comes with them.
  double _noticesRoom(BuildContext context, {required bool large}) =>
      notices.isEmpty
      ? 0
      : _gap +
            HubNotices.heightOf(
              context,
              count: notices.length,
              maxVisible: _maxNotices(large: large),
            );

  /// Compact and medium windows: one column, with the house down to [half] of
  /// the window when it fits, and the sections in all the room under it.
  ///
  /// The sections never go under [rowHeight]: the house gives way first.
  Widget _column(
    BuildContext context,
    Size size,
    double rowHeight, {
    required double half,
  }) {
    const padding = EdgeInsets.fromLTRB(
      AppSpacing.screenMargin,
      AppSpacing.screenMargin,
      AppSpacing.screenMargin,
      AppSpacing.xl,
    );
    final count = sections.length;
    // The house and the sections share this room.
    final room =
        size.height -
        padding.vertical -
        _headerHeight(context) -
        _noticesRoom(context, large: false) -
        2 * _gap;
    final houseHeight = math.min(
      room - HubSections.heightOf(count, rowHeight),
      math.max(
        HubHouse.minHeight,
        half - padding.top - _headerHeight(context) - _gap,
      ),
    );
    return _centered(
      padding: padding,
      child: houseHeight >= HubHouse.minHeight
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [
                header,
                SizedBox(height: houseHeight, child: _house(large: false)),
                if (notices.isNotEmpty) _notices(large: false),
                _sections(
                  HubSections.rowHeightIn(count, room - houseHeight),
                  large: false,
                ),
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

  /// Header at the top and sections at the bottom of [height], with the
  /// notices over the sections, or under the header when [large]. Without
  /// room the rows shrink together, then the column scrolls.
  Widget _withoutHouse(
    BuildContext context, {
    required double height,
    required double rowHeight,
    required bool large,
  }) {
    final count = sections.length;
    final room = math.max<double>(
      0,
      height -
          _headerHeight(context) -
          _noticesRoom(context, large: large) -
          _gap,
    );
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
            if (notices.isNotEmpty) _notices(large: large),
            _sections(smallest, large: large),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _group([
          header,
          if (large && notices.isNotEmpty) _notices(large: large),
        ]),
        _group([
          if (!large && notices.isNotEmpty) _notices(large: large),
          _sections(fitting, large: large),
        ]),
      ],
    );
  }

  Widget _group(List<Widget> children) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: _gap,
    children: children,
  );

  Widget _notices({required bool large}) => HubNotices(
    notices: notices,
    maxVisible: _maxNotices(large: large),
    onShowAll: onShowNotices,
  );

  Widget _house({required bool large}) => HubHouse(
    unclassified: unclassified,
    labels: houseLabels,
    time: skyTime,
    weather: skyWeather,
    dog: dog,
    largeLabel: large,
    onOpenFinance: onOpenFinance,
  );

  Widget _sections(double rowHeight, {required bool large}) =>
      HubSections(sections: sections, rowHeight: rowHeight, large: large);
}
