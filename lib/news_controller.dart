import 'dart:convert';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'news_model.dart';

class NewsController extends GetxController {
  var newsList = <NewsItem>[].obs;
  var isLoading = false.obs;

  // Source & Day filters
  var selectedSource = 'all'.obs; // 'all' | 'flash' | 'api'
  var selectedDay = 'all'.obs; // 'all' | 'YYYY-MM-DD'
  String lastFetchedUrl = '';

  List<NewsItem> get sourceFilteredNews {
    final src = selectedSource.value;
    if (src == 'flash') {
      return newsList.where((n) => !n.isApi).toList();
    }
    if (src == 'api') {
      return newsList.where((n) => n.isApi).toList();
    }
    return newsList.toList();
  }

  List<String> get availableDays {
    final days = sourceFilteredNews.map((n) => n.day).where((d) => d.isNotEmpty).toSet().toList();
    days.sort((a, b) => b.compareTo(a));
    return days;
  }

  List<NewsItem> get filteredNews {
    final base = sourceFilteredNews;
    final day = selectedDay.value;
    if (day == 'all' || day.isEmpty) return base;
    return base.where((n) => n.day == day).toList();
  }

  void setSourceFilter(String source) {
    selectedSource.value = source;
    if (selectedDay.value != 'all' && !availableDays.contains(selectedDay.value)) {
      selectedDay.value = 'all';
    }
  }

  void setDayFilter(String day) {
    selectedDay.value = day;
  }

  Future<void> fetchNews(String url, {bool forceRefresh = false}) async {
    if (url.isEmpty) return;
    lastFetchedUrl = url;

    isLoading.value = true;
    try {
      final response = await AppHttpClient.get(
        Uri.parse(url),
        ttl: forceRefresh ? Duration.zero : const Duration(minutes: 5),
      );
      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));
        newsList.value = data.map((json) => NewsItem.fromJson(Map<String, dynamic>.from(json as Map))).toList();
      }
    } catch (_) {
      // silently fail
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> refreshNews() async {
    final target = lastFetchedUrl.isNotEmpty ? lastFetchedUrl : '${AppConfig.baseUrl}active-news/';
    await fetchNews(target, forceRefresh: true);
  }
}
