import 'package:flutter/widgets.dart';

/// Web/desktop stub for Google Mobile Ads (AdMob is Android/iOS only).
Future<void> initPlatformMobileAds() async {}

Widget buildPlatformBannerAdWidget({
  required String adUnitId,
  VoidCallback? onLoaded,
  VoidCallback? onFailed,
}) {
  return const SizedBox.shrink();
}

Future<void> loadAndShowPlatformInterstitialAd({
  required String adUnitId,
}) async {}

Future<bool> loadAndShowAdToUnlock({
  required String adUnitId,
}) async => true;
