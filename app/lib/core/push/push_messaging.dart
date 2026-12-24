import 'dart:async';
import 'dart:developer' as developer;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'push_messaging.g.dart';

/// Whether Android lets the app show notifications.
enum PushPermission {
  allowed,

  /// Not now, but Android can still ask the user.
  denied,

  /// Only the settings of Android can change it.
  blocked,
}

/// The push notifications of the system (`docs/spec/notifiche.md`).
///
/// Nothing here throws, and the logs carry only the step and the code:
/// never the address nor a text.
abstract interface class PushMessaging {
  /// Starts the service, once. False in a build without the Firebase
  /// configuration: there are no notifications then, and nothing else may
  /// be called.
  Future<bool> start();

  Future<PushPermission> permission();

  /// Asks for the permission; Android shows its dialog only the first
  /// times.
  Future<PushPermission> askPermission();

  /// Registers this installation: its address comes from [addresses].
  Future<void> register();

  /// The address the notifications of this installation are sent to (the
  /// Firebase Installation ID), at every registration, also the same again.
  Stream<String> get addresses;

  /// Ends the registration: nothing arrives anymore, until the next one.
  /// False when it could not, as without network.
  Future<bool> unregister();

  /// The link of the notification that opened the app from closed, if any.
  Future<String?> initialLink();

  /// The links of the notifications tapped while the app was open or in the
  /// background.
  Stream<String> get openedLinks;

  /// A notification that came with the app in view: Android does not show
  /// it.
  Stream<void> get received;
}

/// [PushMessaging] with Firebase Cloud Messaging. The Firebase project comes
/// from the resources of the build (`build.gradle.kts`).
class FirebasePushMessaging implements PushMessaging {
  new();

  Future<bool>? _started;

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  @override
  Future<bool> start() => _started ??= _start();

  Future<bool> _start() async =>
      await _try('start', () async {
        await Firebase.initializeApp();
        return true;
      }) ??
      false;

  @override
  Future<PushPermission> permission() async =>
      _permissionOf(await _try('settings', _messaging.getNotificationSettings));

  @override
  Future<PushPermission> askPermission() async =>
      _permissionOf(await _try('permission', _messaging.requestPermission));

  static PushPermission _permissionOf(NotificationSettings? settings) =>
      switch (settings?.authorizationStatus) {
        AuthorizationStatus.authorized => PushPermission.allowed,
        AuthorizationStatus.deniedPermanently => PushPermission.blocked,
        _ => PushPermission.denied,
      };

  @override
  Future<void> register() => _try('register', _messaging.register);

  @override
  Stream<String> get addresses => _messaging.onRegistered;

  @override
  Future<bool> unregister() async =>
      await _try('unregister', () async {
        await _messaging.unregister();
        return true;
      }) ??
      false;

  @override
  Future<String?> initialLink() async =>
      _linkOf(await _try('initial', _messaging.getInitialMessage));

  @override
  Stream<String> get openedLinks => FirebaseMessaging.onMessageOpenedApp
      .map(_linkOf)
      .where((link) => link != null)
      .cast<String>();

  @override
  Stream<void> get received => FirebaseMessaging.onMessage;

  static String? _linkOf(RemoteMessage? message) =>
      switch (message?.data['link']) {
        final String link => link,
        _ => null,
      };

  static Future<T?> _try<T>(String step, Future<T?> Function() call) async {
    try {
      return await call();
    } on FirebaseException catch (error) {
      _log(step, error.code);
    } on PlatformException catch (error) {
      _log(step, error.code);
    } on MissingPluginException {
      _log(step, 'missing');
    }
    return null;
  }

  static void _log(String step, String code) =>
      developer.log('$step failed: $code', name: 'push');
}

/// The push notifications of the app. Tests override it with a fake.
@Riverpod(keepAlive: true)
PushMessaging pushMessaging(Ref ref) => FirebasePushMessaging();
