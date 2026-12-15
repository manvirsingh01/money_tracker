import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/update/update_service.dart';

void main() {
  test('compareVersions orders dotted versions numerically', () {
    expect(compareVersions('1.0.1', '1.0.0'), greaterThan(0));
    expect(compareVersions('1.0.10', '1.0.9'), greaterThan(0));
    expect(compareVersions('1.2', '1.2.0'), 0);
    expect(compareVersions('1.0.0', '2.0.0'), lessThan(0));
  });
}
