// "Add variant" is called "Add size / type" (owner 2026-11-29). The dialog says
// what a size / type is and sends "by the box / half / kilo" to a selling unit,
// so nobody makes a "Per Box" variant with its own separate stock.

import 'package:client/data/models/catalogue_option.dart';
import 'package:client/features/products/widgets/selling_unit_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AddVariantDialog(
            productId: 1,
            productName: 'Common Nails',
            units: const [
              UnitOfMeasure(id: 1, code: 'PC', name: 'Piece', isWhole: true),
            ],
            onSubmit: (_) async => null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the dialog is called Add size / type', (tester) async {
    await open(tester);
    expect(find.text('Add size / type'), findsWidgets);
    expect(find.textContaining('variant'), findsNothing);
    expect(find.textContaining('Variant'), findsNothing);
  });

  testWidgets('it explains a size / type and points packs elsewhere', (
    tester,
  ) async {
    await open(tester);
    expect(
      find.textContaining('A different item on the shelf, with its own stock'),
      findsOneWidget,
    );
    expect(find.textContaining('use Add selling unit instead'), findsOneWidget);
  });

  testWidgets('the name examples are sizes, not Per Piece / Per Box', (
    tester,
  ) async {
    await open(tester);
    final name = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('new-variant-name')),
        matching: find.byType(TextField),
      ),
    );
    expect(name.decoration?.labelText, 'Size / type name');
    expect(name.decoration?.hintText, 'e.g. 2 inch, 40 kg, Red, Gloss');
    expect(find.textContaining('Per Box'), findsNothing);
    expect(find.textContaining('Per Piece'), findsNothing);
    expect(find.textContaining('no conversion needed'), findsNothing);
  });
}
