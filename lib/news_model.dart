class NewsItem {
  final int id;
  final String title;
  final String content;
  final bool active;
  final DateTime date;
  final bool isApi;
  final String source;
  final String link;
  final String day;

  NewsItem({
    required this.id,
    required this.title,
    required this.content,
    required this.active,
    required this.date,
    this.isApi = false,
    this.source = 'Flash News',
    this.link = '',
    String? day,
  }) : day = (day != null && day.isNotEmpty) ? day : _formatDay(date);

  static String _formatDay(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  factory NewsItem.fromJson(Map<String, dynamic> json) {
    final parsedDate = DateTime.tryParse((json['date'] ?? '').toString()) ?? DateTime.now();
    final bool isApiFlag = json['is_api'] == true || json['isApi'] == true;
    final rawDay = (json['day'] ?? '').toString().trim();
    return NewsItem(
      id: json['id'] is int ? json['id'] as int : int.tryParse((json['id'] ?? '0').toString()) ?? 0,
      title: (json['title'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      active: json['active'] == true || json['active'] == null,
      date: parsedDate,
      isApi: isApiFlag,
      source: (json['source'] ?? (isApiFlag ? 'API News' : 'Flash News')).toString(),
      link: (json['link'] ?? '').toString(),
      day: rawDay.isNotEmpty ? rawDay : _formatDay(parsedDate),
    );
  }
}
