@Tags(['golden'])
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/features/auth/unlock_shield.dart';
import 'package:homemade/features/household/household_repository.dart';
import 'package:homemade/features/hub/hub_notices_sheet.dart';
import 'package:homemade/features/news/news.dart';
import 'package:homemade/features/news/news_screen.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/profile_photo/photo_crop_screen.dart';
import 'package:homemade/features/profile_photo/photo_picker.dart';
import 'package:homemade/features/profile_photo/profile_photo_picker.dart';
import 'package:homemade/features/settings/appearance_screen.dart';
import 'package:homemade/features/settings/pets_screen.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/news_fakes.dart';
import '../helpers/pump_app.dart';

/// An invented landscape photo: a gradient.
Uint8List _picture() {
  final image = img.Image(width: 640, height: 400);
  for (final pixel in image) {
    pixel.setRgb(pixel.x * 255 ~/ 640, pixel.y * 255 ~/ 400, 160);
  }
  return img.encodePng(image);
}

/// The sheet of the notices (B2) and the settings (I1–I5, I9, I12) on
/// a phone, in Teal, one pixel per dp.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  void screen(
    String name, {
    required String location,
    String theme = 'dark',
    String labels = 'icons',
    double textScale = 1,
    bool secure = false,
    FakeHouseholdRepository? households,
    FakeHouseholdSettingsRepository? householdSettings,
    FakePetsRepository? pets,
    FakeFinanceRemote? finance,
    List<NewsEntry> news = const [],
    PhotoPicker? photoPicker,
    Future<void> Function(WidgetTester tester)? then,
  }) {
    testWidgets(name, (tester) async {
      WidgetsApp.debugAllowBannerOverride = false;
      addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(
        tester,
        location: location,
        window: const Size(390, 844),
        hub: FakeHubRepository(
          hubData(bankProblems: const [syncFailed, consentExpiring]),
        ),
        lock: FakeDeviceLock(secure: secure, unlocks: true),
        paypal: FakePaypalRepository(paypalMe: 'AnnaEsempio'),
        accountSettings: FakeAccountSettingsRepository(
          notice: (version: 'p2', readAt: DateTime(2031, 11, 23, 10)),
        ),
        preferences: FakePreferencesRepository(
          account: {'appearance.theme': theme, 'hub.labels': labels},
        ),
        households: households,
        householdSettings: householdSettings,
        pets: pets,
        finance: finance,
        news: news,
        photoPicker: photoPicker,
        now: DateTime(2031, 12, 6, 9, 40),
        // A city: the sky of the morning.
        store: MemoryLocalStore(location: testCityChoice),
      );
      await then?.call(tester);
      await expectLater(
        find.byType(UnlockShield),
        matchesGoldenFile('goldens/$name.png'),
      );
    });
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byType(HubMoreNotices));
    await tester.pumpAndSettle();
    expect(find.byType(HubNoticesSheet), findsOneWidget);
  }

  screen('b2_sheet_3', location: '/', then: openSheet);
  screen('b2_sheet_text_200', location: '/', textScale: 2, then: openSheet);
  screen('i3_teal_dark', location: '/settings/appearance');
  screen('i3_light', location: '/settings/appearance', theme: 'light');
  screen('i3_labels_text', location: '/settings/appearance', labels: 'text');
  screen('i3_text_200', location: '/settings/appearance', textScale: 2);
  screen(
    'i3_sky',
    location: '/settings/appearance',
    then: (tester) async {
      await tester.scrollUntilVisible(
        find.text(AppearanceScreen.skyNote),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    },
  );
  screen('i3_1_dark', location: '/settings/appearance/location');
  screen('i1_dark', location: '/settings', secure: true);
  screen('i1_light', location: '/settings', theme: 'light', secure: true);
  screen('i1_text_200', location: '/settings', textScale: 2, secure: true);
  screen('i2_dark', location: '/settings/account', secure: true);
  screen(
    'i2_photo_sheet_dark',
    location: '/settings/account',
    secure: true,
    then: (tester) async {
      await tester.tap(find.text(changePhotoLabel));
      await tester.pumpAndSettle();
    },
  );
  screen(
    'i2_photo_crop_dark',
    location: '/settings/account',
    secure: true,
    photoPicker: () async => _picture(),
    then: (tester) async {
      await tester.tap(find.text(changePhotoLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Foto tua'));
      for (
        var i = 0;
        i < 100 && !tester.any(find.byType(PhotoCropScreen));
        i++
      ) {
        // The engine decodes the photo in the real time.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    },
  );
  screen('i9_dark', location: '/settings/security', secure: true);
  screen('i9_no_lock', location: '/settings/security');
  screen('i12_dark', location: '/settings/info', secure: true);
  // The store has no news seen: at the start they are those of an update.
  screen('news_dark', location: '/', secure: true, news: testNews);
  screen('news_light', location: '/', theme: 'light', news: testNews);
  screen('news_text_200', location: '/', textScale: 2, news: testNews);
  screen(
    'i12_1_dark',
    location: '/settings/info/news',
    news: testNews,
    then: (tester) async {
      await tester.tap(find.text(newsContinueLabel));
      await tester.pumpAndSettle();
    },
  );
  screen(
    'i4_dark',
    location: '/settings/household',
    secure: true,
    households: FakeHouseholdRepository()
      ..openInvites = [
        OpenInvite(
          id: 'invite-1',
          label: 'Carla',
          expiresAt: DateTime(2031, 12, 12, 10),
          createdAt: DateTime(2031, 12, 5, 10),
        ),
      ],
  );
  screen(
    'i4_full_light',
    location: '/settings/household',
    theme: 'light',
    secure: true,
    householdSettings:
        FakeHouseholdSettingsRepository(members: exampleMembers(count: 3))
          ..openInvites = [
            for (var i = 0; i < 5; i++)
              OpenInvite(
                id: 'invite-$i',
                label: i.isEven ? null : 'Ospite $i',
                expiresAt: DateTime(2031, 12, 12, 10),
                createdAt: DateTime(2031, 12, 5, 10 + i),
              ),
          ],
  );
  screen('i4_text_200', location: '/settings/household', textScale: 2);
  screen(
    'i4_1_dark',
    location: '/settings/household/pets',
    secure: true,
    pets: _examplePets(),
  );
  screen(
    'i4_1_empty_light',
    location: '/settings/household/pets',
    theme: 'light',
  );
  screen(
    'i4_1_sheet_light',
    location: '/settings/household/pets',
    theme: 'light',
    pets: _examplePets(),
    then: (tester) async {
      await tester.tap(find.text('Fido'));
      await tester.pumpAndSettle();
    },
  );
  screen(
    'i4_1_new_dark',
    location: '/settings/household/pets',
    pets: _examplePets(),
    then: (tester) async {
      await tester.tap(find.text(addPetLabel));
      await tester.pumpAndSettle();
    },
  );
  screen('i5_dark', location: '/settings/shares', secure: true);
  screen(
    'i5_three_light',
    location: '/settings/shares',
    theme: 'light',
    secure: true,
    finance: FakeFinanceRemote(
      members: [
        member(annaId, 'Anna'),
        member(brunoId, 'Bruno'),
        member(carlaId, 'Carla'),
      ],
    ),
  );
  screen(
    'i5_sum_error',
    location: '/settings/shares',
    secure: true,
    then: (tester) async {
      await tester.enterText(find.byKey(const ValueKey('share-$annaId')), '55');
      await tester.pumpAndSettle();
    },
  );
}

/// A Labrador and a cat, invented.
FakePetsRepository _examplePets() => FakePetsRepository(
  pets: const [
    Pet(
      id: 'pet-a',
      draft: PetDraft(
        name: 'Fido',
        species: PetSpecies.dog,
        breed: PetBreed.labrador,
        coat: PetCoat.chocolate,
        withToy: true,
      ),
    ),
    Pet(
      id: 'pet-b',
      draft: PetDraft(name: 'Micia', species: PetSpecies.cat),
    ),
  ],
);
