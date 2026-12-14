import 'package:flutter_test/flutter_test.dart';
import 'package:onesave/core.dart';

void main() {
  test('reconnaissance des liens', () {
    expect(firstUrl('voir https://youtu.be/abc ici'), 'https://youtu.be/abc');
    expect(platformOf(Uri.parse('https://m.youtube.com/watch')), 'YouTube');
    expect(platformOf(Uri.parse('https://box.com/a.mp4')), isNull);
    expect(firstUrl('http://non-securise.test'), isNull);
  });
}
