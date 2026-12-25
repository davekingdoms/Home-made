import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:homemade/features/profile_photo/photo_crop.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

const cropTitle = 'Ritaglia';
const cropHelp = 'Sposta e ingrandisci con due dita.';
const usePhotoLabel = 'Usa la foto';
const cropFailed = 'Ritaglio non riuscito. Riprova.';

/// Opens "Ritaglia" on [photo], which it disposes; the JPEG cropped, or
/// null when the person goes back.
///
/// It has no route: without the photo just chosen there is nothing to show.
Future<Uint8List?> showPhotoCrop(BuildContext context, ui.Image photo) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<Uint8List>(
        fullscreenDialog: true,
        builder: (context) => PhotoCropScreen(photo: photo),
      ),
    );

/// "Ritaglia" (`docs/spec/impostazioni.md`, I2): the photo under a circle,
/// moved with one finger and made larger with two.
class PhotoCropScreen extends StatefulWidget {
  const new({required this.photo, super.key});

  final ui.Image photo;

  @override
  State<PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<PhotoCropScreen> {
  CropFrame? _frame;
  double _lastScale = 1;
  bool _saving = false;

  @override
  void dispose() {
    widget.photo.dispose();
    super.dispose();
  }

  Future<void> _use() async {
    final frame = _frame;
    if (frame == null || _saving) return;
    setState(() => _saving = true);
    try {
      final jpeg = await cropPhoto(widget.photo, frame.source);
      // Not after the person went back meanwhile: the pop would close the
      // screen under this one.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop(jpeg);
      }
    } on Object catch (error) {
      developer.log('crop failed: ${error.runtimeType}', name: 'photo');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(cropFailed),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  void _zoom(double ratio) {
    final frame = _frame;
    if (frame == null) return;
    setState(() => _frame = frame.transformed(ratio: ratio));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: const Text(cropTitle),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: LayoutBuilder(builder: _photo)),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(
                cropHelp,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenMargin,
                0,
                AppSpacing.screenMargin,
                AppSpacing.md,
              ),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: AppSpacing.xs,
                overflowSpacing: AppSpacing.xs,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Annulla'),
                  ),
                  FilledButton.icon(
                    onPressed: _saving ? null : () => unawaited(_use()),
                    icon: const Icon(
                      Symbols.check_rounded,
                      size: AppSizes.iconSmall,
                    ),
                    label: const Text(usePhotoLabel),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photo(BuildContext context, BoxConstraints constraints) {
    final area = constraints.biggest;
    final diameter = math
        .max(1, area.shortestSide - 2 * AppSpacing.screenMargin)
        .toDouble();
    final frame = _frame =
        _frame?.resized(diameter) ??
        CropFrame(
          image: Size(
            widget.photo.width.toDouble(),
            widget.photo.height.toDouble(),
          ),
          diameter: diameter,
        );
    final center = area.center(Offset.zero);
    return Semantics(
      label: 'Foto da ritagliare',
      value: 'Ingrandimento ${(frame.zoom * 100).round()}%',
      increasedValue: 'Più grande',
      decreasedValue: 'Più piccola',
      onIncrease: () => _zoom(1.25),
      onDecrease: () => _zoom(0.8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The photo follows the finger from the first touch.
        dragStartBehavior: DragStartBehavior.down,
        onScaleStart: (_) => _lastScale = 1,
        onScaleUpdate: (details) => setState(() {
          _frame = _frame!.transformed(
            focal: details.localFocalPoint - center,
            delta: details.focalPointDelta,
            ratio: details.scale / _lastScale,
          );
          _lastScale = details.scale;
        }),
        child: ClipRect(
          child: CustomPaint(
            size: area,
            painter: _CropPainter(
              photo: widget.photo,
              frame: frame,
              shade: Theme.of(context).colorScheme.surface
                  .withValues(alpha: 0.72),
              ring: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// The photo, shaded outside the circle.
class _CropPainter extends CustomPainter {
  const new({
    required this.photo,
    required this.frame,
    required this.shade,
    required this.ring,
  });

  final ui.Image photo;
  final CropFrame frame;
  final Color shade;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final circle = Rect.fromCircle(center: center, radius: frame.diameter / 2);
    canvas
      ..drawImageRect(
        photo,
        Offset.zero & frame.image,
        frame.photoRect.shift(center),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addOval(circle),
        Paint()..color = shade,
      )
      ..drawOval(
        circle,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = ring,
      );
  }

  @override
  bool shouldRepaint(_CropPainter oldDelegate) =>
      oldDelegate.photo != photo ||
      oldDelegate.frame != frame ||
      oldDelegate.shade != shade ||
      oldDelegate.ring != ring;
}
