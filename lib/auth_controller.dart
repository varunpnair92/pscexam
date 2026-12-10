import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'app_config.dart';
import 'push_notification_service.dart';
import 'ad_controller.dart';

class AuthController extends GetxController with WidgetsBindingObserver {
  static AuthController get instance => Get.find();

  final FirebaseAuth _auth = FirebaseAuth.instance;

  Rxn<User> firebaseUser = Rxn<User>();
  
  // 👤 User state
  var userId = 1.obs;
  var userName = "".obs;
  var fullName = "".obs;
  var userType = "free".obs; 
  var phone = "".obs; // 📱 ADD THIS
  var email = "".obs; // 📧 ADD THIS
  var courses = <int>[].obs; // 📚 ADD THIS
  var selectedCourseId = 0.obs; // 🎯 ADD THIS
  var selectedCourseName = "LDC".obs; // 🎯 ADD THIS
  var subscriptionPlanName = "free".obs; // 💎 ADD THIS
  var noAds = false.obs; // 🚫 Per-user admin ad override
  var sessionToken = "".obs;
  var isLoggedIn = false.obs;

  Timer? _sessionTimer;
  bool _isVerifyingSession = false;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this); // 🔥 Observer
    firebaseUser.bindStream(_auth.authStateChanges());
    loadSession();
  }

  @override
  void onClose() {
    _stopSessionMonitor();
    WidgetsBinding.instance.removeObserver(this); // 🔥 Clean up
    super.onClose();
  }

  Future<String> _getOrCreateDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var devId = prefs.getString('app_device_id') ?? "";
    if (devId.isEmpty) {
      final rnd = Random.secure();
      final parts = List<String>.generate(
        16,
        (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      devId = "${kIsWeb ? 'web' : defaultTargetPlatform.name}_$parts";
      await prefs.setString('app_device_id', devId);
    }
    return devId;
  }

  String _getDeviceName() {
    if (kIsWeb) return "Web Browser";
    return "${defaultTargetPlatform.name.toUpperCase()} Device";
  }

  void _startSessionMonitor() {
    _sessionTimer?.cancel();
    if (!isLoggedIn.value || userId.value <= 1) return;
    _sessionTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      verifyDeviceSession();
    });
  }

  void _stopSessionMonitor() {
    _sessionTimer?.cancel();
    _sessionTimer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 🔄 REFRESH ON RESUME
    if (state == AppLifecycleState.resumed) {
      _checkNotificationPermission();
      if (isLoggedIn.value) {
        loadSession();
      }
    }
  }

  Future<void> _checkNotificationPermission() async {
    // Don't check if we are already on the permission page
    if (Get.currentRoute == '/notificationPermission') return;
    
    final bool hasPermission = await PushNotificationService.hasPermission();
    if (!hasPermission) {
      Get.offAllNamed('/notificationPermission');
    }
  }

  // 💾 Load from SharedPreferences
  Future<void> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    userId.value = prefs.getInt('userid') ?? 1;
    userName.value = prefs.getString('username') ?? "";
    fullName.value = prefs.getString('fullname') ?? "";
    userType.value = prefs.getString('userType') ?? "free";
    phone.value = prefs.getString('phone') ?? ""; // 📱 ADD
    email.value = prefs.getString('email') ?? ""; // 📧 ADD
    courses.value = (prefs.getStringList('courses') ?? []).map((e) => int.parse(e)).toList(); // 📚 ADD
    selectedCourseId.value = prefs.getInt('selectedCourseId') ?? 0; // 🎯 ADD
    selectedCourseName.value = prefs.getString('selectedCourseName') ?? "LDC"; // 🎯 ADD
    subscriptionPlanName.value = prefs.getString('subscriptionPlanName') ?? "free"; // 💎 ADD
    noAds.value = prefs.getBool('no_ads') ?? false;
    sessionToken.value = prefs.getString('session_token') ?? "";
    isLoggedIn.value = prefs.getBool('isLoggedIn') ?? false;

    // 🔄 FRESH FETCH FROM SERVER (Each time app starts)
    if (isLoggedIn.value && userName.value.isNotEmpty) {
      try {
        bool stillExists = await fetchUserDetails(userName.value);
        if (!stillExists) {
          // User was deleted or not found, clear session
          await signOut();
        } else {
          await verifyDeviceSession();
          if (isLoggedIn.value) {
            _startSessionMonitor();
          }
        }
      } catch (_) {
        // Silently fail if network is down, keep existing session data
      }
    }
  }

  // 💾 Save to SharedPreferences (Legacy/Compact)
  Future<void> saveSession(int id, String user, String full, String type, {String planName = "free", bool userNoAds = false}) async {
    return saveSessionExtra(id, user, full, type, user, "", [], planName: planName, userNoAds: userNoAds);
  }

  // 🚀 Save to SharedPreferences (Enhanced)
  Future<void> saveSessionExtra(int id, String user, String full, String type, String emailVal, String phoneVal, List<int> courseList, {String planName = "free", bool userNoAds = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('userid', id);
    await prefs.setString('username', user);
    await prefs.setString('fullname', full);
    await prefs.setString('userType', type);
    await prefs.setString('email', emailVal);
    await prefs.setString('phone', phoneVal);
    await prefs.setStringList('courses', courseList.map((e) => e.toString()).toList());
    await prefs.setString('subscriptionPlanName', planName); // 💎 ADD
    await prefs.setBool('no_ads', userNoAds);
    
    // 🎯 Use existing selection or default to first
    if ((prefs.getInt('selectedCourseId') ?? 0) == 0 && courseList.isNotEmpty) {
      await prefs.setInt('selectedCourseId', courseList.first);
      selectedCourseId.value = courseList.first;
    }

    await prefs.setBool('isLoggedIn', true);
    
    userId.value = id;
    userName.value = user;
    fullName.value = full;
    userType.value = type;
    email.value = emailVal;
    phone.value = phoneVal;
    courses.value = courseList;
    subscriptionPlanName.value = planName; // 💎 ADD
    noAds.value = userNoAds;
    isLoggedIn.value = true;

    // 🔔 Trigger FCM token registration
    PushNotificationService.initialize();
  }

  // 🔥 Google Login
  Future<void> signInWithGoogle() async {
    try {
      UserCredential userCredential;

      if (kIsWeb) {
        // 🌐 Web specific: Use signInWithPopup for better reliability
        GoogleAuthProvider googleProvider = GoogleAuthProvider();
        userCredential = await _auth.signInWithPopup(googleProvider);
        Get.dialog(const Center(child: CircularProgressIndicator(color: Color(0xFF1B8A4E))), barrierDismissible: false);
      } else {
        // 📱 Mobile specific: Use google_sign_in plugin
        final GoogleSignInAccount? googleUser = await GoogleSignIn(
          clientId: '613180327334-cfu7uttjotlftkv2o206jb4j1i1o8djp.apps.googleusercontent.com',
        ).signIn();
        
        if (googleUser == null) {
          return;
        }

        Get.dialog(const Center(child: CircularProgressIndicator(color: Color(0xFF1B8A4E))), barrierDismissible: false);

        final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
        final credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );

        userCredential = await _auth.signInWithCredential(credential);
      }

      final email = userCredential.user?.email;
      final displayName = userCredential.user?.displayName;

      if (email != null) {
        bool exists = await fetchUserDetails(email);
        if (Get.isDialogOpen ?? false) Get.back();
        if (exists) {
          bool sessionOk = await establishDeviceSession(
            uid: userId.value,
            uname: userName.value.isNotEmpty ? userName.value : email,
          );
          if (sessionOk) {
            Get.offAllNamed('/home');
          }
        } else {
          // 🆕 Redirect to registration
          Get.offAllNamed('/register', arguments: {
            'email': email,
            'name': displayName ?? "",
          });
        }
      } else {
        if (Get.isDialogOpen ?? false) Get.back();
      }
    } catch (e) {
      if (Get.isDialogOpen ?? false) Get.back();
      Get.snackbar(
        "Login Error", 
        "Failed to sign in. Please check your connection.",
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  // 🌍 Fetch details from API
  Future<bool> fetchUserDetails(String email) async {
    try {
      final res = await AppHttpClient.get(Uri.parse("${AppConfig.getUserDetails}$email/"));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final String role = (data['userType'] ?? data['user_type'] ?? "trial").toString().toLowerCase().trim(); // Default to trial
        
        final profile = data['profile'] ?? {};
        final String userPhone = profile['phone_number'] ?? "";
        final List<int> userCourses = List<int>.from(profile['courses'] ?? []);

        final planDetails = data['subscription_plan_details'] ?? {};
        final String planName = (planDetails['name'] ?? "free").toString().toLowerCase().trim();
        final bool userNoAds = (data['no_ads'] == true || profile['no_ads'] == true);

        await saveSessionExtra(
          data['userid'] ?? 1,
          data['username'] ?? email,
          data['fullname'] ?? data['username'] ?? "User",
          role,
          email, // Use username as email
          userPhone,
          userCourses,
          planName: planName,
          userNoAds: userNoAds,
        );
        // 🚀 Trigger Ad Popup 1 minute after successful login
        if (Get.isRegistered<AdController>()) {
          Future.delayed(const Duration(minutes: 1), () {
            Get.find<AdController>().fetchAndShowAd(force: true);
          });
        }
        
        return true;
      } else if (res.statusCode == 404) {
        return false; // User needs registration
      } else {
        // Other errors, potential guest mode
        await saveSession(1, email, "Guest User", "free");
        return true; 
      }
    } catch (_) {
      await saveSession(1, email, "Guest User", "free");
      return true;
    }
  }

  Future<bool> establishDeviceSession({
    required int uid,
    required String uname,
  }) async {
    if (uid <= 1 || uname.trim().isEmpty) return true;
    try {
      final devId = await _getOrCreateDeviceId();
      final devName = _getDeviceName();

      Future<dynamic> postLogin(bool forceLogoutOther) async {
        final res = await AppHttpClient.postJson(
          Uri.parse(AppConfig.deviceSessionLogin),
          body: {
            'userid': uid,
            'username': uname,
            'device_id': devId,
            'device_name': devName,
            'force_logout_other': forceLogoutOther,
          },
          timeout: const Duration(seconds: 12),
        );
        return (res.statusCode, res.body);
      }

      var result = await postLogin(false);
      int status = result.$1;
      String rawBody = result.$2;

      if (status == 409) {
        final data = jsonDecode(rawBody);
        final otherName = (data['other_device_name'] ?? 'Another Device').toString();
        String whenText = '';
        final rawTime = data['other_last_login']?.toString();
        if (rawTime != null && rawTime.isNotEmpty) {
          final parsed = DateTime.tryParse(rawTime)?.toLocal();
          if (parsed != null) {
            final hh = parsed.hour.toString().padLeft(2, '0');
            final mm = parsed.minute.toString().padLeft(2, '0');
            whenText = "\nLast active: ${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')} $hh:$mm";
          }
        }

        final bool? confirmSwitch = await Get.dialog<bool>(
          AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.devices_rounded, color: Color(0xFFD97706)),
                SizedBox(width: 8),
                Expanded(child: Text("Already Logged In")),
              ],
            ),
            content: Text(
              "Your account is currently active on \"$otherName\".$whenText\n\nDo you want to logout from that device and login here?",
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            actions: [
              TextButton(
                onPressed: () => Get.back(result: false),
                child: const Text("Cancel"),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1B8A4E),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Get.back(result: true),
                child: const Text("Logout Other & Login Here"),
              ),
            ],
          ),
          barrierDismissible: false,
        );

        if (confirmSwitch != true) {
          await signOut(notifyRemote: false);
          return false;
        }

        Get.dialog(
          const Center(child: CircularProgressIndicator(color: Color(0xFF1B8A4E))),
          barrierDismissible: false,
        );
        result = await postLogin(true);
        if (Get.isDialogOpen ?? false) Get.back();
        status = result.$1;
        rawBody = result.$2;
      }

      if (status == 200) {
        final data = jsonDecode(rawBody);
        final tok = (data['session_token'] ?? '').toString();
        if (tok.isNotEmpty) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('session_token', tok);
          sessionToken.value = tok;
        }
        _startSessionMonitor();
        return true;
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  Future<void> verifyDeviceSession() async {
    if (_isVerifyingSession || !isLoggedIn.value || userId.value <= 1 || userName.value.isEmpty) {
      return;
    }
    _isVerifyingSession = true;
    try {
      final devId = await _getOrCreateDeviceId();
      final res = await AppHttpClient.postJson(
        Uri.parse(AppConfig.deviceSessionVerify),
        body: {
          'userid': userId.value,
          'username': userName.value,
          'device_id': devId,
          'device_name': _getDeviceName(),
          'session_token': sessionToken.value,
        },
        timeout: const Duration(seconds: 8),
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final refreshedToken = (data['session_token'] ?? '').toString();
        if (refreshedToken.isNotEmpty && refreshedToken != sessionToken.value) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('session_token', refreshedToken);
          sessionToken.value = refreshedToken;
        }
      } else if (res.statusCode == 401) {
        await signOut(notifyRemote: false);
        Get.snackbar(
          "Logged Out",
          "You were logged out because your account logged in on another device.",
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: const Color(0xFFB91C1C),
          colorText: Colors.white,
          duration: const Duration(seconds: 5),
        );
      }
    } catch (_) {
      // Offline / transient network error: keep local session intact
    } finally {
      _isVerifyingSession = false;
    }
  }

  // 🔥 Logout
  Future<void> signOut({bool notifyRemote = true}) async {
    _stopSessionMonitor();
    if (notifyRemote && userId.value > 1 && userName.value.isNotEmpty) {
      try {
        final devId = await _getOrCreateDeviceId();
        await AppHttpClient.postJson(
          Uri.parse(AppConfig.deviceSessionLogout),
          body: {
            'userid': userId.value,
            'username': userName.value,
            'device_id': devId,
          },
          timeout: const Duration(seconds: 4),
        );
      } catch (_) {}
    }

    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
    try {
      await _auth.signOut();
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    final savedDeviceId = prefs.getString('app_device_id');
    await prefs.clear();
    if (savedDeviceId != null && savedDeviceId.isNotEmpty) {
      await prefs.setString('app_device_id', savedDeviceId);
    }

    isLoggedIn.value = false;
    sessionToken.value = "";
    userId.value = 1;
    userName.value = "";
    fullName.value = "";
    userType.value = "free";
    selectedCourseId.value = 0;
    selectedCourseName.value = "LDC";
    subscriptionPlanName.value = "free";
    noAds.value = false;

    Get.offAllNamed('/login');
  }

  // 🎯 UPDATE SELECTED COURSE
  Future<void> updateSelectedCourse(int id, String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('selectedCourseId', id);
    await prefs.setString('selectedCourseName', name);
    
    selectedCourseId.value = id;
    selectedCourseName.value = name;
  }

  // 🌟 CENTRALIZED ACCESS CHECK
  bool canAccess(dynamic item) {
    if (item == null) return true;

    // 1. Determine User Plan (Tiered System)
    final String userPlan = subscriptionPlanName.value.toLowerCase().trim();
    if (userPlan.isEmpty) return false; // Lock everything if no plan

    // 2. Determine Item Access Type and Plans
    String itemType = "free";
    bool isExplicitlyLocked = false;
    List<dynamic> itemPlans = [];

    if (item is Map) {
      final dynamic rawType = item['access_type'] ??
          item['accessType'] ??
          item['access_level'] ??
          item['accessLevel'] ??
          item['access'];

      itemType = (rawType ?? "free").toString().toLowerCase().trim();
      isExplicitlyLocked = (item['locked'] == true ||
          item['locked'] == "true" ||
          item['locked'] == 1);
      
      itemPlans = item['plans'] ?? [];
    } else {
      try {
        itemType = (item.accessType).toString().toLowerCase().trim();
        isExplicitlyLocked = (item.locked == true);
        // Attempt to get plans from custom objects if available
        itemPlans = (item as dynamic).plans ?? [];
      } catch (_) {
        itemType = "free";
      }
    }

    // 🔒 HIGH PRIORITY: Explicitly locked
    if (isExplicitlyLocked) return false;

    // 🔒 HIGH PRIORITY: Explicitly locked
    if (isExplicitlyLocked) return false;

    // 💎 TIERED ACCESS LOGIC (Multiple Plans Support)
    // 1. If the node has specific plans assigned, we must match one of them
    if (itemPlans.isNotEmpty) {
      return itemPlans.any((p) {
        final String pName = (p is Map ? p['name'] : p.toString()).toLowerCase().trim();
        // Access granted if:
        // - User's plan matches this plan (e.g. user is 'silver' and node has 'silver')
        // - OR this is a 'free' plan node (accessible to all)
        return pName == userPlan || pName == "free";
      });
    }

    // 2. NEW RULE: If NO plans are specified in the node, show it to ALL users
    return true;
  }

  // 📢 CENTRALIZED AD VISIBILITY CHECK
  // Strict override: if admin marked this user with no_ads=true, never show ANY ad.
  bool canShowAdsForNode(dynamic item) {
    if (noAds.value) return false;
    if (item == null) return false;

    bool? serverShouldShow;
    bool adEnabled = false;
    bool adForNoPlan = true;
    List<dynamic> adPlans = [];

    if (item is Map) {
      if (item.containsKey('should_show_ad') && item['should_show_ad'] != null) {
        serverShouldShow = (item['should_show_ad'] == true ||
            item['should_show_ad'] == 1 ||
            item['should_show_ad'] == 'true');
      }
      adEnabled = (item['ad_enabled'] == true ||
          item['ad_enabled'] == 1 ||
          item['ad_enabled'] == 'true');
      if (item.containsKey('ad_for_no_plan') && item['ad_for_no_plan'] != null) {
        adForNoPlan = (item['ad_for_no_plan'] == true ||
            item['ad_for_no_plan'] == 1 ||
            item['ad_for_no_plan'] == 'true');
      }
      adPlans = (item['ad_plans'] as List?) ?? [];
    } else {
      try {
        serverShouldShow = (item as dynamic).shouldShowAd as bool?;
      } catch (_) {}
      try {
        adEnabled = ((item as dynamic).adEnabled == true);
      } catch (_) {}
      try {
        adForNoPlan = ((item as dynamic).adForNoPlan != false);
      } catch (_) {}
      try {
        adPlans = ((item as dynamic).adPlans as List?) ?? [];
      } catch (_) {}
    }

    if (serverShouldShow != null) {
      return serverShouldShow;
    }
    if (!adEnabled) return false;

    final String userPlan = subscriptionPlanName.value.toLowerCase().trim();
    if (adPlans.isNotEmpty) {
      return adPlans.any((p) {
        final String pName = (p is Map ? (p['name'] ?? '') : p.toString()).toLowerCase().trim();
        return pName.isNotEmpty && pName == userPlan;
      });
    }
    return adForNoPlan;
  }

  String resolveNodeAdFormat(dynamic item) {
    if (item == null) return 'banner';
    if (item is Map) {
      final fmt = (item['ad_format'] ?? 'banner').toString().toLowerCase().trim();
      return fmt.isEmpty ? 'banner' : fmt;
    }
    try {
      final fmt = ((item as dynamic).adFormat ?? 'banner').toString().toLowerCase().trim();
      return fmt.isEmpty ? 'banner' : fmt;
    } catch (_) {
      return 'banner';
    }
  }

  // 🔔 STANDARD PREMIUM ALERT
  void showPremiumAlert() {
    Get.snackbar(
      "Premium Required",
      "Only premium customers can access this content",
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.white,
      colorText: Colors.black,
      duration: const Duration(seconds: 3),
      icon: const Icon(
        Icons.workspace_premium_rounded,
        color: Colors.amber,
        size: 30,
      ),
      boxShadows: [
        BoxShadow(
          color: Colors.black.withOpacity(0.1),
          blurRadius: 10,
          spreadRadius: 2,
        )
      ],
    );
  }
}