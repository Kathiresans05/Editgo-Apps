import 'package:flutter_test/flutter_test.dart';
import 'package:admin_portal/navigation/app_navigation.dart';

void main() {
  test('Admin TabHistoryController maintains step-by-step tab stack', () {
    final hist = TabHistoryController(homeTab: 0);
    hist.pushTab(1);
    hist.pushTab(4);
    hist.pushTab(6);
    expect(hist.pop(), 4);
    expect(hist.pop(), 1);
    expect(hist.pop(), 0);
    expect(hist.canPop, isFalse);
  });
}
