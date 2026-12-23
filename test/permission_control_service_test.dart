import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/permission_control_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('refreshStatuses does not notify after dispose', () async {
    final service = PermissionControlService();
    service.dispose();
    await expectLater(service.refreshStatuses(), completes);
  });
}
