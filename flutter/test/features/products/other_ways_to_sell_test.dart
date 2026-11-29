// Add product, "Other ways to sell it" (owner 2026-11-29): ONE section replaces
// the old "Sell loose" list and the "Also sold / bought in another unit" switch
// with its generic "1 BOX = ? PC" toggle. Every choice is written with the real
// unit codes, and each tracking kind offers only what makes sense for it.

import 'package:client/core/theme/app_theme.dart';
import 'package:client/data/models/catalogue_option.dart';
import 'package:client/data/models/category.dart';
import 'package:client/data/models/storage_location.dart';
import 'package:client/features/products/widgets/products_form_dialog.dart';
import 'package:client/features/products/widgets/selling_unit_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// G is listed before KG on purpose: By Weight must still start on KG.
const _units = [
  UnitOfMeasure(id: 1, code: 'G', name: 'Gram'),
  UnitOfMeasure(id: 2, code: 'KG', name: 'Kilogram'),
  UnitOfMeasure(id: 3, code: 'BAG', name: 'Bag', isWhole: true),
  UnitOfMeasure(id: 4, code: 'BOX', name: 'Box', isWhole: true),
  UnitOfMeasure(id: 5, code: 'CAN', name: 'Can', isWhole: true),
  UnitOfMeasure(id: 6, code: 'CM', name: 'Centimetre'),
  UnitOfMeasure(id: 7, code: 'M', name: 'Metre'),
  UnitOfMeasure(id: 8, code: 'ML', name: 'Millilitre'),
  UnitOfMeasure(id: 9, code: 'L', name: 'Litre'),
  UnitOfMeasure(id: 10, code: 'SACK', name: 'Sack', isWhole: true),
  // The units the server makes for "Sell in parts": never a base, pack or piece.
  UnitOfMeasure(id: 11, code: 'HALF', name: 'Half', isWhole: true),
  UnitOfMeasure(id: 12, code: 'QTR', name: 'Quarter', isWhole: true),
];

ProductFormResult? _result;

Future<void> _open(
  WidgetTester tester, {
  InlineUnitCreator? onCreateUnit,
}) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _result = null;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              _result = await showDialog<ProductFormResult>(
                context: context,
                builder: (_) => ProductsFormDialog(
                  categories: const [Category(id: 1, name: 'Cement')],
                  brands: const [Brand(id: 1, name: 'Holcim')],
                  units: _units,
                  products: const [],
                  storageLocations: const [
                    StorageLocation(id: 4, name: 'Store'),
                  ],
                  onCreateUnit: onCreateUnit,
                ),
              );
            },
            child: const Text('Open form'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open form'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Product name'),
    'Portland Cement',
  );
  await tester.enterText(find.byKey(const ValueKey('sku-field')), 'CEM-40');
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Key key) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, Key key, String text) async {
  final finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, Key field, String item) async {
  await _tap(tester, field);
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  final button = find.widgetWithText(FilledButton, 'Add product');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

String _baseUnitShown(WidgetTester tester) {
  final field = tester.widget<DropdownButtonFormField<int>>(
    find.byKey(const ValueKey('base-unit-picker')),
  );
  final id = field.initialValue;
  return _units.firstWhere((u) => u.id == id).code;
}

bool _ticked(WidgetTester tester, String key) =>
    tester.widget<CheckboxListTile>(find.byKey(ValueKey(key))).value ?? false;

bool _enabled(WidgetTester tester, String key) =>
    tester.widget<CheckboxListTile>(find.byKey(ValueKey(key))).onChanged !=
    null;

const _countedOnly = ['way-half', 'way-quarter', 'way-measure', 'way-pieces'];

void main() {
  group('what each tracking kind offers', () {
    testWidgets(
      'By Quantity: one section, the old switch and toggle are gone',
      (tester) async {
        await _open(tester);
        await _tap(tester, const ValueKey('tracking-quantity'));
        expect(_baseUnitShown(tester), 'BAG');

        expect(find.byKey(const ValueKey('other-ways')), findsOneWidget);
        expect(find.text('Other ways to sell it'), findsOneWidget);
        for (final key in [..._countedOnly, 'way-pack']) {
          expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
        }
        expect(find.byKey(const ValueKey('also-sold-as-pack')), findsNothing);
        expect(
          find.byKey(const ValueKey('pack-direction-toggle')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('sell-loose')), findsNothing);
        expect(find.textContaining('= ?'), findsNothing);
        expect(find.text('Half a BAG (½ BAG)'), findsOneWidget);
        expect(find.text('A quarter of a BAG (¼ BAG)'), findsOneWidget);
      },
    );

    for (final (kind, code, example) in [
      ('weight', 'KG', 'e.g. a SACK of 25 KG'),
      ('length', 'M', 'e.g. a ROLL of 150 M'),
      ('volume', 'L', 'e.g. a CAN of 4 L'),
    ]) {
      testWidgets('By ${kind[0].toUpperCase()}${kind.substring(1)}: starts on '
          '$code and offers only a pack', (tester) async {
        await _open(tester);
        await _tap(tester, ValueKey('tracking-$kind'));
        expect(_baseUnitShown(tester), code);

        expect(find.byKey(const ValueKey('other-ways')), findsOneWidget);
        expect(find.byKey(const ValueKey('way-pack')), findsOneWidget);
        for (final key in _countedOnly) {
          expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
        }
        expect(
          find.textContaining('$code already sells in any amount'),
          findsWidgets,
        );
        expect(find.textContaining(example), findsOneWidget);
        await _tap(tester, const ValueKey('way-pack'));
        expect(find.text('How many $code in one BAG?'), findsOneWidget);
      });
    }

    testWidgets('a pack on a measured base is picked from counted units only', (
      tester,
    ) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-weight'));
      await _tap(tester, const ValueKey('way-pack'));
      await _tap(tester, const ValueKey('way-pack-unit'));
      expect(find.text('Sack (SACK)'), findsWidgets);
      expect(find.text('Gram (G)'), findsNothing);
      expect(find.text('Metre (M)'), findsNothing);
      expect(find.text('Half (HALF)'), findsNothing);
    });

    testWidgets('the half and quarter units are never offered as a unit', (
      tester,
    ) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-quantity'));
      await _tap(tester, const ValueKey('base-unit-picker'));
      expect(find.text('Box (BOX)'), findsWidgets);
      expect(find.text('Half (HALF)'), findsNothing);
      expect(find.text('Quarter (QTR)'), findsNothing);
      await tester.tap(find.text('Box (BOX)').last);
      await tester.pumpAndSettle();

      await _tap(tester, const ValueKey('way-pack'));
      await _tap(tester, const ValueKey('way-pack-unit'));
      expect(find.text('Half (HALF)'), findsNothing);
      expect(find.text('Quarter (QTR)'), findsNothing);
      await tester.tap(find.text('Bag (BAG)').last);
      await tester.pumpAndSettle();
      await _tap(tester, const ValueKey('way-pack'));

      await _tap(tester, const ValueKey('way-pieces'));
      await _tap(tester, const ValueKey('way-pieces-unit'));
      expect(find.text('Half (HALF)'), findsNothing);
      expect(find.text('Quarter (QTR)'), findsNothing);
    });
  });

  group('what each choice saves', () {
    testWidgets('a bigger pack of bags: 1 BOX holds 10 BAG', (tester) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-quantity'));
      await _enter(tester, const ValueKey('base-price'), '260');
      await _tap(tester, const ValueKey('way-pack'));
      await _pick(tester, const ValueKey('way-pack-unit'), 'Box (BOX)');
      expect(find.text('How many BAG in one BOX?'), findsOneWidget);
      await _enter(tester, const ValueKey('way-pack-count'), '10');
      await _enter(tester, const ValueKey('way-pack-price'), '2500');
      expect(
        find.textContaining('1 BOX = 10 BAG · ₱250.00 per BAG'),
        findsOneWidget,
      );

      await _save(tester);
      final draft = _result!.draft!;
      expect(draft.baseUomId, 3);
      final box = draft.extraSellingUnits.single;
      expect(box.uomId, 4);
      expect(box.conversionFactor, 10);
      expect(box.sellingPrice, 2500);
    });

    testWidgets('a sack of kilos on a KG base: 1 SACK holds 25 KG', (
      tester,
    ) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-weight'));
      await _enter(tester, const ValueKey('base-price'), '12');
      await _tap(tester, const ValueKey('way-pack'));
      await _pick(tester, const ValueKey('way-pack-unit'), 'Sack (SACK)');
      await _enter(tester, const ValueKey('way-pack-count'), '25');
      await _enter(tester, const ValueKey('way-pack-price'), '280');
      await _save(tester);

      final draft = _result!.draft!;
      expect(draft.baseUomId, 2);
      expect(draft.extraSellingUnits.single.uomId, 10);
      expect(draft.extraSellingUnits.single.conversionFactor, 25);
    });

    testWidgets('a box, a quarter and kilos can all be ticked together', (
      tester,
    ) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-quantity'));
      await _enter(tester, const ValueKey('base-price'), '260');
      await _tap(tester, const ValueKey('way-quarter'));
      await _enter(tester, const ValueKey('way-quarter-price'), '70');
      await _tap(tester, const ValueKey('way-measure'));
      expect(find.text('How many KG in one BAG?'), findsOneWidget);
      await _enter(tester, const ValueKey('way-measure-amount'), '40');
      await _enter(tester, const ValueKey('way-measure-price'), '7.50');
      await _tap(tester, const ValueKey('way-pack'));
      await _pick(tester, const ValueKey('way-pack-unit'), 'Box (BOX)');
      await _enter(tester, const ValueKey('way-pack-count'), '10');
      await _enter(tester, const ValueKey('way-pack-price'), '2500');
      await _save(tester);

      final extras = _result!.draft!.extraSellingUnits;
      expect(extras, hasLength(3));
      expect(extras.singleWhere((u) => u.parts == 4).sellingPrice, 70);
      final kilo = extras.singleWhere((u) => u.measurePerBase != null);
      expect(kilo.uomId, 2, reason: 'KG, not G');
      expect(kilo.measurePerBase, 40);
      expect(extras.singleWhere((u) => u.uomId == 4).conversionFactor, 10);
    });

    testWidgets('pieces inside a box: stock moves to CAN, loose choices wait', (
      tester,
    ) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-quantity'));
      await _pick(tester, const ValueKey('base-unit-picker'), 'Box (BOX)');
      await _enter(tester, const ValueKey('cost-field'), '1200');
      await _enter(tester, const ValueKey('base-price'), '1500');
      await _enter(tester, const ValueKey('initial-field'), '10');
      await _enter(tester, const ValueKey('reorder-field'), '2');
      await _tap(tester, const ValueKey('way-pieces'));
      await _pick(tester, const ValueKey('way-pieces-unit'), 'Can (CAN)');
      expect(find.text('How many CAN in one BOX?'), findsOneWidget);
      await _enter(tester, const ValueKey('way-pieces-count'), '24');
      await _enter(tester, const ValueKey('way-pieces-price'), '70');

      expect(find.textContaining('Stock will be counted in CAN'), findsWidgets);
      for (final key in [
        'way-half',
        'way-quarter',
        'way-measure',
        'way-pack',
      ]) {
        expect(_enabled(tester, key), isFalse, reason: key);
      }

      await _save(tester);
      final draft = _result!.draft!;
      expect(draft.baseUomId, 5);
      expect(draft.sellingPrice, 70);
      expect(draft.openingQty, 240);
      expect(draft.openingUnitCost, 50);
      expect(draft.minStockThreshold, 48);
      final box = draft.extraSellingUnits.single;
      expect(box.uomId, 4);
      expect(box.conversionFactor, 24);
      expect(box.sellingPrice, 1500);
    });

    testWidgets('changing how it is tracked clears the ticked choices', (
      tester,
    ) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-quantity'));
      await _tap(tester, const ValueKey('way-pack'));
      await _tap(tester, const ValueKey('way-half'));
      await _tap(tester, const ValueKey('tracking-weight'));
      await _tap(tester, const ValueKey('tracking-quantity'));
      expect(_ticked(tester, 'way-pack'), isFalse);
      expect(_ticked(tester, 'way-half'), isFalse);

      await _enter(tester, const ValueKey('base-price'), '260');
      await _save(tester);
      expect(_result!.draft!.extraSellingUnits, isEmpty);
    });
  });

  group('the stock preview agrees with step 4', () {
    testWidgets('a whole BAG with nothing ticked', (tester) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-quantity'));
      expect(find.textContaining('Not allowed'), findsNothing);
      expect(find.text('Amounts: whole BAG only'), findsOneWidget);
    });

    testWidgets('half a BAG ticked', (tester) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-quantity'));
      await _tap(tester, const ValueKey('way-half'));
      expect(find.textContaining('Not allowed'), findsNothing);
      expect(
        find.text('Amounts: whole BAG, or the other ways listed below'),
        findsOneWidget,
      );
    });

    testWidgets('pieces inside a BOX: the preview counts in CAN', (
      tester,
    ) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-quantity'));
      await _pick(tester, const ValueKey('base-unit-picker'), 'Box (BOX)');
      await _enter(tester, const ValueKey('base-price'), '1500');
      await _enter(tester, const ValueKey('initial-field'), '10');
      await _tap(tester, const ValueKey('way-pieces'));
      await _pick(tester, const ValueKey('way-pieces-unit'), 'Can (CAN)');
      await _enter(tester, const ValueKey('way-pieces-count'), '24');
      await _enter(tester, const ValueKey('way-pieces-price'), '70');
      expect(find.text('Total available: 240 CAN (10 BOX)'), findsOneWidget);
      expect(find.text('Amounts: whole CAN only'), findsOneWidget);
      expect(find.text('Amounts: whole BOX only'), findsNothing);
    });

    testWidgets('a KG base sells any amount', (tester) async {
      await _open(tester);
      await _tap(tester, const ValueKey('tracking-weight'));
      expect(find.text('Amounts: any amount, such as 0.5 KG'), findsOneWidget);
    });
  });

  group('+ New beside the pack and piece pickers', () {
    // What the server answers since 2026-11-29: a new code is counted unless it
    // measures an amount (inventory UnitOfMeasureSerializer.create).
    Future<({UnitOfMeasure? unit, String? error})> server({
      required String code,
      required String name,
    }) async => (
      unit: UnitOfMeasure(
        id: 40,
        code: code,
        name: name,
        isWhole: !const {'LB', 'KG', 'M', 'L', 'FT', 'GAL'}.contains(code),
      ),
      error: null,
    );

    Future<void> createFromPack(WidgetTester tester, String code) async {
      await _open(tester, onCreateUnit: server);
      await _tap(tester, const ValueKey('tracking-quantity'));
      await _enter(tester, const ValueKey('base-price'), '260');
      await _tap(tester, const ValueKey('way-pack'));
      await _tap(tester, const ValueKey('way-pack-unit-new'));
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

    testWidgets('a new CRATE is picked as the pack and saved', (tester) async {
      await createFromPack(tester, 'CRATE');
      expect(find.text('How many BAG in one CRATE?'), findsOneWidget);
      await _enter(tester, const ValueKey('way-pack-count'), '20');
      await _enter(tester, const ValueKey('way-pack-price'), '5000');
      await _save(tester);
      final crate = _result!.draft!.extraSellingUnits.single;
      expect(crate.uomId, 40);
      expect(crate.conversionFactor, 20);
    });

    testWidgets('a new measuring unit is explained, not silently dropped', (
      tester,
    ) async {
      await createFromPack(tester, 'LB');
      expect(
        find.byKey(const ValueKey('way-pack-unit-measured')),
        findsOneWidget,
      );
      expect(
        find.textContaining('LB measures an amount, so it cannot be a pack'),
        findsOneWidget,
      );
      expect(find.text('How many BAG in one LB?'), findsNothing);
    });
  });
}
