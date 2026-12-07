import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'app_theme.dart';
import 'auth_controller.dart';

/// Stores downloaded syllabus book + topic JSON packs in SharedPreferences
/// so students can open saved books and lessons completely offline.
class SyllabusOfflineStore {
  SyllabusOfflineStore._();

  static const String _indexKey = 'syllabus_offline_pack_index_v1';
  static String _packKey(int rootId) => 'syllabus_offline_pack_data_$rootId';

  static Future<void> savePack(int rootId, Map<String, dynamic> pack) async {
    if (rootId <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_packKey(rootId), jsonEncode(pack));

    final List<Map<String, dynamic>> idx = await listSavedPacks();
    idx.removeWhere((e) => (int.tryParse((e['root_id'] ?? 0).toString()) ?? 0) == rootId);
    idx.insert(0, {
      'root_id': rootId,
      'root_keyword': (pack['root_keyword'] ?? '').toString(),
      'topics_count': pack['topics_count'] ?? 0,
      'downloaded_at': (pack['downloaded_at'] ?? DateTime.now().toIso8601String()).toString(),
    });
    await prefs.setString(_indexKey, jsonEncode(idx));
  }

  static Future<bool> hasPack(int rootId) async {
    if (rootId <= 0) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(_packKey(rootId));
  }

  static Future<Map<String, dynamic>?> _loadRawPack(int rootId) async {
    if (rootId <= 0) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_packKey(rootId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> getBook(int rootId) async {
    final pack = await _loadRawPack(rootId);
    final book = pack?['book'];
    return book is Map ? Map<String, dynamic>.from(book) : null;
  }

  static Future<Map<String, dynamic>?> getBookByKeyword(String keyword) async {
    final clean = keyword.trim().toLowerCase();
    if (clean.isEmpty) return null;
    final packs = await listSavedPacks();
    for (final p in packs) {
      if ((p['root_keyword'] ?? '').toString().trim().toLowerCase() == clean) {
        final rid = int.tryParse((p['root_id'] ?? 0).toString()) ?? 0;
        return getBook(rid);
      }
    }
    return null;
  }

  static Future<Map<String, dynamic>?> getTopic(int rootId, int topicId) async {
    final pack = await _loadRawPack(rootId);
    final topics = pack?['topics'];
    if (topics is Map && topics['$topicId'] is Map) {
      return Map<String, dynamic>.from(topics['$topicId']);
    }
    return null;
  }

  static Future<List<Map<String, dynamic>>> listSavedPacks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_indexKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<void> removePack(int rootId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_packKey(rootId));
    final idx = await listSavedPacks();
    idx.removeWhere((e) => (int.tryParse((e['root_id'] ?? 0).toString()) ?? 0) == rootId);
    await prefs.setString(_indexKey, jsonEncode(idx));
  }
}

/// Non-blocking study streak & XP tracker.
class StudyStreakHelper {
  StudyStreakHelper._();

  static Future<void> recordActivity(
    String action, {
    int points = 10,
    String course = '',
  }) async {
    try {
      if (!Get.isRegistered<AuthController>()) return;
      final auth = AuthController.instance;
      final uid = auth.userId.value;
      if (uid <= 0) return;

      final resolvedCourse = course.trim().isNotEmpty
          ? course.trim()
          : auth.selectedCourseName.value.trim();

      await AppHttpClient.postJson(
        Uri.parse(AppConfig.studyStreak),
        body: {
          'userid': uid,
          'action': action,
          'points': points,
          'course': resolvedCourse,
        },
        timeout: const Duration(seconds: 6),
      );
    } catch (_) {
      // Streak sync is best-effort and never blocks study UX
    }
  }
}

/// Reusable bottom sheet letting students report a question or note correction.
class ContentReportSheet {
  ContentReportSheet._();

  static const List<String> _reasons = [
    'Wrong Answer / Key',
    'Typo / Spelling Error',
    'Outdated Information',
    'Wrong Topic Mapping',
    'Other',
  ];

  static void show(
    BuildContext context, {
    required String targetType,
    required int targetId,
    String topicName = '',
    String rootKeyword = '',
  }) {
    String selectedReason = _reasons.first;
    final TextEditingController noteCtrl = TextEditingController();
    bool submitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                16,
                18,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.flag_rounded, color: Color(0xFFDC2626), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Report Issue (${targetType == 'question' ? 'Question' : 'Study Note'})',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textDark,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  if (topicName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        topicName,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textMid,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _reasons.map((r) {
                      final active = selectedReason == r;
                      return ChoiceChip(
                        selected: active,
                        label: Text(r),
                        onSelected: (_) => setModalState(() => selectedReason = r),
                        selectedColor: const Color(0xFFFEE2E2),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: active ? const Color(0xFF991B1B) : AppTheme.textMid,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'Describe the correction (optional)...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.all(12),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: submitting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded, size: 17),
                      label: Text(submitting ? 'Submitting...' : 'Submit Report'),
                      onPressed: submitting
                          ? null
                          : () async {
                              setModalState(() => submitting = true);
                              try {
                                final uid = Get.isRegistered<AuthController>()
                                    ? AuthController.instance.userId.value
                                    : 0;
                                final res = await AppHttpClient.postJson(
                                  Uri.parse(AppConfig.reportIssue),
                                  body: {
                                    'userid': uid,
                                    'target_type': targetType,
                                    'target_id': targetId,
                                    'topic_name': topicName,
                                    'root_keyword': rootKeyword,
                                    'reason': selectedReason,
                                    'comment': noteCtrl.text.trim(),
                                  },
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (res.statusCode == 200) {
                                  Get.snackbar(
                                    'Reported',
                                    'Thank you! Our team will review this correction.',
                                    snackPosition: SnackPosition.BOTTOM,
                                  );
                                }
                              } catch (_) {
                                if (ctx.mounted) {
                                  setModalState(() => submitting = false);
                                }
                              }
                            },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
