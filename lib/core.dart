import 'dart:convert';
import 'package:http/http.dart' as http;

// Réseaux reconnus : leurs liens sont confiés à yt-dlp.
const platforms = {
  'YouTube': ['youtube.com', 'youtu.be'], 'TikTok': ['tiktok.com'],
  'Instagram': ['instagram.com'], 'Facebook': ['facebook.com', 'fb.watch'],
  'X': ['x.com', 'twitter.com'], 'Reddit': ['reddit.com', 'redd.it'],
  'Pinterest': ['pinterest.com', 'pin.it'], 'Vimeo': ['vimeo.com'],
  'Twitch': ['twitch.tv'], 'Threads': ['threads.net', 'threads.com'],
  'Tumblr': ['tumblr.com'], 'SoundCloud': ['soundcloud.com'],
};

String? firstUrl(String text) =>
    RegExp(r'https://[^\s<>"]+').firstMatch(text)?.group(0);

String? platformOf(Uri u) {
  for (final e in platforms.entries) {
    if (e.value.any((d) => u.host == d || u.host.endsWith('.$d'))) return e.key;
  }
  return null;
}

class Media {
  Media(this.url, this.title, {this.type, this.size, this.thumb});
  final String url, title;
  final String? type, thumb; // type == null : aucun média téléchargeable
  final int? size;
}

bool _isMedia(String t) => RegExp(r'^(video|audio|image)/').hasMatch(t);

String fileName(Media m) {
  final ext = m.type!.split('/').last.split(';').first
      .replaceAll('mpeg', 'mp3').replaceAll('quicktime', 'mov').replaceAll('+xml', '');
  var base = m.title.replaceAll(RegExp(r'\.\w{2,4}$'), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N} _-]', unicode: true), '').trim();
  if (base.length > 50) base = base.substring(0, 50);
  return '${base.isEmpty ? 'media' : base}_${DateTime.now().millisecondsSinceEpoch}.$ext';
}

Future<Media> analyze(String url, {bool follow = true}) async {
  final uri = Uri.parse(url);
  final client = http.Client();
  try {
    final r = await client.send(http.Request('GET', uri)).timeout(const Duration(seconds: 20));
    if (r.statusCode >= 400) throw Exception('HTTP ${r.statusCode}');
    final type = (r.headers['content-type'] ?? '').split(';').first.trim();
    final name = uri.pathSegments.isEmpty ? uri.host : uri.pathSegments.last;
    if (_isMedia(type) && platformOf(uri) == null) {
      return Media(url, name, type: type, size: r.contentLength);
    }
    final bytes = <int>[];
    if (type == 'text/html') {
      await for (final chunk in r.stream) {
        bytes.addAll(chunk);
        if (bytes.length > 2000000) break;
      }
    }
    final html = utf8.decode(bytes, allowMalformed: true);
    String? meta(String p) {
      for (final tag in RegExp(r'<meta\s[^>]*>', caseSensitive: false).allMatches(html)) {
        final t = tag[0]!;
        if (t.contains('"$p"')) return RegExp(r'content="([^"]*)"').firstMatch(t)?[1]?.replaceAll('&amp;', '&');
      }
      return null;
    }
    final title = meta('og:title') ?? RegExp(r'<title>([^<]*)</title>').firstMatch(html)?[1] ?? name;
    final thumb = meta('og:image');
    final video = meta('og:video:secure_url') ?? meta('og:video');
    if (follow && video != null && platformOf(uri) == null) {
      final target = uri.resolve(video);
      if (target.scheme == 'https' && platformOf(target) == null) {
        final m = await analyze('$target', follow: false);
        if (m.type != null) return Media(m.url, title, type: m.type, size: m.size, thumb: thumb);
      }
    }
    return Media(url, title, thumb: thumb);
  } finally {
    client.close();
  }
}
