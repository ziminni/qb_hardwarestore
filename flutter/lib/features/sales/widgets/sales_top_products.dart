import 'package:client/core/constants/app_colors.dart';
import 'package:client/core/constants/app_spacing.dart';
import 'package:client/core/format/format.dart';
import 'package:client/data/models/catalogue_item.dart';
import 'package:client/data/models/sales.dart';
import 'package:client/features/inventory/viewmodels/inventory_viewmodel.dart';
import 'package:client/shared/widgets/app_panel.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class SalesTopProducts extends StatelessWidget {
  const SalesTopProducts({super.key, required this.sales});

  final List<InventorySale> sales;

  @override
  Widget build(BuildContext context) {
    // The sales wire carries the selling unit's ID and CODE, never a product or
    // variant name (`SalesItemSerializer`), so the name is read from the
    // app-scoped catalogue — the same source the quotation and order sheets
    // resolve against (decision D-02) — and a row falls back to the code when
    // that catalogue has not been read. Nothing here invents a name.
    final catalogue =
        context.watch<InventoryViewmodel?>()?.catalogue ??
        const <CatalogueItem>[];
    final variantNames = <int, String>{
      for (final item in catalogue) item.variant.id: item.displayName,
    };
    final unitNames = <int, String>{
      for (final item in catalogue) item.uom.id: item.displayName,
    };

    // Grouped by PRODUCT VARIANT in its base unit: 10 whole bags and one half
    // bag of the same cement are one product that sold 10.5 bags, not two
    // rows. Never by the unit's code either: two products sold by the piece
    // both read "PC". A line from an older server that names no variant falls
    // back to its own selling unit (a negative key, so it cannot collide).
    final totals =
        <int, ({String? name, String code, double quantity, double revenue})>{};
    for (final sale in sales.where(
      (item) => item.status == InventorySaleStatus.completed,
    )) {
      for (final line in sale.lines) {
        final variantId = line.variantId;
        final key = variantId ?? -line.variantUomId;
        final previous = totals[key];
        totals[key] = (
          name:
              previous?.name ??
              (variantId == null ? null : variantNames[variantId]) ??
              unitNames[line.variantUomId],
          code:
              previous?.code ??
              (line.baseUnitCode.isNotEmpty ? line.baseUnitCode : line.sku),
          quantity:
              (previous?.quantity ?? 0) + (line.quantityBase ?? line.quantity),
          revenue: (previous?.revenue ?? 0) + line.subtotal,
        );
      }
    }
    final products = totals.entries.toList()
      ..sort((a, b) => b.value.revenue.compareTo(a.value.revenue));
    // A plain column, not a scroll view in a fixed 170 px box: the panel ranks
    // at most four products, and that box cut the fourth row in half (and the
    // third row's "sold" line once the text scale went up). A column grows with
    // its rows, so the panel sizes to what it lists and nothing it ranks is
    // hidden.
    return AppPanel(
      title: 'Top-selling products',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Ranked by completed-sales revenue'),
          const Divider(height: AppSpacing.xl),
          if (products.isEmpty)
            const Center(child: Text('No completed sales yet.'))
          else
            for (var index = 0; index < products.take(4).length; index++) ...[
              if (index > 0) const Divider(height: 16),
              Row(
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: AppColors.selected,
                    child: Text('${index + 1}'),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          products[index].value.name ??
                              products[index].value.code,
                          // Two lines: a product name is what the manager reads
                          // this panel for, and "GI Sheet Plain 0.9mm x…" no
                          // longer says which sheet sold at a raised text scale.
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        // With a name above, the code sits here as the muted
                        // second line; without one the code IS the title, so
                        // repeating it would say nothing.
                        Text(
                          _soldLine(products[index].value),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    formatPeso(products[index].value.revenue),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ],
        ],
      ),
    );
  }

  /// "BAG · 10.5 sold", or just "10.5 sold" when the code is already the title.
  /// Not rounded: half a bag is a real half, and 10.5 must not read as 11.
  String _soldLine(
    ({String? name, String code, double quantity, double revenue}) product,
  ) {
    final sold = formatQuantity(product.quantity);
    return product.name == null ? '$sold sold' : '${product.code} · $sold sold';
  }
}
