import 'package:flutter_test/flutter_test.dart';
import 'package:reauth_mobile/verification/face_photo_checker.dart';

void main() {
  test('both eyes must meet the selected threshold', () {
    expect(eyesMatch(0.8, 0.9, open: true), isTrue);
    expect(eyesMatch(0.2, 0.1, open: false), isTrue);
    expect(eyesMatch(0.8, 0.3, open: true), isFalse);
    expect(eyesMatch(0.2, 0.8, open: false), isFalse);
    expect(eyesMatch(null, 0.9, open: true), isFalse);
  });
}
