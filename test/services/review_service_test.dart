import 'package:avatarx/services/review/review_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('native review request is handled only once after victory', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const storage = FlutterSecureStorage();
    final service = ReviewService(storage);

    expect(await service.shouldPrompt(), isTrue);
    await service.requestAfterFirstVictory();
    expect(await service.shouldPrompt(), isFalse);
  });
}
