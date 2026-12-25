import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/media_item.dart';

/// Finds AI-generated dramas on YouTube, which is where they are published. No key needed.
class YouTubeService {
  static const String _endpoint =
      'https://www.youtube.com/youtubei/v1/search?prettyPrint=false';
  static const String _uploadedThisMonth = 'EgIIBA%3D%3D';

  static const List<String> _queries = [
    'AI drama full movie',
    'AI generated short drama full episode',
    'AI drama series episode 1',
    'AI short film drama',
  ];

  // Ordinary short dramas and films show up in these searches too, so the video has to
  // say it is AI-made. "AI" is matched in capitals because "Ai" is also a name.
  static final RegExp _aiMarker = RegExp(r'\bA\.?I\b|[a-z]AI\b|#ai');
  static final RegExp _aiPhrase = RegExp(
    r'\bai[\s\-_]?(drama|movie|film|story|stories|series|short|generated|animation)',
    caseSensitive: false,
  );
  static final RegExp _notADrama = RegExp(
    r'\bhow to\b|tutorial|paano|\bprompts?\b|\bcourse\b|\breview\b|\breaction\b|\bnews\b|'
    r'\bi (made|created|tried)\b|make money|\bvs\b|\btools?\b|\btrailer\b|\bteaser\b|'
    r'\blyrics?\b|\bmusic\b|\bsong\b|\bofficial (video|audio|mv)\b|\bm/?v\b|\bost\b',
    caseSensitive: false,
  );

  Future<List<MediaItem>> getAiDramas() async {
    final pages = await Future.wait(
      _queries.map((q) => _search(q).catchError((_) => <Map<String, dynamic>>[])),
    );
    return parseAiDramas(pages.expand((p) => p));
  }

  Future<List<Map<String, dynamic>>> _search(String query) async {
    final response = await http
        .post(
          Uri.parse(_endpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'context': {
              'client': {
                'clientName': 'WEB',
                'clientVersion': '2.20261201.00.00',
                'hl': 'en',
              },
            },
            'query': query,
            'params': _uploadedThisMonth,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode < 200 || response.statusCode >= 300) return [];
    final videos = <Map<String, dynamic>>[];
    _collectVideos(jsonDecode(utf8.decode(response.bodyBytes)), videos);
    return videos;
  }

  static void _collectVideos(dynamic node, List<Map<String, dynamic>> out) {
    if (node is Map<String, dynamic>) {
      final video = node['videoRenderer'];
      if (video is Map<String, dynamic>) out.add(video);
      for (final value in node.values) {
        _collectVideos(value, out);
      }
    } else if (node is List) {
      for (final value in node) {
        _collectVideos(value, out);
      }
    }
  }

  /// Keeps only AI-made dramas from YouTube search results, most viewed first.
  static List<MediaItem> parseAiDramas(Iterable<Map<String, dynamic>> videos) {
    final seen = <String>{};
    final found = <({MediaItem item, int views})>[];

    for (final video in videos) {
      final id = video['videoId']?.toString() ?? '';
      final title = _text(video['title']);
      final channel = _text(video['ownerText']);
      final length = _text(video['lengthText']);
      if (id.isEmpty || title.isEmpty || !seen.add(id)) continue;
      if (_seconds(length) < 180) continue; // Clips, teasers and live streams

      final labels = '$title $channel';
      if (!_aiMarker.hasMatch(labels) && !_aiPhrase.hasMatch(labels)) continue;
      if (_notADrama.hasMatch(title)) continue;

      final snippets = video['detailedMetadataSnippets'] as List? ?? [];
      final thumbnails = video['thumbnail']?['thumbnails'] as List? ?? [];
      final thumbnail = thumbnails.isNotEmpty
          ? thumbnails.last['url'].toString()
          : 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
      final views =
          int.tryParse(_text(video['viewCountText']).replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

      found.add((
        views: views,
        item: MediaItem(
          id: id,
          title: title,
          overview: snippets.isNotEmpty ? _text(snippets.first['snippetText']) : '',
          posterPath: thumbnail,
          backdropPath: thumbnail,
          mediaType: MediaType.drama,
          genres: ['AI Drama', if (channel.isNotEmpty) channel],
          source: 'youtube',
          runtime: length,
        ),
      ));
    }

    found.sort((a, b) => b.views.compareTo(a.views));
    return found.map((f) => f.item).toList();
  }

  static String _text(dynamic node) {
    if (node is! Map) return '';
    if (node['simpleText'] != null) return node['simpleText'].toString();
    return (node['runs'] as List? ?? []).map((r) => r['text'] ?? '').join();
  }

  static int _seconds(String length) => length
      .split(':')
      .fold(0, (total, part) => total * 60 + (int.tryParse(part.trim()) ?? 0));
}
