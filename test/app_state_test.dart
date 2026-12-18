import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';

class _CountingBundle extends CachingAssetBundle {
  int loads = 0;
  @override
  Future<ByteData> load(String key) {
    loads++;
    return rootBundle.load(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AppState does not touch assets until the library is needed', () async {
    final bundle = _CountingBundle();
    final app = AppState(bundle: bundle);
    expect(bundle.loads, 0);
    final lib = await app.library;
    expect(bundle.loads, greaterThan(0));
    expect(lib.workouts.length, greaterThan(1000));
  });
}
