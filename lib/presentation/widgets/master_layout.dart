import 'package:flutter/material.dart';
import '../../core/app_theme_colors.dart';
import '../../core/system_role_manager.dart';
import '../../core/user_session.dart';
import '../../data/services/api_service.dart';
import '../../data/services/auth_service.dart';
import '../pages/RegistryEvents/registry_event_list_page.dart';
import '../pages/RegistryEvents/registry_event_pending_list_page.dart';
import '../pages/admin/Events/event_list_page.dart';
import '../pages/admin/Members/member_list_page.dart';
import '../pages/admin/Reports/report_list_page.dart';
import '../pages/admin/Users/user_list_page.dart';
import '../pages/admin/admin_dashboard_page.dart';
import '../pages/change_password_page.dart';
import '../pages/login_page.dart';
import '../pages/settings_page.dart';

/// Modos de barra superior soportados por MasterLayout.
enum PageMode { list, form, view }

/// Opción de ordenamiento presentada en el selector inferior de listados.
class SortOption {
  final String label;
  final String value;

  const SortOption(this.label, this.value);
}

/// Contrato estandarizado para acciones adicionales agrupadas en el menú de opciones.
class MasterAction {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  const MasterAction({
    required this.label,
    required this.icon,
    required this.onPressed,
  });
}

/// Layout maestro reutilizable que unifica AppBar, búsqueda, ordenamiento, guardado y menú lateral por roles.
/// Habilita Reportes por nivel jerárquico (canAccessReports) y soporta avatares autenticados de Cloudflare R2.
class MasterLayout extends StatefulWidget {
  final String title;
  final Widget child;
  final PageMode mode;
  final bool enableSearch;
  final Function(String query)? onSearch;
  final bool enableSort;
  final List<SortOption>? sortOptions;
  final Function(String sortBy, bool ascending)? onSort;
  final VoidCallback? onAdd;
  final VoidCallback? onSave;
  final bool isSaving;
  final Widget? floatingActionButton;
  final List<MasterAction>? customActions;

  /// Inicializa el contenedor maestro de pantalla con sus capacidades de barra y navegación.
  const MasterLayout({
    super.key,
    required this.title,
    required this.child,
    this.mode = PageMode.list,
    this.enableSearch = false,
    this.onSearch,
    this.enableSort = false,
    this.sortOptions,
    this.onSort,
    this.onAdd,
    this.onSave,
    this.isSaving = false,
    this.floatingActionButton,
    this.customActions,
  });

  @override
  State<MasterLayout> createState() => _MasterLayoutState();
}

class _MasterLayoutState extends State<MasterLayout> {
  bool _isSearching = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String? _currentSortValue;
  bool _isAscending = true;

  /// Selecciona la primera opción de ordenamiento disponible al inicializar la vista.
  @override
  void initState() {
    super.initState();
    if (widget.sortOptions != null && widget.sortOptions!.isNotEmpty) {
      _currentSortValue = widget.sortOptions!.first.value;
    }
  }

  /// Libera el controlador de búsqueda para evitar fugas de memoria al cambiar de pantalla.
  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Alterna la barra de búsqueda superior y limpia el filtro al cerrarla.
  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchCtrl.clear();
        widget.onSearch?.call('');
      }
    });
  }

  /// Abre el modal inferior para elegir criterio y dirección de ordenamiento en listas.
  void _showSortMenu() {
    if (widget.sortOptions == null || widget.sortOptions!.isEmpty) return;
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    showModalBottomSheet(
      context: context,
      backgroundColor: colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setModalState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  "Ordenar por",
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: colors.text,
                  ),
                ),
              ),
              ...widget.sortOptions!.map((opt) {
                final isSelected = _currentSortValue == opt.value;
                return ListTile(
                  title: Text(opt.label, style: TextStyle(color: colors.text)),
                  leading: Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: isSelected
                        ? colors.iconBackground
                        : colors.text.withValues(alpha: 0.5),
                  ),
                  onTap: () =>
                      setModalState(() => _currentSortValue = opt.value),
                );
              }),
              Divider(color: colors.cardBorder),
              SwitchListTile(
                title: Text(
                  _isAscending ? "Ascendente" : "Descendente",
                  style: TextStyle(color: colors.text),
                ),
                value: _isAscending,
                activeThumbColor: colors.iconColor,
                activeTrackColor: colors.iconBackground,
                onChanged: (val) => setModalState(() => _isAscending = val),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 8.0,
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      if (_currentSortValue != null) {
                        _applySort(_currentSortValue!, _isAscending);
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.buttonBackground,
                    ),
                    child: Text(
                      "Aplicar Orden",
                      style: TextStyle(
                        color: colors.buttonText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
          );
        },
      ),
    );
  }

  /// Actualiza el estado de ordenamiento local y notifica al callback de la pantalla padre.
  void _applySort(String val, bool asc) {
    setState(() {
      _currentSortValue = val;
      _isAscending = asc;
    });
    widget.onSort?.call(val, asc);
  }

  /// Construye el Scaffold unificado con AppBar contextual, Drawer en vistas de lista y contenido hijo.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final List<Widget> appBarActions = [];

    if (widget.mode == PageMode.list) {
      if (widget.enableSearch) {
        appBarActions.add(
          IconButton(
            onPressed: _toggleSearch,
            icon: Icon(
              _isSearching ? Icons.close : Icons.search,
              color: colors.text,
            ),
            tooltip: _isSearching ? "Cerrar" : "Buscar",
          ),
        );
      }

      final bool hasAdd = !_isSearching && widget.onAdd != null;
      final bool hasSort = !_isSearching && widget.enableSort;
      final bool hasCustom =
          !_isSearching &&
          widget.customActions != null &&
          widget.customActions!.isNotEmpty;

      if (hasAdd || hasSort || hasCustom) {
        appBarActions.add(
          PopupMenuButton<String>(
            color: colors.cardBackground,
            icon: Icon(Icons.more_vert, color: colors.text),
            tooltip: "Opciones",
            onSelected: (val) {
              if (val == 'sys_add') {
                widget.onAdd?.call();
              } else if (val == 'sys_sort') {
                _showSortMenu();
              } else {
                final action = widget.customActions!.firstWhere(
                  (a) => a.label == val,
                );
                action.onPressed();
              }
            },
            itemBuilder: (ctx) => [
              if (hasAdd)
                PopupMenuItem(
                  value: 'sys_add',
                  child: Row(
                    children: [
                      Icon(
                        Icons.add_circle_outline,
                        color: colors.iconBackground,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        "Nuevo Registro",
                        style: TextStyle(color: colors.text),
                      ),
                    ],
                  ),
                ),
              if (hasSort)
                PopupMenuItem(
                  value: 'sys_sort',
                  child: Row(
                    children: [
                      Icon(Icons.sort, color: colors.iconBackground, size: 20),
                      const SizedBox(width: 12),
                      Text(
                        "Ordenar Lista",
                        style: TextStyle(color: colors.text),
                      ),
                    ],
                  ),
                ),
              if ((hasAdd || hasSort) && hasCustom) const PopupMenuDivider(),
              if (hasCustom)
                ...widget.customActions!.map(
                  (action) => PopupMenuItem(
                    value: action.label,
                    child: Row(
                      children: [
                        Icon(
                          action.icon,
                          color: colors.iconBackground,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Text(
                          action.label,
                          style: TextStyle(color: colors.text),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      }
    } else if (widget.mode == PageMode.form) {
      if (widget.onSave != null) {
        appBarActions.add(
          IconButton(
            onPressed: widget.isSaving ? null : widget.onSave,
            icon: widget.isSaving
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: colors.text,
                      strokeWidth: 2,
                    ),
                  )
                : Icon(Icons.save, color: colors.text),
            tooltip: "Guardar",
          ),
        );
      }
    }
    appBarActions.add(const SizedBox(width: 5));

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.cardBackground,
        foregroundColor: colors.text,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: colors.cardBorder),
        ),
        centerTitle: true,
        title: _isSearching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                style: TextStyle(color: colors.text),
                cursorColor: colors.iconBackground,
                decoration: InputDecoration(
                  hintText: "Escribe para filtrar...",
                  hintStyle: TextStyle(
                    color: colors.text.withValues(alpha: 0.5),
                  ),
                  border: InputBorder.none,
                ),
                onChanged: widget.onSearch,
              )
            : Text(
                widget.title,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: colors.text,
                ),
              ),
        actions: appBarActions,
      ),
      drawer: widget.mode == PageMode.list
          ? _buildDrawer(context, colors)
          : null,
      body: widget.child,
      floatingActionButton: widget.floatingActionButton,
    );
  }

  /// Construye el menú lateral respetando únicamente los 3 roles oficiales y el permiso canAccessReports por AuthorityLevel.
  Widget _buildDrawer(BuildContext context, AppThemeColors colors) {
    final session = UserSession();
    final currentUser = session.currentUser;
    final String fullName = (currentUser?.fullName.isNotEmpty == true)
        ? currentUser!.fullName
        : 'Usuario';
    final String username = currentUser?.username ?? 'user';
    final String? resolvedPhotoUrl = ApiService.resolveMediaUrl(
      currentUser?.photoUrl,
    );
    final String token = currentUser?.token ?? '';
    final String role = session.role ?? 'Invitado';
    final bool canAccessReports = currentUser?.canAccessReports == true;
    final authService = AuthService();

    return Drawer(
      backgroundColor: colors.cardBackground,
      child: Column(
        children: [
          UserAccountsDrawerHeader(
            accountName: Text(
              fullName,
              style: TextStyle(
                color: colors.iconColor,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            accountEmail: Text(
              "@$username | Rol: $role",
              style: TextStyle(
                color: colors.iconColor.withValues(alpha: 0.8),
                fontSize: 12,
              ),
            ),
            currentAccountPicture: _buildDrawerAvatar(
              fullName: fullName,
              resolvedPhotoUrl: resolvedPhotoUrl,
              token: token,
              colors: colors,
            ),
            decoration: BoxDecoration(color: colors.iconBackground),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                SystemRoleManager(
                  allowedRoles: const [SystemRoles.lider],
                  child: _drawerItem(
                    context,
                    Icons.home,
                    "Inicio",
                    () => const RegistryEventPendingListPage(),
                    colors,
                  ),
                ),
                Divider(color: colors.cardBorder),
                SystemRoleManager(
                  allowedRoles: const [
                    SystemRoles.superAdmin,
                    SystemRoles.admin,
                    SystemRoles.lider,
                  ],
                  child: _drawerItem(
                    context,
                    Icons.people,
                    "Directorio Miembros",
                    () => const MemberListPage(),
                    colors,
                  ),
                ),
                SystemRoleManager(
                  allowedRoles: const [
                    SystemRoles.superAdmin,
                    SystemRoles.admin,
                  ],
                  child: _drawerItem(
                    context,
                    Icons.manage_accounts,
                    "Usuarios Sistema",
                    () => const UserListPage(),
                    colors,
                  ),
                ),
                Divider(color: colors.cardBorder),
                SystemRoleManager(
                  allowedRoles: const [
                    SystemRoles.superAdmin,
                    SystemRoles.admin,
                  ],
                  child: _drawerItem(
                    context,
                    Icons.event,
                    "Gestión Eventos",
                    () => const EventListPage(),
                    colors,
                  ),
                ),
                SystemRoleManager(
                  allowedRoles: const [
                    SystemRoles.superAdmin,
                    SystemRoles.admin,
                    SystemRoles.lider,
                  ],
                  child: _drawerItem(
                    context,
                    Icons.assignment_turned_in,
                    "Bitácora",
                    () => const RegistryEventListPage(),
                    colors,
                  ),
                ),
                SystemRoleManager(
                  allowedRoles: const [
                    SystemRoles.superAdmin,
                    SystemRoles.admin,
                  ],
                  extraCondition: canAccessReports,
                  child: _drawerItem(
                    context,
                    Icons.bar_chart,
                    "Reportes",
                    () => const ReportListPage(),
                    colors,
                  ),
                ),
                Divider(color: colors.cardBorder),
                SystemRoleManager(
                  allowedRoles: const [
                    SystemRoles.superAdmin,
                    SystemRoles.admin,
                  ],
                  child: _drawerItem(
                    context,
                    Icons.admin_panel_settings,
                    "Panel Admin",
                    () => const AdminDashboardPage(),
                    colors,
                  ),
                ),
                Divider(color: colors.cardBorder),
                ListTile(
                  leading: Icon(
                    Icons.settings,
                    color: colors.text.withValues(alpha: 0.6),
                  ),
                  title: Text(
                    "Configuración Visual",
                    style: TextStyle(color: colors.text),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsPage()),
                    );
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.lock_reset,
                    color: colors.text.withValues(alpha: 0.6),
                  ),
                  title: Text(
                    "Cambiar Contraseña",
                    style: TextStyle(color: colors.text),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ChangePasswordPage(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          Divider(color: colors.cardBorder),
          ListTile(
            leading: Icon(Icons.logout, color: colors.errorColor),
            title: Text(
              "Cerrar Sesión",
              style: TextStyle(
                color: colors.errorColor,
                fontWeight: FontWeight.bold,
              ),
            ),
            onTap: () async {
              await authService.logout();
              if (context.mounted) {
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginPage()),
                  (route) => false,
                );
              }
            },
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  /// Pinta el avatar circular del usuario en el Drawer enviando Authorization Bearer si la foto vive en R2 privado.
  Widget _buildDrawerAvatar({
    required String fullName,
    required String? resolvedPhotoUrl,
    required String token,
    required AppThemeColors colors,
  }) {
    final fallback = CircleAvatar(
      backgroundColor: colors.iconColor,
      child: Text(
        fullName.isNotEmpty ? fullName[0].toUpperCase() : "U",
        style: TextStyle(
          fontSize: 24,
          color: colors.iconBackground,
          fontWeight: FontWeight.bold,
        ),
      ),
    );

    if (resolvedPhotoUrl == null || resolvedPhotoUrl.isEmpty) return fallback;

    final headers =
        ApiService.isPrivateMediaUrl(resolvedPhotoUrl) && token.isNotEmpty
        ? {'Authorization': 'Bearer $token'}
        : null;

    return ClipOval(
      child: Container(
        color: colors.iconColor,
        child: Image.network(
          resolvedPhotoUrl,
          headers: headers,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }

  /// Crea una fila estándar de navegación del Drawer que cierra el menú y abre la pantalla destino.
  Widget _drawerItem(
    BuildContext context,
    IconData icon,
    String title,
    Widget Function() page,
    AppThemeColors colors,
  ) {
    return ListTile(
      leading: Icon(icon, color: colors.iconBackground),
      title: Text(
        title,
        style: TextStyle(color: colors.text, fontWeight: FontWeight.w500),
      ),
      onTap: () {
        Navigator.pop(context);
        Navigator.push(context, MaterialPageRoute(builder: (_) => page()));
      },
    );
  }
}
