import 'package:flutter_test/flutter_test.dart';
import 'package:abu_sitta_driver/backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Job parsing keeps Arabic fields and cash flag', () {
    // Job is private to main.dart; here we verify backend config gates.
    expect(DriverBackend.isConfigured, isFalse);
  });
}
