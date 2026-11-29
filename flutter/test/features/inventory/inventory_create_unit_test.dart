// "+ New" unit (owner 2026-11-29): the unit the form gets back is the one the
// server SAVED, flag included. The list of units is paginated, so a re-read can
// miss a new row; the create answer is the source, not a search of page 1.

import 'package:client/data/models/catalogue_option.dart';
import 'package:client/features/inventory/viewmodels/inventory_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/phase4_fakes.dart';

/// A shop whose unit list is longer than one page: the new row is on page 2.
class _LongUnitList extends FakeCatalogueRepository {
  _LongUnitList()
    : super(
        units: const [
          UnitOfMeasure(id: 1, code: 'PC', name: 'Piece', isWhole: true),
        ],
      );

  @override
  Future<List<UnitOfMeasure>> fetchUnits() async => const [
    UnitOfMeasure(id: 1, code: 'PC', name: 'Piece', isWhole: true),
  ];

  @override
  Future<UnitOfMeasure> createUnitRow({
    required String code,
    required String name,
  }) async => UnitOfMeasure(id: 77, code: code, name: name, isWhole: true);
}

void main() {
  test('a new CRATE comes back counted even when page 1 misses it', () async {
    final store = InventoryViewmodel(
      products: FakeProductsRepository(),
      inventory: FakeInventoryRepository(),
      catalogue: _LongUnitList(),
      storageLocations: FakeStorageLocationRepository(),
    );
    final res = await store.createUnit(code: 'crate', name: 'Crate');
    expect(res.error, isNull);
    expect(res.unit!.id, 77);
    expect(res.unit!.code, 'CRATE');
    expect(res.unit!.isWhole, isTrue);
  });
}
