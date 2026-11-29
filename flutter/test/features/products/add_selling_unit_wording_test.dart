// The "Add selling unit" dialog (Edit / product details) speaks the same words
// as Add product's step 4, Other ways to sell it (owner 2026-11-29): no generic
// "1 BOX = ? BAG" toggle, the real unit codes in every question.

import 'package:client/data/models/catalogue_option.dart';
import 'package:client/data/models/product_writes.dart';
import 'package:client/features/products/widgets/selling_unit_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/phase4_fakes.dart';

void main() {
  final cement = variant(
    id: 1,
    productId: 1,
    name: '40kg',
    baseUomId: 3,
    baseUomCode: 'BAG',
    sellingUoms: [
      variantUom(
        id: 11,
        variantId: 1,
        uomId: 3,
        uomCode: 'BAG',
        uomName: 'Bag',
        price: 260,
        isWhole: true,
      ),
    ],
  );

  Future<List<NewSellingUnit>> open(
    WidgetTester tester, {
    InlineUnitCreator? onCreateUnit,
  }) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final submitted = <NewSellingUnit>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AddSellingUnitDialog(
            productName: 'Portland Cement',
            variant: cement,
            units: const [
              UnitOfMeasure(id: 3, code: 'BAG', name: 'Bag', isWhole: true),
              UnitOfMeasure(id: 4, code: 'BOX', name: 'Box', isWhole: true),
              UnitOfMeasure(id: 2, code: 'KG', name: 'Kilogram'),
              UnitOfMeasure(id: 9, code: 'HALF', name: 'Half', isWhole: true),
            ],
            onSubmit: (unit) async {
              submitted.add(unit);
              return null;
            },
            onCreateUnit: onCreateUnit,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return submitted;
  }

  Future<void> pickBox(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('add-unit-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Box (BOX)').last);
    await tester.pumpAndSettle();
  }

  testWidgets('the three kinds use the Add product words', (tester) async {
    await open(tester);
    expect(find.text('Bigger pack or pieces'), findsOneWidget);
    expect(find.text('Half or quarter'), findsOneWidget);
    expect(find.text('By the kilo or metre'), findsOneWidget);
    expect(find.text('Pack or other unit'), findsNothing);
    expect(find.text('Sell in parts'), findsNothing);
  });

  testWidgets('a bigger pack asks how many BAG are in one BOX', (tester) async {
    final submitted = await open(tester);
    await pickBox(tester);
    expect(find.textContaining('= ?'), findsNothing);
    expect(find.text('A bigger pack of BAG'), findsOneWidget);
    expect(find.text('Pieces inside one BAG'), findsOneWidget);
    expect(find.text('How many BAG in one BOX?'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('add-factor-0')), '10');
    await tester.enterText(find.byKey(const ValueKey('add-price-0')), '2500');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-unit-save')));
    await tester.pumpAndSettle();
    expect(submitted.single.conversionFactor, 10);
  });

  testWidgets('the half unit is not offered as a pack', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('add-unit-0')));
    await tester.pumpAndSettle();
    expect(find.text('Box (BOX)'), findsWidgets);
    expect(find.text('Half (HALF)'), findsNothing);
    // A kilo of a bag is "By the kilo or metre", never a pack or a piece.
    expect(find.text('Kilogram (KG)'), findsNothing);
  });

  testWidgets('pieces inside ask how many BOX are in one BAG', (tester) async {
    final submitted = await open(tester);
    await pickBox(tester);
    await tester.tap(find.text('Pieces inside one BAG'));
    await tester.pumpAndSettle();
    expect(find.text('How many BOX in one BAG?'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('add-subcount-0')), '4');
    await tester.enterText(find.byKey(const ValueKey('add-price-0')), '70');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-unit-save')));
    await tester.pumpAndSettle();
    expect(submitted.single.conversionFactor, 0.25);
  });

  testWidgets('By the kilo or metre starts on KG, as step 4 does', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final submitted = <NewSellingUnit>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AddSellingUnitDialog(
            productName: 'Portland Cement',
            variant: cement,
            // The server lists CM before KG; a bag is not sold by the centimetre.
            units: const [
              UnitOfMeasure(id: 6, code: 'CM', name: 'Centimetre'),
              UnitOfMeasure(id: 2, code: 'KG', name: 'Kilogram'),
              UnitOfMeasure(id: 3, code: 'BAG', name: 'Bag', isWhole: true),
            ],
            onSubmit: (unit) async {
              submitted.add(unit);
              return null;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('By the kilo or metre'));
    await tester.pumpAndSettle();
    expect(find.text('KG in one BAG'), findsOneWidget);
    final chips = tester.widgetList<Text>(
      find.descendant(of: find.byType(ChoiceChip), matching: find.byType(Text)),
    );
    expect(chips.first.data, 'KG (Kilogram)');
  });

  group('on a KG base (nails sold by the kilo)', () {
    final nails = variant(
      id: 2,
      productId: 2,
      name: 'Common 2"',
      baseUomId: 2,
      baseUomCode: 'KG',
      baseUomIsWhole: false,
      sellingUoms: [
        variantUom(
          id: 21,
          variantId: 2,
          uomId: 2,
          uomCode: 'KG',
          uomName: 'Kilogram',
          price: 95,
        ),
      ],
    );

    Future<List<NewSellingUnit>> openNails(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final submitted = <NewSellingUnit>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddSellingUnitDialog(
              productName: 'Common Nails',
              variant: nails,
              units: const [
                UnitOfMeasure(id: 2, code: 'KG', name: 'Kilogram'),
                UnitOfMeasure(id: 4, code: 'BOX', name: 'Box', isWhole: true),
                UnitOfMeasure(id: 7, code: 'G', name: 'Gram'),
              ],
              onSubmit: (unit) async {
                submitted.add(unit);
                return null;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return submitted;
    }

    testWidgets('offers a pack only, as step 4 does', (tester) async {
      await openNails(tester);
      expect(find.text('Half or quarter'), findsNothing);
      expect(find.text('By the kilo or metre'), findsNothing);
      expect(find.text('Pieces inside one KG'), findsNothing);
      expect(find.text('A bigger pack of KG'), findsNothing);
      expect(find.textContaining('e.g. a SACK of 25 KG'), findsOneWidget);
    });

    testWidgets('a BOX of 25 KG saves factor 25', (tester) async {
      final submitted = await openNails(tester);
      await tester.tap(find.byKey(const ValueKey('add-unit-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Box (BOX)').last);
      await tester.pumpAndSettle();
      expect(find.text('How many KG in one BOX?'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('add-factor-0')), '25');
      await tester.enterText(find.byKey(const ValueKey('add-price-0')), '2200');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-unit-save')));
      await tester.pumpAndSettle();
      expect(submitted.single.conversionFactor, 25);
    });
  });

  group('+ New unit', () {
    // The server's answer since 2026-11-29: counted unless the code measures.
    Future<({UnitOfMeasure? unit, String? error})> server({
      required String code,
      required String name,
    }) async => (
      unit: UnitOfMeasure(
        id: 40,
        code: code,
        name: name,
        isWhole: code != 'LB',
      ),
      error: null,
    );

    Future<void> create(WidgetTester tester, String code) async {
      await tester.tap(find.byKey(const ValueKey('add-new-unit-0')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('custom-uom-code')),
        code,
      );
      await tester.enterText(
        find.byKey(const ValueKey('custom-uom-name')),
        code,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();
    }

    testWidgets('a new CRATE is picked', (tester) async {
      await open(tester, onCreateUnit: server);
      await create(tester, 'CRATE');
      expect(find.text('How many BAG in one CRATE?'), findsOneWidget);
    });

    testWidgets('a new measuring unit is explained and not offered', (
      tester,
    ) async {
      await open(tester, onCreateUnit: server);
      await create(tester, 'LB');
      expect(
        find.textContaining('LB measures an amount, so it cannot be a pack'),
        findsOneWidget,
      );
      expect(find.text('How many BAG in one LB?'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('add-unit-0')));
      await tester.pumpAndSettle();
      expect(find.text('LB (LB)'), findsNothing);
    });
  });
}
