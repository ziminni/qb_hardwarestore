// Sell in parts / sell by measure: a sale line names its product variant and
// how much of the BASE unit it took, so lists that rank products add a half
// bag to the whole bags sold instead of listing it as a second product.

import 'package:client/data/models/sale_transaction.dart';
import 'package:client/features/sales/viewmodels/inventory_sales_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/transactions_fixtures.dart';

Map<String, dynamic> _sale(Map<String, dynamic> line) => {
  'id': 9,
  'transaction_no': 'TRX-20261031-0001',
  'trans_date': '2026-10-31T08:00:00Z',
  'customer': 1,
  'customer_name': 'Walk-in',
  'cashier_name': 'Rosa Cruz',
  'grand_total': '130.00',
  'source': 'WALK_IN',
  'original_transaction': null,
  'status': 'COMPLETED',
  'notes': '',
  'items': [line],
  'payments': const [],
};

const _halfBag = {
  'id': 4,
  'transaction': 9,
  'variant_uom': 12,
  'variant_uom_code': 'HALF',
  'product_variant_id': 5,
  'base_uom_code': 'BAG',
  'qty_base': '0.50',
  'product_name': 'Cement',
  'variant_name': '40kg',
  'qty': '1.00',
  'unit_price': '130.00',
  'subtotal': '130.00',
};

void main() {
  test(
    'a sale line carries its variant and base quantity to the list',
    () async {
      final viewmodel = InventorySalesViewmodel(
        service: StubSalesService(
          rows: [TransactionRecord.fromJson(_sale(_halfBag))],
        ),
      );
      await viewmodel.load();

      final line = viewmodel.sales.single.lines.single;
      expect(line.variantUomId, 12);
      expect(line.quantity, 1);
      expect(line.variantId, 5);
      expect(line.quantityBase, 0.5);
      expect(line.baseUnitCode, 'BAG');
    },
  );

  test('an older server without the fields leaves them unknown', () async {
    final old = Map<String, dynamic>.of(_halfBag)
      ..remove('product_variant_id')
      ..remove('base_uom_code')
      ..remove('qty_base');
    final viewmodel = InventorySalesViewmodel(
      service: StubSalesService(rows: [TransactionRecord.fromJson(_sale(old))]),
    );
    await viewmodel.load();

    final line = viewmodel.sales.single.lines.single;
    expect(line.variantId, isNull);
    expect(line.quantityBase, isNull);
    expect(line.baseUnitCode, '');
  });
}
