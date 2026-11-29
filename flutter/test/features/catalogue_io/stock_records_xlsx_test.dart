import 'package:client/data/models/inventory.dart';
import 'package:client/data/models/product.dart';
import 'package:client/data/models/variant_uom.dart';
import 'package:client/features/catalogue_io/stock_records_xlsx.dart';
import 'package:excel_community/excel_community.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'stockRecordsXlsxBytes writes live stock quantities, values, SKUs and leading-zero barcodes',
    () {
      final p = Product(
        id: 1,
        categoryId: 2,
        categoryName: 'Plumbing',
        brandId: 3,
        brandName: 'Omni',
        baseName: '=Faucet',
        description: '',
        imageUrl: '',
        isActive: true,
        storedAtName: 'Store',
        variants: [
          ProductVariant(
            id: 10,
            productId: 1,
            variantName: 'Per Piece',
            sku: '00123-FAUCET',
            baseUomId: 1,
            baseUomCode: 'PC',
            minStockThreshold: 5,
            maxStockLevel: 0,
            isActive: true,
            sellingUoms: const [
              VariantUom(
                id: 101,
                variantId: 10,
                uomId: 1,
                uomCode: 'PC',
                uomName: 'Piece',
                barcodeQr: '0012345678905',
                conversionFactor: 1,
                defaultSellingPrice: 250,
              ),
            ],
          ),
        ],
      );

      final rows = stockRecordSheetRows(
        records: [(product: p, variant: p.variants.single)],
        stockOnHandFor: (_) => 12,
        costFor: (_) => 150.5,
        statusForVariant: (_) => InventoryStockStatus.inStock,
      );

      final bytes = stockRecordsXlsxBytes(rows);
      final excel = Excel.decodeBytes(bytes);
      expect(excel.tables.keys, [stockRecordsSheetName]);

      final sheet = excel[stockRecordsSheetName];
      expect(
        sheet.rows[0].map((c) => c?.value.toString()).toList(),
        stockRecordsSheetHeaders,
      );

      final dataRow = sheet.rows[1];
      expect(dataRow[0]?.value.toString(), "'=Faucet"); // formula-safe
      expect(dataRow[1]?.value.toString(), 'Per Piece');
      expect(dataRow[2]?.value, isA<TextCellValue>());
      expect(dataRow[2]?.value.toString(), '00123-FAUCET');
      expect(dataRow[5]?.value.toString(), 'Store');
      expect(dataRow[7]?.value.toString(), '12'); // On hand
      expect(dataRow[10]?.value.toString(), '150.5'); // Unit cost
      expect(dataRow[11]?.value.toString(), '1806'); // Stock value (12 * 150.5)
      expect(dataRow[12]?.value.toString(), '250'); // Selling price
      expect(dataRow[13]?.value, isA<TextCellValue>());
      expect(dataRow[13]?.value.toString(), '0012345678905');
      // Variant with no pack unit leaves the 3 pack columns blank.
      expect(dataRow[14]?.value.toString(), '');
      expect(dataRow[15]?.value.toString(), '');
      expect(dataRow[16]?.value.toString(), '');
    },
  );

  test(
    'stockRecordsXlsxBytes populates largest pack unit and on hand in packs (2dp)',
    () {
      final p = Product(
        id: 2,
        categoryId: 2,
        categoryName: 'Cement',
        brandId: 3,
        brandName: 'Holcim',
        baseName: 'Portland Cement',
        description: '',
        imageUrl: '',
        isActive: true,
        storedAtName: 'Bodega',
        variants: [
          ProductVariant(
            id: 20,
            productId: 2,
            variantName: '40kg',
            sku: 'CEM-40',
            baseUomId: 2,
            baseUomCode: 'KG',
            minStockThreshold: 80,
            maxStockLevel: 0,
            isActive: true,
            sellingUoms: const [
              VariantUom(
                id: 201,
                variantId: 20,
                uomId: 2,
                uomCode: 'KG',
                uomName: 'Kilogram',
                barcodeQr: 'QB000201-1',
                conversionFactor: 1,
                defaultSellingPrice: 7,
              ),
              VariantUom(
                id: 202,
                variantId: 20,
                uomId: 3,
                uomCode: 'PACK',
                uomName: 'Pack',
                barcodeQr: 'QB000202-2',
                conversionFactor: 10,
                defaultSellingPrice: 68,
              ),
              VariantUom(
                id: 203,
                variantId: 20,
                uomId: 4,
                uomCode: 'BAG',
                uomName: 'Bag',
                barcodeQr: 'QB000203-3',
                conversionFactor: 40,
                defaultSellingPrice: 260,
              ),
            ],
          ),
        ],
      );

      final rows = stockRecordSheetRows(
        records: [(product: p, variant: p.variants.single)],
        stockOnHandFor: (_) => 100, // 100 / 40 = 2.5
        costFor: (_) => 5,
        statusForVariant: (_) => InventoryStockStatus.inStock,
      );

      final bytes = stockRecordsXlsxBytes(rows);
      final excel = Excel.decodeBytes(bytes);
      final sheet = excel[stockRecordsSheetName];
      final dataRow = sheet.rows[1];
      expect(dataRow[14]?.value.toString(), 'BAG');
      expect(dataRow[15]?.value.toString(), '40');
      expect(dataRow[16]?.value.toString(), '2.5');
    },
  );

  test(
    'an opened bag is 10.5 of ONE product, and no part unit is a "pack"',
    () {
      // Sell in parts and sell by measure add HALF (0.5 BAG) and KG (1/40 BAG)
      // selling units, but stock stays counted in bags: 11 bags with one opened
      // in half is ONE row reading 10.5 BAG, never a BAG row and a HALF row.
      VariantUom unit(
        int id,
        int uomId,
        String code,
        double factor, {
        double? measure,
      }) => VariantUom(
        id: id,
        variantId: 30,
        uomId: uomId,
        uomCode: code,
        uomName: code,
        barcodeQr: 'QB0000$id',
        conversionFactor: factor,
        defaultSellingPrice: 10,
        measurePerBase: measure,
      );
      final p = Product(
        id: 3,
        categoryId: 2,
        categoryName: 'Cement',
        brandId: 3,
        brandName: 'Rhino',
        baseName: 'Portland Cement',
        description: '',
        imageUrl: '',
        isActive: true,
        storedAtName: 'Store',
        variants: [
          ProductVariant(
            id: 30,
            productId: 3,
            variantName: '40kg',
            sku: 'CEM-40',
            baseUomId: 4,
            baseUomCode: 'BAG',
            minStockThreshold: 5,
            maxStockLevel: 0,
            isActive: true,
            sellingUoms: [
              unit(301, 4, 'BAG', 1),
              unit(302, 9, 'HALF', 0.5),
              unit(303, 2, 'KG', 0.025, measure: 40),
            ],
          ),
        ],
      );

      final rows = stockRecordSheetRows(
        records: [(product: p, variant: p.variants.single)],
        stockOnHandFor: (_) => 10.5,
        costFor: (_) => 215,
        statusForVariant: (_) => InventoryStockStatus.inStock,
      );

      expect(rows, hasLength(1));
      final row = rows.single;
      expect(row.unitCode, 'BAG');
      expect(row.onHand, 10.5);
      expect(row.packUnitCode, '');
      expect(row.unitsPerPack, isNull);
      expect(row.onHandInPacks, isNull);

      final sheet = Excel.decodeBytes(
        stockRecordsXlsxBytes(rows),
      )[stockRecordsSheetName];
      final headers = [
        for (final cell in sheet.rows[0]) cell?.value.toString(),
      ];
      final onHand = sheet.rows[1][headers.indexOf('On hand')];
      expect(onHand?.value.toString(), '10.5');
    },
  );
}
