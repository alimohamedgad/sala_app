// Firebase project "DD Perfumes Store" (dd-perfumes-store) — push notifications only.
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (Platform.isIOS) return ios;
    if (Platform.isAndroid) return android;
    throw UnsupportedError(
      'DefaultFirebaseOptions are only configured for Android and iOS.',
    );
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCzElyl1omszTKUjbt_Xe0mlPGXDFK2Qbc',
    appId: '1:357110925091:android:ac0608d8e5a878744eae96',
    messagingSenderId: '357110925091',
    projectId: 'dd-perfumes-store',
    storageBucket: 'dd-perfumes-store.firebasestorage.app',
  );

  // iPhone app com.ddperfume.store.app (App Store id6836605486)
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDc0jVbXW6lHp_NiDyli0mDFX8wDE2z60Y',
    appId: '1:357110925091:ios:7b46140954a18b864eae96',
    messagingSenderId: '357110925091',
    projectId: 'dd-perfumes-store',
    storageBucket: 'dd-perfumes-store.firebasestorage.app',
    iosBundleId: 'com.ddperfume.store.app',
  );
}
