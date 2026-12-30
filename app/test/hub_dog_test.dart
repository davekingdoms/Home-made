import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/hub_house_model.dart';
import 'package:homemade/design/hub_house_scene.dart';
import 'package:homemade/design/pet_sprite.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/hub/hub_dog.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/theme/app_theme.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/design_harness.dart';
import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';

const _phone = Size(358, 406);

const _dog = HubHouse(time: CasaTime.day, dog: PetSprite.labradorYellow);

Pet _pet(
  String id,
  PetSpecies species, [
  PetBreed? breed,
  PetCoat? coat,
  bool withToy = false,
]) => Pet(
  id: id,
  draft: PetDraft(
    name: 'Fido',
    species: species,
    breed: breed,
    coat: coat,
    withToy: withToy,
  ),
);

Widget _app(HubHouse house, {bool ticking = true}) => MaterialApp(
  theme: buildAppTheme(AppPalette.teal, Brightness.dark),
  home: TickerMode(
    enabled: ticking,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(size: _phone, child: house),
    ),
  ),
);

Future<void> _pump(WidgetTester tester, HubHouse house) async {
  await tester.binding.setSurfaceSize(const Size(800, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(_app(house));
  await tester.pump();
}

/// Lets [time] go by in frames of 50 ms, as on a phone.
Future<void> _walk(WidgetTester tester, Duration time) async {
  const frame = Duration(milliseconds: 50);
  for (var gone = Duration.zero; gone < time; gone += frame) {
    await tester.pump(frame);
  }
}

HubHousePainter _painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is CustomPaint && widget.painter is HubHousePainter,
              ),
            )
            .painter!
        as HubHousePainter;

HubDogStep? _step(WidgetTester tester) => _painter(tester).dog?.value;

/// The part of its way that [dog] walks in a second.
double _perSecond(PetSprite dog) {
  final scene = HubHouseScene.of(_phone);
  return scene.dogSpeed(dog) / scene.dogWalk(dog, dog.image!);
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    // The image is decoded outside the fake time of the tests.
    await PetSprite.labradorYellow.load();
  });

  test('each coat of the Labrador has its walk, the others none', () {
    expect(
      petSpriteOf(_pet('1', PetSpecies.dog, PetBreed.labrador, PetCoat.yellow)),
      PetSprite.labradorYellow,
    );
    expect(
      petSpriteOf(_pet('1', PetSpecies.dog, PetBreed.labrador, PetCoat.black)),
      PetSprite.labradorBlack,
    );
    expect(
      petSpriteOf(
        _pet('1', PetSpecies.dog, PetBreed.labrador, PetCoat.chocolate),
      ),
      PetSprite.labradorChocolate,
    );
    for (final (coat, sprite) in const [
      (PetCoat.yellow, PetSprite.labradorYellowToy),
      (PetCoat.black, PetSprite.labradorBlackToy),
      (PetCoat.chocolate, PetSprite.labradorChocolateToy),
    ]) {
      expect(
        petSpriteOf(_pet('1', PetSpecies.dog, PetBreed.labrador, coat, true)),
        sprite,
      );
    }
    expect(petSpriteOf(_pet('1', PetSpecies.dog, PetBreed.other)), isNull);
    expect(petSpriteOf(_pet('1', PetSpecies.cat)), isNull);
    expect(petSpriteOf(_pet('1', PetSpecies.other)), isNull);
  });

  test('each image has room for its frames, 120 px tall', () async {
    for (final sprite in PetSprite.values) {
      final image = await sprite.load();
      final first = sprite.frameRect(image, 0);
      final last = sprite.frameRect(image, sprite.frameCount - 1);
      expect(first.height, 120, reason: '$sprite');
      expect(first.width, first.width.roundToDouble(), reason: '$sprite');
      expect(last.bottom, image.height, reason: '$sprite');
      expect(sprite.frameRect(image, sprite.frameCount), first);
    }
  });

  test('the dog of the hub is the one of the household with a walk', () async {
    Future<PetSprite?> dogOf(List<Pet> pets) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          petsRepositoryProvider.overrideWithValue(
            FakePetsRepository(pets: pets),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(petsProvider.future);
      final dog = container.read(hubDogProvider);
      return dog;
    }

    expect(
      await dogOf([
        _pet('1', PetSpecies.cat),
        _pet('2', PetSpecies.dog, PetBreed.labrador, PetCoat.yellow),
      ]),
      PetSprite.labradorYellow,
    );
    expect(
      await dogOf([
        _pet('1', PetSpecies.dog, PetBreed.labrador, PetCoat.black),
      ]),
      PetSprite.labradorBlack,
    );
    expect(await dogOf([_pet('1', PetSpecies.dog, PetBreed.other)]), isNull);
    expect(await dogOf([]), isNull);
  });

  test('it walks at every hour, with a clear or cloudy sky or in the fog', () {
    for (final time in CasaTime.values) {
      for (final weather in CasaWeather.values) {
        expect(
          HubHouse.showsDog(time, weather),
          weather != CasaWeather.rain && weather != CasaWeather.snow,
          reason: '$time $weather',
        );
      }
    }
  });

  test('it walks in front of the house and behind the kennel', () {
    expect(HubHouseModel.dogLayer, greaterThan(0));
    expect(HubHouseModel.dogLayer, lessThan(HubHouseModel.shapes.length));
    expect(HubHouseModel.dogDepth, greaterThan(HubHouseModel.depth));
  });

  testWidgets('it crosses the card, waits off it and comes back mirrored', (
    tester,
  ) async {
    await _pump(tester, _dog);
    final perSecond = _perSecond(PetSprite.labradorYellow);

    await _walk(tester, const Duration(seconds: 1));
    final first = _step(tester)!;
    expect(first.leftToRight, isTrue);
    expect(first.position, closeTo(perSecond, 1e-9));
    expect(first.frame, PetSprite.framesPerSecond);

    // Out of the card on the right: no ticker during the pause.
    final crossing = Duration(milliseconds: (1000 / perSecond).ceil());
    await _walk(tester, crossing);
    expect(_step(tester), isNull);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(seconds: 19));
    expect(_step(tester), isNull);

    // Back within 40 seconds, from the right.
    await tester.pump(const Duration(seconds: 21));
    await _walk(tester, const Duration(seconds: 1));
    final back = _step(tester)!;
    expect(back.leftToRight, isFalse);
    expect(back.position, closeTo(perSecond, 1e-9));
  });

  testWidgets('covered by another screen it stops, and then goes on from '
      'where it was', (tester) async {
    await _pump(tester, _dog);
    final perSecond = _perSecond(PetSprite.labradorYellow);
    await _walk(tester, const Duration(seconds: 1));

    await tester.pumpWidget(_app(_dog, ticking: false));
    await tester.pump(const Duration(minutes: 1));
    expect(_step(tester)!.position, closeTo(perSecond, 1e-9));

    await tester.pumpWidget(_app(_dog));
    await _walk(tester, const Duration(seconds: 1));
    // The first frame after the gap does not move it.
    expect(_step(tester)!.position, closeTo(2 * perSecond, perSecond / 8));
  });

  testWidgets('no dog in the rain or in the snow', (tester) async {
    for (final weather in const [CasaWeather.rain, CasaWeather.snow]) {
      await _pump(
        tester,
        HubHouse(
          time: CasaTime.day,
          weather: weather,
          dog: PetSprite.labradorYellow,
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(_painter(tester).dog, isNull, reason: '$weather');
    }
  });

  testWidgets('at night it walks too, also in the fog', (tester) async {
    for (final weather in const [CasaWeather.clear, CasaWeather.fog]) {
      await _pump(
        tester,
        HubHouse(weather: weather, dog: PetSprite.labradorYellow),
      );
      await _walk(tester, const Duration(seconds: 1));
      expect(_step(tester), isNotNull, reason: '$weather');
    }
  });

  testWidgets('it goes away with the dog of the household', (tester) async {
    await _pump(tester, _dog);
    await tester.pump(const Duration(seconds: 1));
    expect(_step(tester), isNotNull);

    await _pump(tester, const HubHouse(time: CasaTime.day));
    expect(_painter(tester).dog, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('the catalog can show it still', (tester) async {
    await _pump(
      tester,
      const HubHouse(
        time: CasaTime.day,
        dog: PetSprite.labradorYellow,
        stillDog: 0.5,
      ),
    );
    final step = _step(tester)!;
    expect(step.position, 0.5);
    expect(step.frame, 0);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
