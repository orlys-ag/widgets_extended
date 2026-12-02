/// The zone section's manage mode controller: its starting mode, and the
/// notifications of open and close.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

void main() {
  test("ZC1 isManaging starts as given; open and close each change it and "
      "notify once where it differs, and notify nothing where it holds", () {
    final closed = CalendarZoneManagingController();
    addTearDown(closed.dispose);
    final opened = CalendarZoneManagingController(isManaging: true);
    addTearDown(opened.dispose);
    expect(closed.isManaging, isFalse);
    expect(opened.isManaging, isTrue);

    var notified = 0;
    closed.addListener(() {
      notified++;
    });
    closed.close();
    expect(notified, 0);
    expect(closed.isManaging, isFalse);
    closed.open();
    expect(notified, 1);
    expect(closed.isManaging, isTrue);
    closed.open();
    expect(notified, 1);
    closed.close();
    expect(notified, 2);
    expect(closed.isManaging, isFalse);
  });
}
