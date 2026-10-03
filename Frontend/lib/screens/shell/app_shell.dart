import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_controller.dart';
import '../../core/api_client.dart';
import '../../core/formatters.dart';
import '../../core/plan_catalog.dart';
import '../../experimental/experimental_registry.dart';
import '../../offline/local_database.dart';
import '../../models/entity_catalog.dart';
import '../../services/app_update_service.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/app_search_field.dart';
import '../../widgets/feedback.dart';
import '../../widgets/keyboard_shortcuts.dart';
import '../../widgets/entity_form_dialog.dart';
import '../../widgets/product_wizard_dialog.dart';
import '../../widgets/sync_queue_dialog.dart';
import '../dashboard_screen.dart';
import '../categories_screen.dart';
import '../entity_screen.dart';
import '../kits_screen.dart';
import '../marketplace_calculator_screen.dart';
import '../notification_center_screen.dart';
import '../production_screen.dart';
import '../products_screen.dart';
import '../quotes_screen.dart';
import '../reports_screen.dart';
import '../sales_screen.dart';
import '../saas_dashboard_screen.dart';
import '../saas_panel_screen.dart';
import '../settings_screen.dart';
import '../supplies_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  // No celular, o ponto de entrada é o menu visual. As telas são abertas a
  // partir dele e o botão físico Voltar retorna para cá.
  int _selected = -1;
  int? _shownUpdateCode;
  List<ExperimentalOption> _experimental = const [];

  Future<void> _loadExperimental() async {
    final options = await loadExperimentalOptions(widget.controller.api);
    if (mounted) setState(() => _experimental = options);
  }

  Widget _animatedContent(Widget child) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 160),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (current, animation) {
      final position = Tween<Offset>(
        begin: const Offset(0.012, 0.018),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: animation,
        child: SlideTransition(position: position, child: current),
      );
    },
    child: child,
  );

  @override
  void initState() {
    super.initState();
    _loadExperimental();
    widget.controller.notifications.addListener(_notificationSelected);
    widget.controller.updates.addListener(_updateChanged);
    _updateChanged();
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller.notifications != widget.controller.notifications) {
      oldWidget.controller.notifications.removeListener(_notificationSelected);
      widget.controller.notifications.addListener(_notificationSelected);
    }
    if (oldWidget.controller.updates != widget.controller.updates) {
      oldWidget.controller.updates.removeListener(_updateChanged);
      widget.controller.updates.addListener(_updateChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.notifications.removeListener(_notificationSelected);
    widget.controller.updates.removeListener(_updateChanged);
    super.dispose();
  }

  void _updateChanged() {
    final updates = widget.controller.updates;
    final info = updates.available;
    if (!mounted ||
        info == null ||
        !updates.hasUpdate ||
        _shownUpdateCode == info.versionCode ||
        (updates.phase != AppUpdatePhase.available &&
            updates.phase != AppUpdatePhase.ready)) {
      return;
    }
    _shownUpdateCode = info.versionCode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showUpdateDialog();
    });
  }

  Future<void> _showUpdateDialog() async {
    final updates = widget.controller.updates;
    final info = updates.available;
    if (info == null || !mounted) return;
    final blockOnline = updates.mandatory;
    await showDialog<void>(
      context: context,
      barrierDismissible: !blockOnline,
      builder: (context) => PopScope(
        canPop: !blockOnline,
        child: AlertDialog(
          icon: Icon(
            blockOnline
                ? Icons.system_security_update_warning_outlined
                : Icons.system_update_alt_outlined,
          ),
          title: Text(
            blockOnline ? 'Atualização necessária' : 'Nova versão disponível',
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Versão atual: ${updates.installedVersion}\nNova versão: ${info.versionName}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (blockOnline) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Esta versão não é mais compatível. Atualize o aplicativo '
                    'para continuar usando o Gabiru System.',
                  ),
                ],
                if (info.releaseNotes.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Novidades',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 5),
                  ...info.releaseNotes.map((note) => Text('• $note')),
                ],
              ],
            ),
          ),
          actions: [
            if (!blockOnline)
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Depois'),
              ),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                if (updates.phase == AppUpdatePhase.ready) {
                  updates.install();
                } else {
                  updates.download();
                }
              },
              icon: Icon(
                updates.phase == AppUpdatePhase.ready
                    ? Icons.install_mobile_outlined
                    : Icons.download_outlined,
              ),
              label: Text(
                updates.phase == AppUpdatePhase.ready
                    ? 'Instalar atualização'
                    : 'Atualizar agora',
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _notificationSelected() {
    final payload = widget.controller.notifications.takePendingPayload();
    if (payload == null || !mounted) return;
    try {
      final value = Map<String, dynamic>.from(jsonDecode(payload) as Map);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _openRelated(
            value['entity']?.toString() ?? '',
            value['id']?.toString(),
          );
        }
      });
    } catch (_) {
      _selectLabel('Notificações');
    }
  }

  List<_NavItem> get _items {
    final api = widget.controller.api;
    final items = <_NavItem>[
      _NavItem(
        'Início',
        'Dashboard',
        Icons.dashboard_outlined,
        () => DashboardScreen(
          api: api,
          companyName:
              widget.controller.company?['name']?.toString() ?? 'sua empresa',
        ),
      ),
      _NavItem(
        'Início',
        'Notificações',
        Icons.notifications_outlined,
        () => NotificationCenterScreen(
          service: widget.controller.notifications,
          onOpenRelated: _openRelated,
        ),
      ),
      _NavItem(
        'Cadastros',
        'Clientes',
        EntityCatalog.clients.icon,
        () => EntityScreen(api: api, config: EntityCatalog.clients),
      ),
      _NavItem(
        'Produção',
        'Produtos',
        EntityCatalog.products.icon,
        () => ProductsScreen(
          api: api,
          onOpenCategories: () => _selectLabel('Categorias'),
        ),
      ),
      _NavItem(
        'Produção',
        'Kits',
        EntityCatalog.kits.icon,
        () => KitsScreen(api: api),
        feature: PlanFeature.kits,
      ),
      _NavItem(
        'Cadastros',
        'Categorias',
        EntityCatalog.categories.icon,
        () => CategoriesScreen(api: api),
      ),
      _NavItem(
        'Cadastros',
        'Equipamentos',
        EntityCatalog.equipments.icon,
        () => EntityScreen(api: api, config: EntityCatalog.equipments),
      ),
      _NavItem(
        'Cadastros',
        'Insumos e Estoque',
        EntityCatalog.supplies.icon,
        () => SuppliesScreen(api: api),
      ),
      _NavItem(
        'Produção',
        'Ordens de Produção',
        EntityCatalog.orders.icon,
        () => ProductionScreen(api: api),
        feature: PlanFeature.production,
      ),
      _NavItem(
        'Produção',
        'Orçamentos',
        EntityCatalog.quotes.icon,
        () => QuotesScreen(api: api),
      ),
      _NavItem(
        'Produção',
        'Pedidos',
        EntityCatalog.customerOrders.icon,
        () => EntityScreen(api: api, config: EntityCatalog.customerOrders),
        feature: PlanFeature.orders,
      ),
      _NavItem(
        'Cadastros',
        'Vendedores',
        EntityCatalog.vendors.icon,
        () => EntityScreen(api: api, config: EntityCatalog.vendors),
        feature: PlanFeature.vendors,
      ),
      _NavItem(
        'Gestão',
        'Marketplace',
        Icons.calculate_outlined,
        () => MarketplaceCalculatorScreen(api: api),
        feature: PlanFeature.marketplace,
      ),
      _NavItem(
        'Gestão',
        'Financeiro',
        EntityCatalog.financial.icon,
        // Financeiro agora concentra a visão comercial. Os lançamentos
        // avulsos deixam de aparecer como uma área paralela no menu.
        () => SalesScreen(api: api),
        feature: PlanFeature.financial,
      ),
      _NavItem(
        'Insumos e Estoque',
        'Estoque',
        EntityCatalog.inventory.icon,
        () => EntityScreen(api: api, config: EntityCatalog.inventory),
      ),
      _NavItem(
        'Gestão',
        'Lista de Compras',
        EntityCatalog.shoppingList.icon,
        () => EntityScreen(api: api, config: EntityCatalog.shoppingList),
      ),
      _NavItem(
        'Gestão',
        'Relatórios',
        Icons.bar_chart_outlined,
        () => ReportsScreen(api: api),
        feature: PlanFeature.reports,
      ),
      _NavItem(
        'Gestão',
        'Auditoria',
        EntityCatalog.audit.icon,
        () => EntityScreen(api: api, config: EntityCatalog.audit),
        feature: PlanFeature.audit,
      ),
    ];

    if (widget.controller.isSaasOwner) {
      items.addAll([
        _NavItem(
          'Sistema',
          'Dashboard SaaS',
          Icons.trending_up,
          () => SaasDashboardScreen(api: api),
        ),
        _NavItem(
          'Sistema',
          'Painel SaaS',
          Icons.business_outlined,
          () => SaasPanelScreen(api: api),
        ),
      ]);
    }
    items.add(
      _NavItem(
        'Sistema',
        'Configurações',
        Icons.settings_outlined,
        () => SettingsScreen(controller: widget.controller),
      ),
    );
    final permitted = items
        .where(
          (item) =>
              item.feature == null ||
              widget.controller.canUsePlanFeature(item.feature!),
        )
        .toList();
    permitted.addAll(
      _experimental.map(
        (option) => _NavItem(
          'Opções em desenvolvimento',
          option.label,
          option.icon,
          option.builder,
        ),
      ),
    );
    const groupOrder = [
      'Início',
      'Produção',
      'Cadastros',
      'Insumos e Estoque',
      'Gestão',
      'Sistema',
      'Opções em desenvolvimento',
    ];
    return [
      for (final group in groupOrder)
        ...permitted.where((item) => item.group == group),
    ];
  }

  void _select(int index, {bool closeDrawer = false}) {
    setState(() => _selected = index);
    if (closeDrawer) Navigator.pop(context);
  }

  void _openMobileMenu() => setState(() => _selected = -1);

  void _selectLabel(String label) {
    final index = _items.indexWhere((item) => item.label == label);
    if (index >= 0) _select(index);
  }

  void _openRelated(String entity, String? id) {
    final label = switch (entity) {
      'CustomerOrder' => 'Pedidos',
      'Order' || 'ProductionOrder' => 'Ordens de Produção',
      'Client' => 'Clientes',
      'Product' => 'Produtos',
      'ProductKit' => 'Kits',
      'Quote' => 'Orçamentos',
      'Equipment' || 'Printer' || 'MaintenanceTask' => 'Equipamentos',
      'Supply' || 'Filament' => 'Insumos',
      'Sale' => 'Vendas',
      _ => 'Notificações',
    };
    _selectLabel(label);
  }

  void _openSearch() {
    showDialog<void>(
      context: context,
      builder: (_) => _GlobalSearchDialog(
        controller: widget.controller,
        onSelected: (type) {
          final label = switch (type) {
            'Cliente' => 'Clientes',
            'Produto' => 'Produtos',
            'Kit' => 'Kits',
            'Pedido' => 'Pedidos',
            'Ordem' => 'Ordens de Produção',
            'Orçamento' => 'Orçamentos',
            'Insumo' => 'Insumos',
            'Equipamento' => 'Equipamentos',
            'Financeiro' => 'Financeiro',
            'Vendedor' => 'Vendedores',
            _ => 'Dashboard',
          };
          final index = _items.indexWhere((item) => item.label == label);
          if (index >= 0) _select(index);
        },
      ),
    );
  }

  Future<void> _openQuickAdd() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Ações rápidas',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    child: Icon(Icons.inventory_2_outlined, size: 18),
                  ),
                  title: const Text('Novo Produto'),
                  onTap: () => Navigator.pop(context, 'product'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.indigo,
                    foregroundColor: Colors.white,
                    child: Icon(Icons.inventory_outlined, size: 18),
                  ),
                  title: const Text('Novo Kit'),
                  onTap: () => Navigator.pop(context, 'kit'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.purple,
                    foregroundColor: Colors.white,
                    child: Icon(Icons.layers_outlined, size: 18),
                  ),
                  title: const Text('Novo Insumo'),
                  onTap: () => Navigator.pop(context, 'supply'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.teal,
                    foregroundColor: Colors.white,
                    child: Icon(
                      Icons.shopping_cart_checkout_outlined,
                      size: 18,
                    ),
                  ),
                  title: const Text('Novo Item de Compra'),
                  onTap: () => Navigator.pop(context, 'shopping_list'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    child: Icon(Icons.people_outline, size: 18),
                  ),
                  title: const Text('Novo Cliente'),
                  onTap: () => Navigator.pop(context, 'client'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.orange,
                    foregroundColor: Colors.white,
                    child: Icon(Icons.receipt_long_outlined, size: 18),
                  ),
                  title: const Text('Novo Pedido'),
                  onTap: () => Navigator.pop(context, 'customer_order'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    try {
      if (action == 'kit') {
        final products = await widget.controller.api.list('Product');
        if (!mounted) return;
        if (products.isEmpty) {
          showError(context, 'Cadastre pelo menos um produto antes do kit.');
          return;
        }
        final values = await ProductKitDialog.show(context, products: products);
        if (values == null || !mounted) return;
        await widget.controller.api.createEntity('ProductKit', values);
        if (mounted) showSuccess(context, 'Kit cadastrado com sucesso.');
        return;
      }
      if (action == 'client' ||
          action == 'supply' ||
          action == 'shopping_list' ||
          action == 'customer_order') {
        final config = action == 'client'
            ? EntityCatalog.clients
            : action == 'supply'
            ? EntityCatalog.supplies
            : action == 'shopping_list'
            ? EntityCatalog.shoppingList
            : EntityCatalog.customerOrders;
        final values = await EntityFormDialog.show(context, config);
        if (values == null || !mounted) return;
        await widget.controller.api.createEntity(config.entity, values);
        if (mounted) {
          showSuccess(
            context,
            '${action == 'client'
                ? 'Cliente'
                : action == 'supply'
                ? 'Insumo'
                : action == 'shopping_list'
                ? 'Item de compra'
                : 'Pedido'} cadastrado com sucesso.',
          );
        }
        return;
      }
      final result = await Future.wait([
        widget.controller.api.list('Category'),
        widget.controller.api.list('Equipment'),
        widget.controller.api.list('Supply'),
        widget.controller.api.list('MarketplaceFee'),
      ]);
      if (!mounted) return;
      final values = await ProductWizardDialog.show(
        context,
        api: widget.controller.api,
        categories: result[0],
        equipments: result[1],
        supplies: result[2],
        marketplaceFees: result[3],
        company: widget.controller.company ?? const {},
      );
      if (values == null || !mounted) return;
      await widget.controller.api.createEntity('Product', values);
      if (mounted) showSuccess(context, 'Produto cadastrado com sucesso.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (_selected >= items.length) _selected = -1;
    final selected = _selected >= 0 ? items[_selected] : null;
    final content = KeyedSubtree(
      key: selected == null
          ? const ValueKey('mobile-start-menu')
          : ValueKey('${selected.group}-${selected.label}'),
      child:
          selected?.builder() ??
          _MobileStartMenu(
            items: items,
            onSelect: _select,
            companyName:
                widget.controller.company?['name']?.toString() ?? 'Gabiru',
          ),
    );

    final shell = LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 1024;
        final compactMobile = constraints.maxWidth < 480;
        if (desktop) {
          final desktopSelected = _selected < 0 ? 0 : _selected;
          final desktopItem = items[desktopSelected];
          return Scaffold(
            body: Row(
              children: [
                SizedBox(
                  width: 256,
                  child: _Sidebar(
                    items: items,
                    selected: desktopSelected,
                    onSelect: _select,
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      _Topbar(
                        controller: widget.controller,
                        onSearch: _openSearch,
                        onNotifications: () => _selectLabel('Notificações'),
                        onKeyboardHelp: () =>
                            showKeyboardShortcutsDialog(context),
                      ),
                      Expanded(
                        child: _selected < 0
                            ? _animatedContent(
                                KeyedSubtree(
                                  key: ValueKey(
                                    '${desktopItem.group}-${desktopItem.label}',
                                  ),
                                  child: desktopItem.builder(),
                                ),
                              )
                            : _animatedContent(content),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          bottomNavigationBar: _MobileNavigationBar(
            selectedLabel: selected?.label,
            onSelect: _selectLabel,
          ),
          appBar: AppBar(
            leading: selected == null
                ? null
                : IconButton(
                    tooltip: 'Voltar ao menu',
                    onPressed: _openMobileMenu,
                    icon: const Icon(Icons.arrow_back),
                  ),
            title: Text(selected?.label ?? 'Menu'),
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1),
            ),
            actions: [
              if (selected != null && _showQuickAdd(selected.label))
                IconButton(
                  onPressed: _openQuickAdd,
                  tooltip: 'Novo cadastro',
                  icon: const Icon(Icons.add_circle_outline),
                ),
              _SyncStatusButton(api: widget.controller.api),
              _NotificationButton(
                controller: widget.controller,
                onPressed: () => _selectLabel('Notificações'),
              ),
              if (!compactMobile) ...[
                IconButton(
                  onPressed: _openSearch,
                  tooltip: 'Busca global',
                  icon: const Icon(Icons.search, size: 21),
                ),
                IconButton(
                  onPressed: () => widget.controller.toggleTheme(
                    !widget.controller.darkMode,
                  ),
                  tooltip: 'Alternar tema',
                  icon: Icon(
                    widget.controller.darkMode
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    size: 21,
                  ),
                ),
              ] else
                PopupMenuButton<String>(
                  tooltip: 'Mais ações',
                  icon: const Icon(Icons.more_vert),
                  onSelected: (value) {
                    if (value == 'search') _openSearch();
                    if (value == 'theme') {
                      widget.controller.toggleTheme(
                        !widget.controller.darkMode,
                      );
                    }
                    if (value == 'shortcuts') {
                      showKeyboardShortcutsDialog(context);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'search',
                      child: _MobileActionMenuItem(
                        icon: Icons.search,
                        label: 'Buscar',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'theme',
                      child: _MobileActionMenuItem(
                        icon: Icons.brightness_6_outlined,
                        label: 'Alternar tema',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'shortcuts',
                      child: _MobileActionMenuItem(
                        icon: Icons.keyboard_outlined,
                        label: 'Atalhos de teclado',
                      ),
                    ),
                  ],
                ),
              _UserMenu(controller: widget.controller, compact: true),
              const SizedBox(width: 8),
            ],
          ),
          drawer: Drawer(
            width: 256,
            shape: const RoundedRectangleBorder(),
            child: SafeArea(
              child: _Sidebar(
                items: items,
                selected: _selected < 0 ? 0 : _selected,
                onSelect: (index) => _select(index, closeDrawer: true),
              ),
            ),
          ),
          body: _animatedContent(content),
        );
      },
    );
    return PopScope(
      canPop: _selected < 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selected >= 0) _openMobileMenu();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              _openSearch,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
              _openSearch,
          if (selected != null && _showQuickAdd(selected.label)) ...{
            const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
                _openQuickAdd(),
            const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () =>
                _openQuickAdd(),
          },
          const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
              _selectLabel('Configurações'),
          const SingleActivator(LogicalKeyboardKey.comma, meta: true): () =>
              _selectLabel('Configurações'),
          const SingleActivator(LogicalKeyboardKey.f1): () =>
              showKeyboardShortcutsDialog(context),
        },
        child: Focus(autofocus: true, child: shell),
      ),
    );
  }

  bool _showQuickAdd(String label) =>
      !_experimental.any((option) => option.label == label) &&
      !const {
        'Dashboard',
        'Dashboard SaaS',
        'Notificações',
        'Configurações',
        'Auditoria',
        'Relatórios',
      }.contains(label);
}

class _NavItem {
  const _NavItem(
    this.group,
    this.label,
    this.icon,
    this.builder, {
    this.feature,
  });

  final String group;
  final String label;
  final IconData icon;
  final Widget Function() builder;
  final String? feature;
}

class _MobileStartMenu extends StatelessWidget {
  const _MobileStartMenu({
    required this.items,
    required this.onSelect,
    required this.companyName,
  });

  final List<_NavItem> items;
  final ValueChanged<int> onSelect;
  final String companyName;

  static const _shortcuts = [
    ('Dashboard', 'Início', Icons.dashboard_outlined),
    ('Produtos', 'Produção', Icons.precision_manufacturing_outlined),
    ('Financeiro', 'Financeiro', Icons.account_balance_wallet_outlined),
    ('Clientes', 'Clientes', Icons.people_outline),
    ('Insumos e Estoque', 'Insumos', Icons.inventory_2_outlined),
    ('Pedidos', 'Pedidos', Icons.shopping_bag_outlined),
    ('Orçamentos', 'Orçamentos', Icons.request_quote_outlined),
    ('Lista de Compras', 'Compras', Icons.shopping_cart_outlined),
    ('Configurações', 'Sistema', Icons.settings_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
        children: [
          Text(
            'Olá, $companyName',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            'O que você deseja organizar hoje?',
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          Text(
            'Acesso rápido',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _QuickMenuRow(
                  icon: Icons.add_chart_outlined,
                  label: 'Novo orçamento',
                  onTap: () => _selectByLabel('Orçamentos'),
                ),
                const Divider(height: 1),
                _QuickMenuRow(
                  icon: Icons.inventory_2_outlined,
                  label: 'Cadastrar produto',
                  onTap: () => _selectByLabel('Produtos'),
                ),
                const Divider(height: 1),
                _QuickMenuRow(
                  icon: Icons.person_add_alt_1_outlined,
                  label: 'Cadastrar cliente',
                  onTap: () => _selectByLabel('Clientes'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Text(
            'Organizar por área',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 1.34,
            ),
            itemCount: _shortcuts.length,
            itemBuilder: (context, index) {
              final shortcut = _shortcuts[index];
              final itemIndex = items.indexWhere(
                (item) => item.label == shortcut.$1,
              );
              if (itemIndex < 0) return const SizedBox.shrink();
              return _StartMenuCard(
                label: shortcut.$2,
                icon: shortcut.$3,
                accent: scheme.primary,
                surface: dark
                    ? scheme.surfaceContainerHighest
                    : scheme.primaryContainer.withValues(alpha: .34),
                onTap: shortcut.$1 == 'Produtos'
                    ? () => _openProductionMenu(context)
                    : () => onSelect(itemIndex),
              );
            },
          ),
        ],
      ),
    );
  }

  void _selectByLabel(String label) {
    final index = items.indexWhere((item) => item.label == label);
    if (index >= 0) onSelect(index);
  }

  void _openProductionMenu(BuildContext context) {
    final productionItems = items
        .asMap()
        .entries
        .where((entry) => entry.value.group == 'Produção')
        .toList();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Produção',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Escolha o que deseja gerenciar.',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              ...productionItems.map(
                (entry) => ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(
                    entry.value.icon,
                    color: Theme.of(sheetContext).colorScheme.primary,
                  ),
                  title: Text(entry.value.label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    onSelect(entry.key);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StartMenuCard extends StatelessWidget {
  const _StartMenuCard({
    required this.label,
    required this.icon,
    required this.accent,
    required this.surface,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final Color surface;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: surface,
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: accent.withValues(alpha: .14),
              foregroundColor: accent,
              child: Icon(icon, size: 24),
            ),
            const SizedBox(height: 9),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    ),
  );
}

class _QuickMenuRow extends StatelessWidget {
  const _QuickMenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}

class _MobileNavigationBar extends StatelessWidget {
  const _MobileNavigationBar({
    required this.selectedLabel,
    required this.onSelect,
  });

  final String? selectedLabel;
  final ValueChanged<String> onSelect;

  static const _labels = [
    'Dashboard',
    'Produtos',
    'Financeiro',
    'Clientes',
    'Configurações',
  ];

  int get _selectedIndex {
    if (selectedLabel == null) return 0;
    if (const {
      'Produtos',
      'Kits',
      'Pedidos',
      'Ordens de Produção',
      'Orçamentos',
    }.contains(selectedLabel)) {
      return 1;
    }
    final index = _labels.indexOf(selectedLabel!);
    return index < 0 ? 4 : index;
  }

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).colorScheme.surfaceContainer;
    // Em Android com navegação por gestos, a área segura inferior é desenhada
    // pelo Flutter. Mantê-la no mesmo Container evita a faixa branca abaixo.
    return Container(
      color: background,
      child: SafeArea(
        top: false,
        child: NavigationBar(
          backgroundColor: background,
          selectedIndex: _selectedIndex,
          onDestinationSelected: (index) => onSelect(_labels[index]),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Início',
            ),
            NavigationDestination(
              icon: Icon(Icons.precision_manufacturing_outlined),
              selectedIcon: Icon(Icons.precision_manufacturing),
              label: 'Produção',
            ),
            NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: Icon(Icons.account_balance_wallet),
              label: 'Financeiro',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline),
              selectedIcon: Icon(Icons.people),
              label: 'Clientes',
            ),
            NavigationDestination(
              icon: Icon(Icons.more_horiz),
              selectedIcon: Icon(Icons.more),
              label: 'Mais',
            ),
          ],
        ),
      ),
    );
  }
}

class _Sidebar extends StatefulWidget {
  const _Sidebar({
    required this.items,
    required this.selected,
    required this.onSelect,
  });

  final List<_NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  late final Set<String> _expandedGroups;

  @override
  void initState() {
    super.initState();
    _expandedGroups = {'Início', widget.items[widget.selected].group};
  }

  @override
  void didUpdateWidget(covariant _Sidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.isNotEmpty && widget.selected < widget.items.length) {
      _expandedGroups.add(widget.items[widget.selected].group);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final groups = <String, List<_SidebarEntry>>{};
    for (var index = 0; index < widget.items.length; index++) {
      final item = widget.items[index];
      groups
          .putIfAbsent(item.group, () => [])
          .add(_SidebarEntry(index: index, item: item));
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF181A1F) : const Color(0xFFFAFAFA),
        border: Border(
          right: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(
            height: 64,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: BrandLogo(height: 48),
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
              children: groups.entries.map((entry) {
                final group = entry.key;
                final entries = entry.value;
                final expanded = _expandedGroups.contains(group);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: Colors.transparent,
                    child: Theme(
                      data: Theme.of(context).copyWith(
                        dividerColor: Colors.transparent,
                        splashColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                      ),
                      child: ExpansionTile(
                        key: ValueKey('sidebar-group-$group-$expanded'),
                        initiallyExpanded: expanded,
                        maintainState: true,
                        dense: true,
                        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                        childrenPadding: EdgeInsets.zero,
                        leading: Icon(_groupIcon(group), size: 18),
                        title: Text(
                          group,
                          style: const TextStyle(
                            fontSize: 12,
                            letterSpacing: .35,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        onExpansionChanged: (value) => setState(() {
                          if (value) {
                            _expandedGroups.add(group);
                          } else {
                            _expandedGroups.remove(group);
                          }
                        }),
                        children: entries.map((entry) {
                          final item = entry.item;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Material(
                              color: Colors.transparent,
                              child: ListTile(
                                contentPadding: const EdgeInsets.only(
                                  left: 20,
                                  right: 12,
                                ),
                                selected: entry.index == widget.selected,
                                leading: Icon(item.icon, size: 18),
                                horizontalTitleGap: 12,
                                title: Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                onTap: () => widget.onSelect(entry.index),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  IconData _groupIcon(String group) => switch (group) {
    'Opções em desenvolvimento' => Icons.science_outlined,
    'Início' => Icons.home_outlined,
    'Produção' => Icons.precision_manufacturing_outlined,
    'Cadastros' => Icons.library_add_outlined,
    'Insumos e Estoque' => Icons.warehouse_outlined,
    'Gestão' => Icons.insights_outlined,
    'Sistema' => Icons.settings_suggest_outlined,
    _ => Icons.folder_outlined,
  };
}

class _MobileActionMenuItem extends StatelessWidget {
  const _MobileActionMenuItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [Icon(icon, size: 18), const SizedBox(width: 10), Text(label)],
  );
}

class _SidebarEntry {
  const _SidebarEntry({required this.index, required this.item});

  final int index;
  final _NavItem item;
}

class _Topbar extends StatelessWidget {
  const _Topbar({
    required this.controller,
    required this.onSearch,
    required this.onNotifications,
    required this.onKeyboardHelp,
  });

  final AppController controller;
  final VoidCallback onSearch;
  final VoidCallback onNotifications;
  final VoidCallback onKeyboardHelp;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF1B1D22)
        : const Color(0xFFF5F5F5);
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: .94),
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 448),
            child: InkWell(
              onTap: onSearch,
              borderRadius: BorderRadius.circular(8),
              child: IgnorePointer(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Buscar cliente, pedido, ordem ou produto...',
                    prefixIcon: const Icon(Icons.search, size: 19),
                    fillColor: muted,
                  ),
                ),
              ),
            ),
          ),
          const Spacer(),
          _SyncStatusButton(api: controller.api),
          const SizedBox(width: 4),
          _NotificationButton(
            controller: controller,
            onPressed: onNotifications,
          ),
          const SizedBox(width: 4),
          IconButton(
            onPressed: onKeyboardHelp,
            tooltip: 'Atalhos de teclado (F1)',
            icon: const Icon(Icons.keyboard_outlined, size: 20),
          ),
          const SizedBox(width: 4),
          IconButton(
            onPressed: () => controller.toggleTheme(!controller.darkMode),
            tooltip: 'Alternar tema',
            icon: Icon(
              controller.darkMode
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              size: 20,
            ),
          ),
          const SizedBox(width: 4),
          _UserMenu(controller: controller),
        ],
      ),
    );
  }
}

class _NotificationButton extends StatelessWidget {
  const _NotificationButton({
    required this.controller,
    required this.onPressed,
  });

  final AppController controller;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller.notifications,
    builder: (context, _) {
      final unread = controller.notifications.unreadCount;
      return Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: IconButton(
          onPressed: onPressed,
          tooltip: unread == 0
              ? 'Notificações'
              : '$unread notificação(ões) não lida(s)',
          icon: Icon(
            unread > 0
                ? Icons.notifications_active_outlined
                : Icons.notifications_none_outlined,
            size: 21,
          ),
        ),
      );
    },
  );
}

class _SyncStatusButton extends StatelessWidget {
  const _SyncStatusButton({required this.api});

  final ApiClient api;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: api,
    builder: (context, _) {
      final phase = api.sync.phase;
      final pending = api.sync.pending;
      final conflicts = api.sync.conflicts;
      final bool localOnly = api.dataMode == DataMode.localOnly;
      final color = conflicts > 0
          ? Theme.of(context).colorScheme.error
          : phase == SyncPhase.offline
          ? Colors.orange
          : Theme.of(context).colorScheme.primary;
      final tooltip = localOnly
          ? 'Modo somente local'
          : conflicts > 0
          ? '$conflicts conflito(s) de sincronização'
          : phase == SyncPhase.syncing
          ? 'Sincronizando dados...'
          : phase == SyncPhase.offline
          ? 'Sem internet — $pending alteração(ões) pendente(s)'
          : pending > 0
          ? '$pending alteração(ões) aguardando sincronização'
          : 'Dados sincronizados';
      return IconButton(
        tooltip: tooltip,
        onPressed: () => SyncQueueDialog.show(context, api),
        icon: Badge(
          isLabelVisible: pending > 0 || conflicts > 0,
          label: Text('${conflicts > 0 ? conflicts : pending}'),
          child: phase == SyncPhase.syncing
              ? SizedBox.square(
                  dimension: 19,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: color,
                  ),
                )
              : Icon(
                  localOnly
                      ? Icons.smartphone_outlined
                      : phase == SyncPhase.offline
                      ? Icons.cloud_off_outlined
                      : conflicts > 0
                      ? Icons.sync_problem
                      : Icons.cloud_done_outlined,
                  size: 20,
                  color: color,
                ),
        ),
      );
    },
  );
}

class _UserMenu extends StatelessWidget {
  const _UserMenu({required this.controller, this.compact = false});

  final AppController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final name = controller.user?['full_name']?.toString();
    final email = controller.user?['email']?.toString() ?? 'Usuário';
    final visibleName = name?.isNotEmpty == true ? name! : email;
    final initial = visibleName.substring(0, 1).toUpperCase();
    return PopupMenuButton<String>(
      tooltip: 'Conta',
      offset: const Offset(0, 44),
      onSelected: (value) {
        if (value == 'logout') controller.logout();
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          enabled: false,
          child: SizedBox(
            width: 210,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(visibleName, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    controller.isSaasOwner
                        ? 'Dono do SaaS'
                        : controller.user?['role']?.toString() ?? 'user',
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'logout',
          child: Row(
            children: [
              Icon(Icons.logout, size: 18, color: Colors.red),
              SizedBox(width: 10),
              Text('Sair', style: TextStyle(color: Colors.red)),
            ],
          ),
        ),
      ],
      child: Padding(
        padding: compact
            ? const EdgeInsets.all(4)
            : const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              child: Text(
                initial,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  visibleName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GlobalSearchDialog extends StatefulWidget {
  const _GlobalSearchDialog({
    required this.controller,
    required this.onSelected,
  });

  final AppController controller;
  final ValueChanged<String> onSelected;

  @override
  State<_GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<_GlobalSearchDialog> {
  final _query = TextEditingController();
  List<_SearchResult> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await Future.wait([
        widget.controller.api.list('Client'),
        widget.controller.api.list('Product'),
        widget.controller.api.list('ProductKit'),
        widget.controller.api.list('Order'),
        widget.controller.api.list('CustomerOrder'),
        widget.controller.api.list('Quote'),
        widget.controller.api.list('Supply'),
        widget.controller.api.list('Equipment'),
        widget.controller.api.list('FinancialEntry'),
        widget.controller.api.list('Vendor'),
      ]);
      if (!mounted) return;
      setState(() {
        _items = [
          ...result[0].map(
            (item) => _SearchResult(
              Icons.people_outline,
              'Cliente',
              item['name']?.toString() ?? 'Cliente',
              item['email']?.toString() ?? item['phone']?.toString() ?? '',
            ),
          ),
          ...result[1].map(
            (item) => _SearchResult(
              Icons.inventory_2_outlined,
              'Produto',
              item['name']?.toString() ?? 'Produto',
              item['sku']?.toString() ?? '',
            ),
          ),
          ...result[2].map(
            (item) => _SearchResult(
              Icons.inventory_outlined,
              'Kit',
              item['name']?.toString() ?? 'Kit',
              item['sku']?.toString() ?? '',
            ),
          ),
          ...result[3].map(
            (item) => _SearchResult(
              Icons.factory_outlined,
              'Ordem',
              item['order_number']?.toString() ??
                  item['product_name']?.toString() ??
                  'Ordem',
              item['client_name']?.toString() ?? '',
            ),
          ),
          ...result[4].map(
            (item) => _SearchResult(
              Icons.receipt_long_outlined,
              'Pedido',
              item['title']?.toString() ??
                  item['order_number']?.toString() ??
                  'Pedido',
              item['client_name']?.toString() ?? '',
            ),
          ),
          ...result[5].map(
            (item) => _SearchResult(
              Icons.description_outlined,
              'Orçamento',
              item['code']?.toString() ??
                  item['quote_number']?.toString() ??
                  'Orçamento',
              '${item['client_name'] ?? ''} ${formatMoney(item['total'] ?? item['final_total'])}',
            ),
          ),
          ...result[6].map(
            (item) => _SearchResult(
              Icons.layers_outlined,
              'Insumo',
              item['name']?.toString() ?? 'Insumo',
              '${item['category'] ?? ''} ${item['quantity_in_stock'] ?? ''} ${item['unit'] ?? ''}',
            ),
          ),
          ...result[7].map(
            (item) => _SearchResult(
              Icons.precision_manufacturing_outlined,
              'Equipamento',
              item['name']?.toString() ?? 'Equipamento',
              '${item['model'] ?? ''} ${item['status'] ?? ''}',
            ),
          ),
          ...result[8].map(
            (item) => _SearchResult(
              Icons.account_balance_wallet_outlined,
              'Financeiro',
              item['description']?.toString() ?? 'Lançamento',
              '${formatMoney(item['value'])} ${item['status'] ?? ''}',
            ),
          ),
          ...result[9].map(
            (item) => _SearchResult(
              Icons.badge_outlined,
              'Vendedor',
              item['name']?.toString() ?? 'Vendedor',
              '${formatPhone(item['phone'])} ${item['email'] ?? ''}',
            ),
          ),
        ];
      });
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.text.trim();
    final visible = _items
        .where(
          (item) =>
              query.isNotEmpty &&
              searchableTextMatches(
                '${item.title} ${item.subtitle} ${item.type}',
                query,
              ),
        )
        .take(8)
        .toList();
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: AppSearchField(
                controller: _query,
                autofocus: true,
                hintText:
                    'Buscar em clientes, produtos, pedidos, financeiro e mais...',
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(40),
                      child: CircularProgressIndicator(),
                    )
                  : query.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(32),
                      child: Text('Digite para pesquisar.'),
                    )
                  : visible.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text('Nenhum resultado para “${_query.text}”.'),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(6),
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final item = visible[index];
                        return ListTile(
                          leading: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(item.icon, size: 17),
                          ),
                          title: Text(item.title),
                          subtitle: Text('${item.type} · ${item.subtitle}'),
                          trailing: const Icon(Icons.arrow_forward, size: 16),
                          onTap: () {
                            Navigator.pop(context);
                            widget.onSelected(item.type);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchResult {
  const _SearchResult(this.icon, this.type, this.title, this.subtitle);

  final IconData icon;
  final String type;
  final String title;
  final String subtitle;
}
