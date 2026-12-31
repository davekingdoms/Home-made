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
    await PetSprite.labradorYellowAsleep.load();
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

  test('each image has room for its frames', () async {
    for (final sprite in PetSprite.values) {
      final image = await sprite.load();
      final first = sprite.frameRect(image, 0);
      final last = sprite.frameRect(image, sprite.frameCount - 1);
      expect(first.height, sprite.sleeps ? 60 : 120, reason: '$sprite');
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

  test('at night it sleeps under any weather, in the other hours it walks '
      'with a clear or cloudy sky or in the fog', () {
    const dog = PetSprite.labradorBlackToy;
    for (final time in CasaTime.values) {
      for (final weather in CasaWeather.values) {
        final wet = weather == CasaWeather.rain || weather == CasaWeather.snow;
        expect(
          HubHouse.poseOf(dog, time, weather),
          time == CasaTime.night
              ? PetSprite.labradorBlackAsleep
              : wet
              ? isNull
              : dog,
          reason: '$time $weather',
        );
        expect(HubHouse.poseOf(null, time, weather), isNull);
      }
    }
  });

  test('asleep it keeps its coat', () {
    for (final sprite in PetSprite.values) {
      expect(sprite.asleep.sleeps, isTrue, reason: '$sprite');
      expect(sprite.asleep.asleep, sprite.asleep);
    }
    expect(PetSprite.labradorYellow.asleep, PetSprite.labradorYellowAsleep);
    expect(PetSprite.labradorYellowToy.asleep, PetSprite.labradorYellowAsleep);
    expect(
      PetSprite.labradorChocolateToy.asleep,
      PetSprite.labradorChocolateAsleep,
    );
  });

  test('it sleeps on the floor of the studio, inside the room', () {
    final room = HubRoom.studio.bounds;
    const sprite = PetSprite.labradorYellowAsleep;
    final width = sprite.height * sprite.aspectOf(sprite.image!);
    final place = HubHouseModel.asleepDogPlace;
    expect(place.dx, greaterThan(room.left));
    expect(place.dx + width, lessThan(room.right));
    expect(place.dy, lessThanOrEqualTo(room.bottom));
    expect(HubHouseModel.asleepDogLayer, lessThan(HubHouseModel.dogLayer));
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

  testWidgets('at night it sleeps and breathes, also in the rain', (
    tester,
  ) async {
    const asleep = PetSprite.labradorYellowAsleep;
    for (final weather in const [CasaWeather.clear, CasaWeather.rain]) {
      await _pump(
        tester,
        HubHouse(weather: weather, dog: PetSprite.labradorYellow),
      );
      await _walk(tester, const Duration(seconds: 1));
      expect(
        _step(tester),
        const HubDogStep.asleep(sprite: asleep, frame: 24),
        reason: '$weather',
      );
      // After a breath it starts again, and never leaves.
      await _walk(tester, const Duration(minutes: 1));
      final later = _step(tester)!;
      expect(later.sprite, asleep);
      expect(later.frame, lessThan(asleep.frameCount));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('at dawn it gets up and walks', (tester) async {
    await _pump(tester, const HubHouse(dog: PetSprite.labradorYellow));
    await _walk(tester, const Duration(seconds: 1));
    expect(_step(tester)!.sprite.sleeps, isTrue);

    await _pump(
      tester,
      const HubHouse(time: CasaTime.dawn, dog: PetSprite.labradorYellow),
    );
    await _walk(tester, const Duration(seconds: 1));
    final step = _step(tester)!;
    expect(step.sprite, PetSprite.labradorYellow);
    expect(step.position, greaterThan(0));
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
