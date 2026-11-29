import 'dart:async';

import 'package:client/core/constants/app_breakpoints.dart';
import 'package:client/core/constants/app_colors.dart';
import 'package:client/core/constants/app_spacing.dart';
import 'package:client/core/format/format.dart';
import 'package:client/data/models/held_cart.dart';
import 'package:client/data/models/pos_transaction.dart';
import 'package:client/data/models/sale_discount.dart';
import 'package:client/data/models/store_settings.dart';
import 'package:client/features/admin/viewmodels/store_settings_viewmodel.dart';
import 'package:client/features/dashboard/widget/dashboard_shell.dart';
import 'package:client/features/inventory/viewmodels/inventory_viewmodel.dart';
import 'package:client/features/pos/widgets/pos_navigation.dart';
import 'package:client/features/pos/viewmodels/held_cart_viewmodel.dart';
import 'package:client/features/pos/viewmodels/pos_scan_result.dart';
import 'package:client/features/pos/viewmodels/pos_transaction_viewmodel.dart';
import 'package:client/features/pos/viewmodels/shift_viewmodel.dart';
import 'package:client/features/pos/widgets/pos_opening_float_form.dart';
import 'package:client/features/pos/widgets/pos_shift_close_dialog.dart';
import 'package:client/features/pos/widgets/pos_customer_picker_dialog.dart';
import 'package:client/features/pos/widgets/pos_discount_approval_dialog.dart';
import 'package:client/features/pos/widgets/pos_payment_dialog.dart';
import 'package:client/features/pos/widgets/pos_underpayment_dialog.dart';
import 'package:client/features/pos/widgets/pos_product_browser.dart';
import 'package:client/features/pos/widgets/pos_receipt_dialog.dart';
import 'package:client/features/pos/widgets/pos_sale_quantity_dialog.dart';
import 'package:client/data/services/customer_profile_store.dart';
import 'package:client/data/services/pos_service.dart';
import 'package:client/features/pos/widgets/pos_attach_or_dialog.dart';
import 'package:client/features/pos/widgets/pos_cart_bar.dart';
import 'package:client/features/pos/widgets/pos_open_order_dialog.dart';
import 'package:client/features/pos/widgets/pos_transaction_cart.dart';
import 'package:client/features/sales/widgets/live_load_error_banner.dart';
import 'package:client/routes/routes.dart';
import 'package:client/shared/widgets/app_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:client/shared/widgets/app_shell.dart';

class PosTransactionPage extends StatefulWidget {
  const PosTransactionPage({
    super.key,
    this.viewmodel,
    this.shiftViewmodel,
    this.heldCartViewmodel,
  });

  /// Injected by tests so the pay path can be driven WITHOUT a server.
  ///
  /// The page otherwise builds its own viewmodel, so no widget test could OBSERVE whether a
  /// submit was sent - and the "nothing is submitted" invariant (decisions 06 + 14) was verified
  /// only by reading. Same seam, and same reasoning, as SalesReceivablesPage.
  final PosTransactionViewmodel? viewmodel;

  /// The shift gate's viewmodel, injectable for the same reason: a test that
  /// pumped the till with the real one would either hit the network or be
  /// permanently stuck at the open-shift prompt.
  final ShiftViewmodel? shiftViewmodel;

  /// The parked-cart queue the Hold action writes to, and the source of a
  /// resumed basket. Injectable for tests; in the app it is the SAME instance the
  /// held-transactions tab uses, provided at the POS shell (see [main.dart]),
  /// which is what lets Resume hand a basket to this page.
  final HeldCartViewmodel? heldCartViewmodel;

  /// One-shot handoff from the Cashier's Sales Orders screen: selecting
  /// "Complete at Till" parks the chosen order here before routing to the till,
  /// which consumes it once on open and loads its remaining lines into the cart.
  static PosOpenOrder? pendingOrderToLoad;

  @override
  State<PosTransactionPage> createState() => _PosTransactionPageState();
}

class _PosTransactionPageState extends State<PosTransactionPage> {
  bool _showInlinePayment = false;
  bool _initialScannerFocused = false;
  final _scanFocusNode = FocusNode(debugLabel: 'POS barcode scanner');
  late final ShiftViewmodel _shiftViewmodel =
      widget.shiftViewmodel ?? ShiftViewmodel();

  /// The active till cart, resolved from: injected (tests), else the
  /// app-scoped instance provided in [main.dart] (so switching tabs preserves
  /// added materials until removed, cleared, held, or paid), else a page-owned
  /// fallback so isolated widget tests still render.
  late final PosTransactionViewmodel _transaction = _resolveTransaction();

  /// Only set when this page had to create its own transaction cart.
  PosTransactionViewmodel? _ownedTransaction;

  late final TextEditingController _scanController = TextEditingController(
    text: _transaction.query,
  );

  late final HeldCartViewmodel _heldCarts = _resolveHeldCarts();

  /// Only set when this page had to create its own held-cart queue.
  HeldCartViewmodel? _ownedHeldCarts;

  PosTransactionViewmodel _resolveTransaction() {
    final injected = widget.viewmodel;
    if (injected != null) return injected;
    try {
      return context.read<PosTransactionViewmodel>();
    } on ProviderNotFoundException {
      return _ownedTransaction = PosTransactionViewmodel(
        context.read<InventoryViewmodel>(),
      );
    }
  }

  /// Injected, else the app-level instance, else one of our own.
  ///
  /// The order matters: the shared instance is what makes Resume work at all, so
  /// a provided one is always preferred. The owned fallback only exists so a bare
  /// page (a widget test, or a route mounted without the shell) still renders.
  HeldCartViewmodel _resolveHeldCarts() {
    final injected = widget.heldCartViewmodel;
    if (injected != null) return injected;
    try {
      return context.read<HeldCartViewmodel>();
    } on ProviderNotFoundException {
      return _ownedHeldCarts = HeldCartViewmodel();
    }
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    // The catalogue boots as bundled rows (see InventoryViewmodel); the till
    // must replace them with live data on open, or the cashier sells at stale
    // prices. Found by the 6D live pass (mock 270 vs live 260 on Portland).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final loadFuture = context.read<InventoryViewmodel>().load();
      _shiftViewmodel.loadCurrent();
      _resumePendingCart();
      _loadPendingOrder(loadFuture);
      _loadStoreSettings();
    });
  }

  /// Routes USB barcode scanner bursts into the till search/scan field even if
  /// the cashier previously clicked a chip, cart button, or empty area.
  bool _onHardwareKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (_showInlinePayment || !_shiftViewmodel.hasOpenShift) return false;
    if (_scanFocusNode.hasFocus || _scanFocusNode.context == null) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final primary = FocusManager.instance.primaryFocus;
    final primaryCtx = primary?.context;
    if (primaryCtx != null &&
        (primaryCtx.widget is EditableText ||
            primaryCtx.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }

    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isMetaPressed || kb.isAltPressed) {
      return false;
    }

    final char = event.character;
    if (char == null || char.isEmpty || char.codeUnitAt(0) < 32) {
      return false;
    }

    final nextText = '${_scanController.text}$char';
    _scanController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    _transaction.setQuery(nextText);
    _scanFocusNode.requestFocus();
    return true;
  }

  /// Reads the store's VAT rate and discount cap on till entry.
  ///
  /// The till must not depend on an Admin having opened Settings on this device
  /// first: without them the cap falls back to the server default and the VAT line
  /// prints no rate. A failed load is SAID OUT LOUD rather than silently defaulted,
  /// because a cashier giving a discount against the wrong cap is a real refund.
  Future<void> _loadStoreSettings() async {
    final settings = context.read<StoreSettingsViewmodel?>();
    if (settings == null) return;
    if (!settings.hasLoaded) await settings.load();
    if (!mounted) return;
    final failure = settings.loadError;
    if (failure != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Store settings: $failure')));
    }
  }

  /// Picks up a basket the held-transactions tab handed over, if any.
  ///
  /// Runs once, on open, and CONSUMES the hand-off: the cashier sees the parked
  /// basket in the till instead of being told it exists. The cart is loaded after
  /// the first frame because the catalogue it is named from is read from the
  /// inventory viewmodel's provider, and because a resumed basket must not be
  /// loaded from inside initState where the widget tree is not ready.
  void _resumePendingCart() {
    final pending = _heldCarts.takePendingResume();
    if (pending == null) return;
    final restored = _transaction.loadHeldCart(pending);
    if (restored == 0) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Resumed ${pending.customerLabel} · '
          '$restored line${restored == 1 ? '' : 's'}',
        ),
      ),
    );
    // The parked basket's balance is re-read for whoever it was held for, so the
    // utang panel is not blank on a basket that has one.
    _transaction.loadLedgerForSelection();
  }

  /// Picks up a sales order handed over from [PosSalesOrdersPage], if any.
  Future<void> _loadPendingOrder(Future<void> catalogueLoad) async {
    final order = PosTransactionPage.pendingOrderToLoad;
    if (order == null) return;
    PosTransactionPage.pendingOrderToLoad = null;
    await catalogueLoad;
    if (!mounted) return;
    final count = await _transaction.loadOpenOrder(order);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Order ${order.number}: $count line${count == 1 ? '' : 's'} loaded at agreed prices. Complete payment to print receipt.',
        ),
      ),
    );
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _scanController.dispose();
    _scanFocusNode.dispose();
    // Only dispose the ones we own; an injected or app-provided viewmodel
    // belongs to the caller / the shell.
    if (widget.shiftViewmodel == null) _shiftViewmodel.dispose();
    _ownedTransaction?.dispose();
    _ownedHeldCarts?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<ShiftViewmodel>.value(value: _shiftViewmodel),
        // Provided at the till so the SAME queue the Hold action writes to is
        // the one the held-transactions tab lists.
        ChangeNotifierProvider<HeldCartViewmodel>.value(value: _heldCarts),
        ChangeNotifierProvider<PosTransactionViewmodel>.value(
          value: _transaction,
        ),
      ],
      child: Builder(
        builder: (context) {
          final shift = context.watch<ShiftViewmodel>();
          final transaction = context.watch<PosTransactionViewmodel>();
          final inventory = context.watch<InventoryViewmodel>();
          final products = transaction.filteredProducts;
          return DashboardShell(
            title: 'Point of Sale',
            subtitle: 'New transaction',
            selectedNavigationIndex: 0,
            navigationItems: posNavigationItems,
            onNavigationSelected: (i) => navigatePos(context, i),
            // The till sizes itself to the window instead of scrolling, so
            // the cart's Pay button never lands below the fold.
            scrollable: false,
            // Which shift the sales are counted in, and the way out of it.
            actions: [
              if (shift.currentShift != null) ..._shiftActions(context, shift),
            ],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (inventory.loadError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: LiveLoadErrorBanner(
                      message: inventory.loadError!,
                      onRetry: inventory.load,
                    ),
                  ),
                if (shift.loadError != null)
                  LiveLoadErrorBanner(
                    message: shift.loadError!,
                    onRetry: shift.loadCurrent,
                  ),
                Expanded(
                  child: _till(
                    context,
                    inventory,
                    shift,
                    transaction,
                    products,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// The till, or the reason there is no till yet.
  ///
  /// A sale rung outside a shift is refused by `process_sale` and would belong
  /// to no Z-reading (decision 06), so the gate is not a suggestion: with no
  /// open shift the product browser and cart are never built at all.
  Widget _till(
    BuildContext context,
    InventoryViewmodel inventory,
    ShiftViewmodel shift,
    PosTransactionViewmodel transaction,
    List<PosCatalogItem> products,
  ) {
    if (shift.isLoading && shift.currentShift == null) {
      return const SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    // A failed check is NOT "no shift": the banner above offers the retry, and
    // the open-shift form stays hidden so a second shift cannot be opened on
    // top of one that may still be running.
    if (shift.loadError != null && shift.currentShift == null) {
      return const SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
          child: Center(child: Text('The shift could not be checked.')),
        ),
      );
    }
    if (!shift.hasOpenShift) {
      return const SingleChildScrollView(child: _OpenShiftGate());
    }

    // F2 page sweep: the product browser is the CATALOGUE, and until the first
    // fetch finishes it is unknown — not empty. Without this the grid said "No
    // products match your search." at a cashier who had not searched.
    if (inventory.isLoading && !inventory.hasLoaded) {
      return const SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    // A failed catalogue is not a search that found nothing. The banner above
    // carries the message and the Retry; the grid stays (the till's structure is
    // what the cashier expects) but says what actually happened.
    final catalogueEmpty =
        inventory.loadError != null && inventory.products.isEmpty;

    if (!_initialScannerFocused && !_showInlinePayment) {
      _initialScannerFocused = true;
      _restoreScannerFocus();
    }

    final browser = PosProductBrowser(
      products: products,
      emptyMessage: catalogueEmpty
          ? 'The product catalogue could not be loaded.'
          : 'No products match your search.',
      searchController: _scanController,
      searchFocusNode: _scanFocusNode,
      onSubmitted: (value) => _handleScan(context, value),
      onSearch: transaction.setQuery,
      onSelect: (product) => _addProduct(context, product),
      categories: transaction.categories,
      selectedCategory: transaction.selectedCategory,
      onCategorySelected: transaction.setCategory,
      stockLabelFor: (item) =>
          posMeasuredStockLabel(item, transaction.saleOptionsFor(item)),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final paying = _showInlinePayment && transaction.lines.isNotEmpty;
        final main = paying ? _paymentForm(context, transaction) : browser;
        // Wide enough for both: products and cart side by side, the cart at
        // a readable fixed width so the product grid takes what is left.
        if (constraints.maxWidth >= _sideBySideMinWidth) {
          final cartWidth = (constraints.maxWidth * 0.38).clamp(340.0, 440.0);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: main),
              const SizedBox(width: 18),
              SizedBox(
                width: cartWidth,
                child: PosTransactionCart(
                  onPayment: () => _pay(context),
                  onClear: () => _confirmClear(context),
                  onHold: () => _hold(context),
                  onChangeCustomer: () => _changeCustomer(context),
                  isPaying: paying,
                ),
              ),
            ],
          );
        }
        // At narrow widths checkout takes the cart bar's space too.
        if (paying) return main;
        // Otherwise the cart stays one tap away in a bar beneath the products.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: browser),
            const SizedBox(height: AppSpacing.md),
            PosCartBar(
              onViewCart: () => _openCartSheet(context),
              onPayment: () => _pay(context),
              onOpenOrder: () => _openOrderFlow(context),
            ),
          ],
        );
      },
    );
  }

  /// Below this till width the cart moves into [PosCartBar] and a sheet.
  static const double _sideBySideMinWidth = 840;

  /// The full cart on a narrow window. The sheet is a new route, outside this
  /// page's providers, so the sale's viewmodel is handed in explicitly.
  Future<void> _openCartSheet(BuildContext context) {
    final transaction = context.read<PosTransactionViewmodel>();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        void closeThen(VoidCallback action) {
          Navigator.of(sheetContext).pop();
          action();
        }

        return ChangeNotifierProvider<PosTransactionViewmodel>.value(
          value: transaction,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
              ),
              child: PosTransactionCart(
                onPayment: () => closeThen(() => _pay(context)),
                onClear: () => _confirmClear(
                  sheetContext,
                  onConfirmed: () => Navigator.of(sheetContext).pop(),
                ),
                onHold: () => closeThen(() => _hold(context)),
                onChangeCustomer: () => _changeCustomer(context),
              ),
            ),
          ),
        );
      },
    );
  }

  /// The manager's sales orders, rung at the till: the cashier picks a
  /// CONFIRMED/PARTIAL order, the till loads what is LEFT of it at the agreed
  /// prices, and Pay fulfils it into a receipt. Loading REPLACES the cart, so
  /// a non-empty cart asks first.
  Future<void> _openOrderFlow(BuildContext context) async {
    if (_transaction.lines.isNotEmpty && _transaction.openOrder == null) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AppDialog(
          icon: Icons.assignment_outlined,
          title: 'Open a sales order?',
          subtitle: 'The current cart is replaced',
          width: 440,
          content: const Text(
            'Opening an order loads its remaining lines and clears what is '
            'in the cart now.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep cart'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Open order'),
            ),
          ],
        ),
      );
      if (replace != true || !context.mounted) return;
    }
    await _transaction.loadOpenOrders();
    if (!context.mounted) return;
    final chosen = await showDialog<PosOpenOrder>(
      context: context,
      builder: (_) => PosOpenOrderDialog(
        orders: _transaction.openOrders,
        customerName: (id) => _transaction.customerNameFor(id) ?? 'Order',
        productName: (id) => _transaction.productNameFor(id) ?? 'Item $id',
        loadError: _transaction.ordersError,
        onRetry: () => _transaction.loadOpenOrders(),
      ),
    );
    if (chosen == null || !context.mounted) return;
    if (!chosen.lines.any((line) => line.remainingQty > 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That order has nothing left to ring.')),
      );
      return;
    }
    final count = await _transaction.loadOpenOrder(chosen);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Order ${chosen.number}: $count line(s) loaded at agreed prices.',
        ),
      ),
    );
  }

  /// Prompts the cashier before wiping the active cart so an accidental tap on
  /// Clear transaction does not discard materials already added.
  Future<void> _confirmClear(
    BuildContext dialogContext, {
    VoidCallback? onConfirmed,
  }) async {
    final count = _transaction.itemCount;
    if (count == 0) return;

    final confirmed = await showDialog<bool>(
      context: dialogContext,
      builder: (ctx) => AppDialog(
        icon: Icons.delete_sweep_outlined,
        title: 'Clear transaction?',
        subtitle: '$count ${count == 1 ? 'item' : 'items'} in the cart',
        width: 440,
        content: const Text(
          'Are you sure you want to clear this transaction? All materials '
          'added to the cart will be removed.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: AppColors.brandWhite,
            ),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) {
      _restoreScannerFocus();
      return;
    }
    _transaction.clear();
    onConfirmed?.call();
    _restoreScannerFocus();
  }

  /// Whether the shift actions must drop their labels to fit the header.
  ///
  /// Decided from the HEADER's width (the sidebar beside it may be the full
  /// panel or the rail), and from the labels as they will actually render:
  /// their text is measured in the current font and text scale. A fixed
  /// width cannot be right for both, and a guess from the window width let
  /// the full labels overflow the header (and squeeze the page title away)
  /// whenever the text ran wider than expected, e.g. at a larger text size.
  static bool _shiftActionsNarrow(BuildContext context, String float) {
    final room = ShellHeaderRoom.maybeOf(context);
    if (room == null) {
      return MediaQuery.sizeOf(context).width < AppBreakpoints.rail;
    }
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style;
    double textWidth(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final label =
        Theme.of(context).textTheme.labelLarge ?? const TextStyle(fontSize: 14);
    const chip = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
    // Around the text: each button 14 + 18 icon + 8 + 14, the chip 14 + 8 dot
    // + 8 + 14, two 12 px gaps, the shell's 48 px lock button.
    const chrome = 54 + 54 + 44 + 24 + 48;
    final actions =
        chrome +
        textWidth('Attach OR', label) +
        textWidth('Shift open · float $float', chip) +
        textWidth('Close shift', label);
    // Before the actions: the 12 px gap, the title's accent bar (13.5) and
    // room for the title itself.
    const titleRoom = 12 + 13.5 + 200;
    // The date pill joins the header from 1360 px with three or more actions.
    final datePill = room >= 1360 ? 200.0 : 0.0;
    return room < actions + titleRoom + datePill;
  }

  /// The header's shift chip and Close shift button.
  ///
  /// When the header is short of room the float drops out of the chip and the
  /// buttons keep only their icons, so the page title still has room. Each
  /// control decides inside the header (a Builder), where its width is known.
  List<Widget> _shiftActions(BuildContext context, ShiftViewmodel shift) {
    final current = shift.currentShift!;
    final float = formatPeso(current.openingFloat);
    return [
      Builder(
        builder: (context) {
          final narrow = _shiftActionsNarrow(context, float);
          return Tooltip(
            // Store-ops Phase 1: the customer came back with the slip and wants the
            // invoice number attached to it. Beside the shift actions because it is a
            // till errand, not part of ringing a basket.
            message: narrow
                ? 'Attach OR invoice'
                : 'Tag a sale with the paper OR invoice no.',
            child: TextButton.icon(
              key: const ValueKey('attach-or-button'),
              onPressed: () => openAttachOrDialog(context),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: AppColors.border),
                ),
              ),
              icon: const Icon(Icons.receipt_long_outlined, size: 18),
              label: narrow ? const SizedBox.shrink() : const Text('Attach OR'),
            ),
          );
        },
      ),
      const SizedBox(width: AppSpacing.md),
      Builder(
        builder: (context) {
          final narrow = _shiftActionsNarrow(context, float);
          return Tooltip(
            message: 'Opening float $float',
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: AppColors.successTint,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColors.successText,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    narrow ? 'Shift open' : 'Shift open · float $float',
                    style: const TextStyle(
                      color: AppColors.successText,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      const SizedBox(width: AppSpacing.md),
      Builder(
        builder: (context) {
          final narrow = _shiftActionsNarrow(context, float);
          return Tooltip(
            // Only the icon shows on a narrow window, so the name moves here.
            message: narrow
                ? 'Close shift'
                : 'Count the drawer and end the shift',
            child: TextButton.icon(
              onPressed: () => showShiftCloseDialog(context, shift),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: AppColors.border),
                ),
              ),
              icon: const Icon(Icons.lock_outline, size: 18),
              label: narrow
                  ? const SizedBox.shrink()
                  : const Text('Close shift'),
            ),
          );
        },
      ),
    ];
  }

  /// What a scanner just typed, end to end (decisions 13 + 17).
  ///
  /// The resolution (catalogue, then one server fallback) lives in the viewmodel;
  /// this only turns an outcome into an action or a sentence. A whole unit is
  /// added straight to the cart — a re-scan merges, which is the till's rhythm —
  /// while a measured unit (m, kg) opens the dialog on the SCANNED unit, so a
  /// beep cannot sell "1 m" by accident.
  Future<void> _handleScan(BuildContext context, String value) async {
    final transaction = context.read<PosTransactionViewmodel>();
    _scanController.clear();
    transaction.setQuery('');

    switch (await transaction.resolveScan(value)) {
      case ScanHit(:final item):
        if (item.isWhole) {
          final error = transaction.addLine(item, 1);
          if (error != null) _announce(context, error);
        } else {
          await _addProduct(context, item, initial: item);
        }
      case ScanArchived(:final code, :final productName):
        _announce(
          context,
          '`$code` belongs to $productName, which is archived',
        );
      case ScanOutOfStock(:final code, :final productName, :final unit):
        _announce(
          context,
          '`$code` is $productName ($unit), which is out of stock.',
        );
      case ScanNotFound(:final code):
        // An empty code is a scan of NOTHING (Enter on a blank field). It is not
        // an error, and "No product has code ``" reads as a broken screen, so
        // stay silent — nothing was looked up and nothing can be added.
        if (code.isNotEmpty) {
          _announce(context, 'No product has code `$code`');
        }
      case ScanError(:final message):
        _announce(context, message);
    }
    // Focus comes back last, on every outcome: the next beep must land in the
    // scan field even if the cashier tapped nothing.
    _restoreScannerFocus();
  }

  void _announce(BuildContext context, String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _restoreScannerFocus() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scanFocusNode.requestFocus();
    });
  }

  Future<void> _addProduct(
    BuildContext context,
    PosCatalogItem product, {
    PosCatalogItem? initial,
  }) async {
    final transaction = context.read<PosTransactionViewmodel>();
    final selection = await showDialog<PosSaleSelection>(
      context: context,
      builder: (_) => PosSaleQuantityDialog(
        product: product,
        options: transaction.saleOptionsFor(product),
        initial: initial,
      ),
    );
    if (selection == null || !context.mounted) {
      _restoreScannerFocus();
      return;
    }
    final error = transaction.addLine(selection.item, selection.quantity);
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
    _restoreScannerFocus();
  }

  /// Opens the customer picker and reports whether a **named** account is selected after it.
  ///
  /// Returns false when the cashier cancelled, or chose to keep the sale anonymous - both of
  /// which must submit NOTHING when the caller is the utang path.
  Future<bool> _pickCustomer(BuildContext context) async {
    final transaction = context.read<PosTransactionViewmodel>();
    await CustomerProfileStore.instance.ensureLoaded();
    await transaction.loadCustomers();
    if (!context.mounted) return false;

    final choice = await showDialog<PosCustomerSelection>(
      context: context,
      builder: (_) => PosCustomerPickerDialog(
        customers: transaction.customers,
        loadError: transaction.customersError,
        includeSavedProfiles: true,
        onManageCustomers: () {
          try {
            context.go(AppRoutes.posCustomers);
          } catch (_) {
            // Ignored in isolated widget tests without GoRouter.
          }
        },
        onCreate: (name, type) async {
          final error = await transaction.createAndSelectCustomer(
            name: name,
            type: type,
          );
          if (error != null) return (null, error);
          return (transaction.selectedCustomer, null);
        },
      ),
    );
    if (choice == null) return false;
    if (!context.mounted) return false;

    transaction.selectCustomer(choice.customer);
    // Load the new account's balance, and clear it for an anonymous sale.
    await transaction.loadLedgerForSelection();
    // A customer TYPED walk-in is anonymous as far as the server is concerned, so it cannot
    // be a utang payer. Reporting "not named" here is what stops the dialog promising a
    // receivable it will refuse.
    return !transaction.isAnonymousSelection;
  }

  /// Opens the customer picker, loading the list first.
  ///
  /// Loaded on open rather than at page start so the list is as current as the moment the
  /// cashier looks at it - a customer recorded on another terminal a minute ago should be
  /// pickable here, and the till is where that matters.
  Future<void> _changeCustomer(BuildContext context) async {
    await _pickCustomer(context);
    _restoreScannerFocus();
  }

  /// Parks the basket on the server without taking money (Phase 3).
  ///
  /// Two rules, both about what is on the server afterwards:
  ///
  /// * **The till is cleared ONLY after the hold is accepted.** The basket now
  ///   lives on the server, so keeping it here would let the same items be held
  ///   twice (or sold after being parked). A failure is the opposite case: the
  ///   basket was NOT parked, so clearing would lose the customer's order.
  /// * **The account is carried across.** A basket held for a named customer is
  ///   parked against that customer, so resuming it knows who owes what.
  Future<void> _hold(BuildContext context) async {
    final transaction = context.read<PosTransactionViewmodel>();
    final heldCarts = context.read<HeldCartViewmodel>();
    // A hold with no lines would park an empty basket that resumes to nothing.
    if (transaction.lines.isEmpty) return;

    final note = await showDialog<String>(
      context: context,
      builder: (_) => _HoldCartNoteDialog(
        itemCount: transaction.itemCount,
        total: transaction.total,
        customerLabel: transaction.customerLabel,
      ),
    );
    if (note == null || !context.mounted) {
      _restoreScannerFocus();
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final held = await heldCarts.holdCart(
      customerId: transaction.selectedCustomer?.id,
      notes: note,
      items: [
        for (final line in transaction.lines)
          HeldCartItem(
            // `id` is read-only on the server, so a fresh line has none yet.
            id: 0,
            // A VariantUOM id, the same unit contract as checkout - see
            // decision 06 section 2 and HeldCartItemSerializer.
            variantUom: line.variantUomId,
            qty: line.quantity,
            unitPrice: line.unitPrice,
            discount: line.discount,
            productName: line.productName,
            unitCode: line.unit,
          ),
      ],
    );
    if (!context.mounted) return;

    if (held == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(heldCarts.actionError ?? 'The cart could not be held.'),
        ),
      );
      _restoreScannerFocus();
      return;
    }

    transaction.clear();
    messenger.showSnackBar(const SnackBar(content: Text('Cart held')));
    _restoreScannerFocus();
  }

  void _pay(BuildContext context) {
    final transaction = context.read<PosTransactionViewmodel>();
    // A sale is one atomic server operation, so a double submit would be two sales.
    if (transaction.isSubmitting || _completingPayment) return;
    final error = transaction.validate();
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      _restoreScannerFocus();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _showInlinePayment = true);
  }

  PosPaymentDialog _paymentForm(
    BuildContext context,
    PosTransactionViewmodel transaction,
  ) {
    final settings = context.read<StoreSettingsViewmodel?>();
    return PosPaymentDialog(
      total: transaction.total,
      discountCapPercent:
          settings?.discountCapPercent ??
          StoreSettings.defaultDiscountCapPercent,
      customerIsNamed: !transaction.isAnonymousSelection,
      lockedDeliveryFee: transaction.isFulfillingOrder
          ? transaction.orderDeliveryFee
          : null,
      allowDiscount: !transaction.isFulfillingOrder,
      cart: transaction,
      tenderFees: settings?.settings.tenderFees ?? const [],
      onSubmit: (payment) {
        if (!_showInlinePayment) return;
        setState(() => _showInlinePayment = false);
        _completePayment(context, payment);
      },
      onCancel: () {
        setState(() => _showInlinePayment = false);
        _restoreScannerFocus();
      },
    );
  }

  bool _completingPayment = false;

  Future<void> _completePayment(
    BuildContext context,
    PosPaymentDetails payment,
  ) async {
    if (_completingPayment) return;
    _completingPayment = true;
    try {
      await _processPayment(context, payment);
    } catch (error, stack) {
      debugPrintStack(label: 'Unexpected checkout error', stackTrace: stack);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Check Sales Transactions before retrying this sale.'),
        ),
      );
      _restoreScannerFocus();
    } finally {
      _completingPayment = false;
    }
  }

  Future<void> _processPayment(
    BuildContext context,
    PosPaymentDetails payment,
  ) async {
    final transaction = context.read<PosTransactionViewmodel>();
    if (transaction.isSubmitting || transaction.lines.isEmpty) return;
    final vatRate =
        context.read<StoreSettingsViewmodel?>()?.vatRate ??
        StoreSettings.defaultVatRate;

    // What the customer actually owes: the gross less the discount the dialog
    // took, PLUS the delivery charge. The fee joins AFTER the discount and is
    // never discounted (decision 18), so an utang measured from this figure
    // carries the trip too. The server recomputes both; this is the till's
    // comparison only.
    final due =
        PosDiscountAmounts.forDiscount(
          transaction.total,
          payment.discount,
          lineDiscountAmount: transaction.lineDiscountTotal,
          neverDiscountedTotal: transaction.neverDiscountedTotal,
        ).net +
        (payment.delivery?.fee ?? 0) +
        // The order's agreed delivery fee, which the dialog showed and cannot edit.
        transaction.orderDeliveryFee;

    // Decision 06 section 4, extended by decision 14. An underpaid sale posts a receivable,
    // so it is confirmed BEFORE anything is submitted - and an ANONYMOUS one cannot post at
    // all (the server answers WALK_IN_CANNOT_OWE), so the cashier is given a route out rather
    // than a dead end. Nothing is submitted on any path out of here except the two that
    // explicitly say so.
    // A pending cheque is not money (decision 18): only what the drawer took can
    // pay the sale, so the utang check reads `paidNow`, never the tendered total.
    // An utang the cashier CHOSE (the Utang method) names its own customer, so
    // the "this will be unpaid" confirmation below is not asked again.
    if (payment.utang case final utang?) {
      final failed = await transaction.useUtangCustomer(
        name: utang.name,
        contact: utang.contact,
        address: utang.address,
      );
      if (!context.mounted) return;
      if (failed != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not record who owes it: $failed')),
        );
        _restoreScannerFocus();
        return;
      }
    } else if (payment.paidNow < due) {
      final choice = await showDialog<PosUnderpaymentChoice>(
        context: context,
        builder: (_) => PosUnderpaymentDialog(
          total: due,
          amountPaid: payment.paidNow,
          customerName: transaction.customerLabel,
          isAnonymous: transaction.isAnonymousSelection,
        ),
      );
      if (!context.mounted) return;

      // Dismissed, and "collect the full amount", both mean SUBMIT NOTHING. The cart stays
      // exactly as it was, which is only true because this function returns here.
      if (choice == null || choice == PosUnderpaymentChoice.collectFull) {
        _restoreScannerFocus();
        return;
      }

      // An anonymous sale cannot owe, so the customer is recorded first - and if the cashier
      // does not end up with a named account, nothing is submitted.
      if (choice == PosUnderpaymentChoice.nameCustomer) {
        final named = await _pickCustomer(context);
        if (!named || !context.mounted) {
          _restoreScannerFocus();
          return;
        }
      }
    }

    final messenger = ScaffoldMessenger.of(context);
    final heldCarts = context.read<HeldCartViewmodel>();
    final tenders = [
      for (final tender in payment.tenders)
        PosCheckoutPayment(
          method: tender.method.code,
          amountTendered: tender.amount,
          referenceNo: tender.reference,
          chequeNumber: tender.chequeNumber,
          bank: tender.bank,
          chequeDate: tender.chequeDate,
        ),
    ];
    var confirmed = await transaction.submit(
      tenders: tenders,
      discount: payment.discount,
      discountApprovalToken: payment.discountApprovalToken,
      vatRate: vatRate,
      delivery: payment.delivery,
    );

    // A refused or already-spent approval is the one submit failure the cashier can
    // fix on the spot: ask the manager again and resend the SAME sale once. Every
    // other refusal keeps the cart and lets them correct it (decision 06 section 3).
    if (!confirmed &&
        transaction.submitErrorCode == 'DISCOUNT_APPROVAL_INVALID' &&
        (payment.discount != null || transaction.hasLineDiscount)) {
      if (!context.mounted) return;
      // The server measures line + sale discounts together, so the till asks again for
      // the SAME combined percent it was refused.
      final asked = PosDiscountAmounts.forDiscount(
        transaction.total,
        payment.discount,
        lineDiscountAmount: transaction.lineDiscountTotal,
        neverDiscountedTotal: transaction.neverDiscountedTotal,
      );
      final token = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PosDiscountApprovalDialog(
          percent: asked.percentOfGross,
          reason: payment.discount?.reason ?? transaction.lineDiscountReasons,
        ),
      );
      if (!context.mounted) return;
      if (token != null) {
        confirmed = await transaction.submit(
          tenders: tenders,
          discount: payment.discount,
          discountApprovalToken: token,
          vatRate: vatRate,
          delivery: payment.delivery,
        );
        if (!context.mounted) return;
      }
    }
    if (!context.mounted) return;

    if (!confirmed) {
      // The cart is deliberately untouched. `process_sale` runs in one
      // `transaction.atomic()`, so a rejected sale rolled back wholesale - the stock
      // is unchanged and the cashier can correct the basket and retry.
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            transaction.submitError ?? 'The sale could not be completed.',
          ),
        ),
      );
      _restoreScannerFocus();
      return;
    }

    // A sale that removed a parked cart must not leave it in the Held transactions
    // list: a row the server no longer holds invites the cashier to resume a basket
    // that has already been sold.
    final completedCartId = transaction.takeCompletedHeldCartId();
    if (completedCartId != null) {
      heldCarts.forgetCart(completedCartId);
    }

    // The sale took stock out of the batches, so the catalogue the product
    // cards read is stale by exactly this basket. Reload it now, BEFORE the
    // receipt, and without waiting for it: the dimmed card behind the dialog
    // was still claiming the pre-sale count ("100 pc in stock" over a batch the
    // server held at 99) until the cashier started a new transaction (QA wave
    // 3b). The receipt stays instant — it is the proof of the sale, not a
    // catalogue refresh.
    unawaited(context.read<InventoryViewmodel>().load());

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PosReceiptDialog(receipt: transaction.receipts.first),
    );
    // Shown AFTER the receipt so it is not buried under the dialog. The sale is
    // written either way; this names the parked cart the cashier must still void.
    final cleanupError = transaction.heldCartCleanupError;
    if (cleanupError != null && context.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(cleanupError)));
    }
    _restoreScannerFocus();
  }
}

/// The shift gate: no open shift, no till.
///
/// The opening float is required because it is the only number the Z-reading
/// cannot reconstruct — every other figure comes from the shift's own sales.
/// The FIELD and the open call come from [PosOpeningFloatForm], shared with the
/// Shifts tab's dialog: two copies of "count the drawer" would eventually
/// disagree about what a valid float is.
class _OpenShiftGate extends StatelessWidget {
  const _OpenShiftGate();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          padding: const EdgeInsets.all(AppSpacing.xl),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(AppSpacing.sm),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Open a shift to start selling',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                'Every sale is counted in a shift. Count the cash in the '
                'drawer and enter it as the opening float.',
              ),
              const SizedBox(height: AppSpacing.lg),
              // No onOpened: the opened shift arrives through the viewmodel,
              // and the till rebuilds into the sale screen on its own.
              const PosOpeningFloatForm(),
            ],
          ),
        ),
      ),
    );
  }
}

class _HoldCartNoteDialog extends StatefulWidget {
  const _HoldCartNoteDialog({
    required this.itemCount,
    required this.total,
    required this.customerLabel,
  });

  final int itemCount;
  final double total;
  final String customerLabel;

  @override
  State<_HoldCartNoteDialog> createState() => _HoldCartNoteDialogState();
}

class _HoldCartNoteDialogState extends State<_HoldCartNoteDialog> {
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Hold transaction'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Park this basket (${widget.itemCount} item${widget.itemCount == 1 ? "" : "s"} · ${formatPeso(widget.total)}) for ${widget.customerLabel}.',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('hold-cart-note-input'),
                controller: _noteController,
                autofocus: true,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'Note / identifier (optional)',
                  hintText: 'e.g. Getting cash from car, red pickup truck',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const ValueKey('hold-cart-confirm-button'),
          onPressed: () =>
              Navigator.of(context).pop(_noteController.text.trim()),
          icon: const Icon(Icons.pause_circle_outline, size: 18),
          label: const Text('Hold basket'),
        ),
      ],
    );
  }
}
