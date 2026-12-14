import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

bool get _isMobileAdPlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

Future<void> initPlatformMobileAds() async {
  if (!_isMobileAdPlatform) return;
  try {
    await MobileAds.instance.initialize();
  } catch (_) {}
}

Widget buildPlatformBannerAdWidget({
  required String adUnitId,
  VoidCallback? onLoaded,
  VoidCallback? onFailed,
}) {
  if (!_isMobileAdPlatform || adUnitId.trim().isEmpty) {
    return const SizedBox.shrink();
  }
  return _MobileBannerAdView(
    adUnitId: adUnitId.trim(),
    onLoaded: onLoaded,
    onFailed: onFailed,
  );
}

Future<void> loadAndShowPlatformInterstitialAd({
  required String adUnitId,
}) async {
  if (!_isMobileAdPlatform || adUnitId.trim().isEmpty) return;
  try {
    await InterstitialAd.load(
      adUnitId: adUnitId.trim(),
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (InterstitialAd ad) {
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) => ad.dispose(),
            onAdFailedToShowFullScreenContent: (ad, _) => ad.dispose(),
          );
          ad.show();
        },
        onAdFailedToLoad: (_) {},
      ),
    );
  } catch (_) {}
}

/// Loads a Google AdMob Interstitial ad, displays it full-screen, and
/// resolves once the user closes it (or falls back cleanly on no-fill/timeout).
Future<bool> loadAndShowAdToUnlock({
  required String adUnitId,
}) async {
  if (!_isMobileAdPlatform || adUnitId.trim().isEmpty) return true;
  final completer = Completer<bool>();
  try {
    await InterstitialAd.load(
      adUnitId: adUnitId.trim(),
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (InterstitialAd ad) {
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) {
              ad.dispose();
              if (!completer.isCompleted) completer.complete(true);
            },
            onAdFailedToShowFullScreenContent: (ad, _) {
              ad.dispose();
              if (!completer.isCompleted) completer.complete(true);
            },
          );
          ad.show();
        },
        onAdFailedToLoad: (_) {
          if (!completer.isCompleted) completer.complete(true);
        },
      ),
    );
    return await completer.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => true,
    );
  } catch (_) {
    return true;
  }
}

class _MobileBannerAdView extends StatefulWidget {
  final String adUnitId;
  final VoidCallback? onLoaded;
  final VoidCallback? onFailed;

  const _MobileBannerAdView({
    required this.adUnitId,
    this.onLoaded,
    this.onFailed,
  });

  @override
  State<_MobileBannerAdView> createState() => _MobileBannerAdViewState();
}

class _MobileBannerAdViewState extends State<_MobileBannerAdView> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadBanner();
  }

  @override
  void didUpdateWidget(covariant _MobileBannerAdView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.adUnitId != widget.adUnitId) {
      _disposeBanner();
      _loadBanner();
    }
  }

  void _disposeBanner() {
    _isLoaded = false;
    _bannerAd?.dispose();
    _bannerAd = null;
  }

  void _loadBanner() {
    if (widget.adUnitId.isEmpty) return;
    final ad = BannerAd(
      adUnitId: widget.adUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (loadedAd) {
          if (!mounted) {
            loadedAd.dispose();
            return;
          }
          setState(() => _isLoaded = true);
          widget.onLoaded?.call();
        },
        onAdFailedToLoad: (failedAd, _) {
          failedAd.dispose();
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _isLoaded = false;
            });
          }
          widget.onFailed?.call();
        },
      ),
    );
    _bannerAd = ad;
    ad.load();
  }

  @override
  void dispose() {
    _disposeBanner();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _bannerAd;
    if (!_isLoaded || ad == null) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: 4),
      color: const Color(0xFFF8FAFC),
      child: SizedBox(
        width: ad.size.width.toDouble(),
        height: ad.size.height.toDouble(),
        child: AdWidget(ad: ad),
      ),
    );
  }
}
