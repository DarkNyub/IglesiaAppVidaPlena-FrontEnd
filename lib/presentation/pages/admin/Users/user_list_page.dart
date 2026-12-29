import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/system_role_manager.dart';
import '../../../../core/user_session.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_network_image.dart';
import '../../../widgets/ui_components/organization_structure_selector.dart';
import '../Members/member_form_page.dart';
import 'user_form_page.dart';

/// Listado administrativo de cuentas de acceso con paginación y filtros en servidor (rol, estado y sede).
/// Renderiza avatares privados desde Cloudflare R2 con caché y restringe acciones destructivas al SuperAdmin.
class UserListPage extends StatefulWidget {
  const UserListPage({super.key});

  @override
  State<UserListPage> createState() => _UserListPageState();
}

class _UserListPageState extends State<UserListPage> {
  final ApiService _api = ApiService();
  final GenericRepository _repo = GenericRepository(
    endpoint: ApiConstants.users,
  );
  final GenericRepository _memberRepo = GenericRepository(
    endpoint: ApiConstants.members,
  );
  final ScrollController _scrollCtrl = ScrollController();
  final UserSession _session = UserSession();

  List<dynamic> _items = [];
  List<dynamic> _systemRoles = [];
  List<dynamic> _structures = [];

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasNextPage = false;
  int _currentPage = 1;
  int _totalCount = 0;

  String _currentQuery = '';
  String _sortBy = 'username';
  bool _ascending = true;
  String? _statusFilter;
  int? _roleFilterId;
  int? _structureFilterId;

  Timer? _searchDebounce;

  /// Inicializa catálogos de filtro, primera página de usuarios y detector de scroll infinito.
  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadFilterCatalogs();
    _loadPage(reset: true);
  }

  /// Libera el temporizador de debounce y el controlador de scroll al desmontar la pantalla.
  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  /// Dispara la carga de la siguiente página al acercarse al final de la lista.
  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
            _scrollCtrl.position.maxScrollExtent - 220 &&
        !_isLoading &&
        !_isLoadingMore &&
        _hasNextPage) {
      _loadPage(reset: false);
    }
  }

  /// Carga en segundo plano roles técnicos y estructuras activas para la barra de filtros.
  Future<void> _loadFilterCatalogs() async {
    try {
      final results = await Future.wait([
        _api.get(ApiConstants.systemRoles),
        _api.get(ApiConstants.organizationStructures),
      ]);
      if (!mounted) return;
      setState(() {
        _systemRoles = results[0] is List
            ? (results[0] as List)
                  .where((r) => r is Map && r['isDeleted'] != true)
                  .toList()
            : [];
        _structures = results[1] is List
            ? (results[1] as List)
                  .where((s) => s is Map && s['isDeleted'] != true)
                  .toList()
            : [];
      });
    } catch (_) {}
  }

  /// Consulta GET /api/users/paged con los filtros activos, reiniciando o anexando según corresponda.
  Future<void> _loadPage({required bool reset}) async {
    if (reset) {
      setState(() {
        _isLoading = true;
        _currentPage = 1;
      });
    } else {
      setState(() => _isLoadingMore = true);
    }

    final int targetPage = reset ? 1 : _currentPage + 1;
    final params = <String, String>{
      'page': targetPage.toString(),
      'sortBy': _sortBy,
      'ascending': _ascending.toString(),
      if (_currentQuery.trim().isNotEmpty) 'search': _currentQuery.trim(),
      if (_statusFilter != null) 'status': _statusFilter!,
      if (_roleFilterId != null) 'systemRoleId': _roleFilterId.toString(),
      if (_structureFilterId != null)
        'structureId': _structureFilterId.toString(),
    };

    final queryStr = Uri(queryParameters: params).query;

    try {
      final response = await _api.get('${ApiConstants.usersPaged}?$queryStr');
      if (!mounted) return;

      if (response is Map<String, dynamic>) {
        final newItems = (response['items'] as List<dynamic>?) ?? [];
        setState(() {
          if (reset) {
            _items = newItems;
          } else {
            _items.addAll(newItems);
          }
          _currentPage = (response['page'] as int?) ?? targetPage;
          _totalCount = (response['totalCount'] as int?) ?? _items.length;
          _hasNextPage = response['hasNextPage'] == true;
          _isLoading = false;
          _isLoadingMore = false;
        });
      } else {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
      });
      _showSnackbar(e.toString().replaceAll('Exception: ', ''), isError: true);
    }
  }

  /// Aplica debounce de 350 ms al cuadro de búsqueda para evitar consultas innecesarias por cada tecla.
  void _onSearchChanged(String query) {
    _currentQuery = query;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _loadPage(reset: true);
    });
  }

  /// Navega al formulario de creación o edición de usuario y recarga la lista al guardar.
  Future<void> _navigateToForm([Map<String, dynamic>? item]) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => UserFormPage(existingUser: item)),
    );
    if (result == true && mounted) {
      _loadPage(reset: true);
    }
  }

  /// Carga el perfil completo del miembro vinculado y abre su ficha en MemberFormPage.
  Future<void> _navigateToMember(int memberId) async {
    setState(() => _isLoading = true);
    try {
      final memberData = await _memberRepo.getById(memberId);
      if (!mounted) return;
      setState(() => _isLoading = false);
      if (memberData is Map<String, dynamic>) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MemberFormPage(existingMember: memberData),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnackbar('Error cargando miembro: $e', isError: true);
    }
  }

  /// Muestra notificaciones flotantes con contraste legible sobre el tema activo.
  void _showSnackbar(
    String message, {
    bool isError = false,
    bool isWarning = false,
  }) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    Color bg = colors.successColor;
    if (isError) bg = colors.errorColor;
    if (isWarning) bg = colors.warningColor;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.white)),
        backgroundColor: bg,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Suspende o reactiva el inicio de sesión de un usuario validando no bloquear la cuenta propia.
  Future<void> _toggleActive(Map<String, dynamic> item) async {
    if (item['id'] == _session.currentUser?.id) {
      _showSnackbar('No puedes suspender tu propio usuario.', isWarning: true);
      return;
    }

    try {
      await _repo.customPost(item['id'] as int, 'toggle-active');
      if (!mounted) return;
      final bool wasActive = item['isActive'] == true;
      _showSnackbar(wasActive ? 'Usuario suspendido.' : 'Usuario reactivado.');
      _loadPage(reset: true);
    } catch (e) {
      if (!mounted) return;
      _showSnackbar(e.toString().replaceAll('Exception: ', ''), isError: true);
    }
  }

  /// Elimina o restaura lógicamente una cuenta de acceso (acción exclusiva de SuperAdmin).
  Future<void> _toggleDeleteStatus(Map<String, dynamic> item) async {
    final bool isDeleted = item['isDeleted'] == true;
    final int id = item['id'] as int;

    if (!isDeleted && id == _session.currentUser?.id) {
      _showSnackbar('No puedes eliminar tu propia cuenta.', isWarning: true);
      return;
    }

    try {
      if (isDeleted) {
        await _repo.customPost(id, 'restore');
        if (mounted) _showSnackbar('Usuario restaurado exitosamente.');
      } else {
        await _repo.delete(id);
        if (mounted) _showSnackbar('Usuario eliminado lógicamente.');
      }
      if (mounted) _loadPage(reset: true);
    } catch (e) {
      if (!mounted) return;
      _showSnackbar(e.toString().replaceAll('Exception: ', ''), isError: true);
    }
  }

  /// Abre el modal inferior de filtros combinados por Estado, Rol Técnico y Sede/Estructura.
  void _showFiltersBottomSheet(AppThemeColors colors) {
    String? tempStatus = _statusFilter;
    int? tempRoleId = _roleFilterId;
    int? tempStructureId = _structureFilterId;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Filtrar Usuarios',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: colors.text,
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  initialValue: tempStatus,
                  dropdownColor: colors.cardBackground,
                  style: TextStyle(color: colors.text),
                  decoration: const InputDecoration(labelText: 'Estado'),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Todos')),
                    DropdownMenuItem(value: 'active', child: Text('Activos')),
                    DropdownMenuItem(
                      value: 'suspended',
                      child: Text('Suspendidos'),
                    ),
                    DropdownMenuItem(
                      value: 'deleted',
                      child: Text('Eliminados'),
                    ),
                  ],
                  onChanged: (v) => setModalState(() => tempStatus = v),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int?>(
                  initialValue: tempRoleId,
                  dropdownColor: colors.cardBackground,
                  style: TextStyle(color: colors.text),
                  decoration: const InputDecoration(labelText: 'Rol Técnico'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Todos los roles'),
                    ),
                    ..._systemRoles.map(
                      (r) => DropdownMenuItem<int?>(
                        value: r['id'] as int,
                        child: Text((r['name'] ?? '').toString()),
                      ),
                    ),
                  ],
                  onChanged: (v) => setModalState(() => tempRoleId = v),
                ),
                const SizedBox(height: 14),
                if (_structures.isNotEmpty)
                  OrganizationStructureSelector(
                    label: 'Sede / Estructura',
                    value: tempStructureId,
                    structures: _structures,
                    allowNull: true,
                    nullLabel: 'Todas las sedes/estructuras',
                    onChanged: (v) => setModalState(() => tempStructureId = v),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          setState(() {
                            _statusFilter = null;
                            _roleFilterId = null;
                            _structureFilterId = null;
                          });
                          _loadPage(reset: true);
                        },
                        child: const Text('Limpiar'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.buttonBackground,
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          setState(() {
                            _statusFilter = tempStatus;
                            _roleFilterId = tempRoleId;
                            _structureFilterId = tempStructureId;
                          });
                          _loadPage(reset: true);
                        },
                        child: Text(
                          'Aplicar',
                          style: TextStyle(
                            color: colors.buttonText,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Indica cuántos filtros avanzados se encuentran activos para mostrar un contador visual.
  int get _activeFilterCount =>
      (_statusFilter != null ? 1 : 0) +
      (_roleFilterId != null ? 1 : 0) +
      (_structureFilterId != null ? 1 : 0);

  /// Construye la lista paginada de usuarios con cabecera de conteo, barra de filtros y tarjetas con avatar R2.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final isSuperAdmin = SystemRoles.isSuperAdmin(_session.role);

    return MasterLayout(
      title: 'Gestión de Usuarios',
      mode: PageMode.list,
      enableSearch: true,
      onSearch: _onSearchChanged,
      enableSort: true,
      sortOptions: const [
        SortOption('Usuario', 'username'),
        SortOption('Estado', 'active'),
        SortOption('Miembro', 'member'),
      ],
      onSort: (val, asc) {
        _sortBy = val;
        _ascending = asc;
        _loadPage(reset: true);
      },
      onAdd: () => _navigateToForm(),
      customActions: [
        MasterAction(
          label: _activeFilterCount > 0
              ? 'Filtros ($_activeFilterCount)'
              : 'Filtros',
          icon: Icons.filter_list,
          onPressed: () => _showFiltersBottomSheet(colors),
        ),
      ],
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: colors.cardBackground,
              border: Border(bottom: BorderSide(color: colors.cardBorder)),
            ),
            child: Row(
              children: [
                Text(
                  'Mostrando ${_items.length} de $_totalCount usuario(s)',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.text.withValues(alpha: 0.7),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => _showFiltersBottomSheet(colors),
                  icon: Icon(
                    Icons.tune,
                    size: 16,
                    color: _activeFilterCount > 0
                        ? colors.infoColor
                        : colors.iconBackground,
                  ),
                  label: Text(
                    _activeFilterCount > 0
                        ? 'Filtros ($_activeFilterCount)'
                        : 'Filtrar',
                    style: TextStyle(
                      fontSize: 12,
                      color: _activeFilterCount > 0
                          ? colors.infoColor
                          : colors.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _isLoading
                ? Center(
                    child: CircularProgressIndicator(
                      color: colors.iconBackground,
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () => _loadPage(reset: true),
                    color: colors.iconBackground,
                    child: _items.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 120),
                              Center(
                                child: Text(
                                  'No se encontraron usuarios con estos filtros.',
                                  style: TextStyle(color: colors.text),
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            controller: _scrollCtrl,
                            padding: const EdgeInsets.all(12),
                            itemCount:
                                _items.length +
                                (_hasNextPage || _isLoadingMore ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (index == _items.length) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  child: Center(
                                    child: _isLoadingMore
                                        ? CircularProgressIndicator(
                                            color: colors.iconBackground,
                                          )
                                        : TextButton(
                                            onPressed: () =>
                                                _loadPage(reset: false),
                                            child: const Text('Cargar más'),
                                          ),
                                  ),
                                );
                              }

                              final item = Map<String, dynamic>.from(
                                _items[index] as Map,
                              );
                              return _buildUserCard(item, colors, isSuperAdmin);
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  /// Construye la tarjeta individual de un usuario con avatar R2 autenticado, roles y acciones permitidas.
  Widget _buildUserCard(
    Map<String, dynamic> item,
    AppThemeColors colors,
    bool isSuperAdmin,
  ) {
    final username = (item['username'] ?? '---').toString();
    final memberName = (item['memberFullName'] ?? 'Desconocido').toString();
    final int memberId = (item['memberId'] as int?) ?? 0;
    final bool isDeleted = item['isDeleted'] == true;
    final bool isActive = item['isActive'] ?? true;
    final List<dynamic> roles = (item['systemRoles'] as List<dynamic>?) ?? [];
    final bool targetIsSuperAdmin = roles.any(
      (r) => SystemRoles.isSuperAdmin(r['name']?.toString()),
    );
    final bool canModifyTarget = isSuperAdmin || !targetIsSuperAdmin;

    Color statusColor;
    String statusText;
    IconData statusIcon;

    if (isDeleted) {
      statusColor = colors.errorColor;
      statusText = 'ELIMINADO';
      statusIcon = Icons.delete_forever;
    } else if (!isActive) {
      statusColor = colors.warningColor;
      statusText = 'SUSPENDIDO';
      statusIcon = Icons.lock_clock;
    } else {
      statusColor = colors.successColor;
      statusText = 'ACTIVO';
      statusIcon = Icons.verified_user;
    }

    return Card(
      elevation: 2,
      margin: const EdgeInsets.only(bottom: 12),
      color: colors.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isDeleted ? colors.errorColor : colors.cardBorder,
          width: 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: colors.iconBackground,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.iconBorder, width: 1.5),
                  ),
                  child: ClipOval(
                    child: AppNetworkImage(
                      imageUrl: item['memberPhotoUrl']?.toString(),
                      width: 48,
                      height: 48,
                      fallback: Icon(
                        statusIcon,
                        size: 20,
                        color: colors.iconColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      fontSize: 8,
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          username,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: isDeleted
                                ? colors.text.withValues(alpha: 0.5)
                                : colors.text,
                            decoration: isDeleted
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (canModifyTarget)
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: PopupMenuButton<String>(
                            color: colors.cardBackground,
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              Icons.more_vert,
                              size: 20,
                              color: colors.text.withValues(alpha: 0.7),
                            ),
                            onSelected: (val) {
                              if (val == 'edit') _navigateToForm(item);
                              if (val == 'toggle_active') _toggleActive(item);
                              if (val == 'toggle_delete') {
                                _toggleDeleteStatus(item);
                              }
                            },
                            itemBuilder: (_) => [
                              if (!isDeleted)
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.edit,
                                        size: 16,
                                        color: colors.iconBackground,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Editar',
                                        style: TextStyle(color: colors.text),
                                      ),
                                    ],
                                  ),
                                ),
                              if (!isDeleted)
                                PopupMenuItem(
                                  value: 'toggle_active',
                                  child: Row(
                                    children: [
                                      Icon(
                                        isActive
                                            ? Icons.block
                                            : Icons.check_circle,
                                        size: 16,
                                        color: colors.iconBackground,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isActive ? 'Suspender' : 'Activar',
                                        style: TextStyle(color: colors.text),
                                      ),
                                    ],
                                  ),
                                ),
                              if (isSuperAdmin)
                                PopupMenuItem(
                                  value: 'toggle_delete',
                                  child: Row(
                                    children: [
                                      Icon(
                                        isDeleted
                                            ? Icons.restore_from_trash
                                            : Icons.delete_outline,
                                        size: 16,
                                        color: colors.errorColor,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isDeleted ? 'Restaurar' : 'Eliminar',
                                        style: TextStyle(color: colors.text),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (roles.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: roles
                          .map(
                            (r) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.text.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: colors.cardBorder),
                              ),
                              child: Text(
                                'ROL: ${r['name'] ?? '?'}',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: colors.text.withValues(alpha: 0.8),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: memberId > 0
                        ? () => _navigateToMember(memberId)
                        : null,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colors.iconBackground,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: colors.iconBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.person_pin,
                            size: 12,
                            color: colors.iconColor,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'MIEMBRO: $memberName',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.iconColor,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.arrow_forward,
                            size: 10,
                            color: colors.iconColor,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
