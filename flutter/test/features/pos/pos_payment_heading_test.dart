// The payment dialog's section headings carry a control on their right (the
// Split payment button, the Deliver switch). The heading row lets that
// control wrap on a narrow window (760 px at 1.3x text overflowed), and it
// must still sit flush right on a wide one, not float mid-row.

import 'package:client/features/pos/widgets/pos_payment_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('heading controls sit flush right on a wide window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PosPaymentDialog(total: 20, customerIsNamed: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The rule under each heading spans the section's full width.
    final sectionRight = tester.getRect(find.byType(Divider).first).right;
    final split = tester.getRect(find.byKey(const ValueKey('pos-add-tender')));
    final deliver = tester.getRect(
      find.byKey(const ValueKey('pos-deliver-toggle')),
    );
    expect(split.right, closeTo(sectionRight, 1));
    expect(deliver.right, closeTo(sectionRight, 1));
    expect(tester.takeException(), isNull);
  });
}
