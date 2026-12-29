import 'package:flutter/material.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/system_role_manager.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../../widgets/master_layout.dart';

/// Visor de solo lectura del catálogo oficial de roles técnicos del sistema (SuperAdmin, Admin y Lider).
/// Está homologado con el backend en solo lectura para proteger el modelo de autorización de la aplicación.
class SystemRoleListPage extends StatefulWidget {
  const SystemRoleListPage({super.key});

  @override
  State<SystemRoleListPage> createState() => _SystemRoleListPageState();
}

class _SystemRoleListPageState extends State<SystemRoleListPage> {
  final GenericRepository _repo = GenericRepository(
    endpoint: ApiConstants.systemRoles,
  );

  List<dynamic> _allItems = [];
  List<dynamic> _filteredItems = [];
  bool _isLoading = true;
  String _currentQuery = '';

  /// Carga los roles técnicos activos desde GET /api/system-roles al abrir la pantalla.
  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Consulta los roles técnicos activos descartando roles obsoletos marcados en soft delete.
  Future<void> _loadData() async {
    try {
      final data = await _repo.getAll();
      if (!mounted) return;
      setState(() {
        _allItems = data
            .where((item) => item is Map && item['isDeleted'] != true)
            .toList();
        _applyFilter();
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Filtra la lista local por nombre o descripción según el cuadro de búsqueda.
  void _applyFilter() {
    if (_currentQuery.trim().isEmpty) {
      _filteredItems = List<dynamic>.from(_allItems);
      return;
    }

    final lower = _currentQuery.trim().toLowerCase();
    _filteredItems = _allItems.where((item) {
      if (item is! Map) return false;
      final name = (item['name'] ?? '').toString().toLowerCase();
      final desc = (item['description'] ?? '').toString().toLowerCase();
      return name.contains(lower) || desc.contains(lower);
    }).toList();
  }

  /// Retorna una etiqueta de alcance descriptiva para cada rol oficial normalizado.
  String _roleScopeBadge(String rawName) {
    final normalized = SystemRoles.normalize(rawName);
    if (normalized == SystemRoles.superAdmin) return 'ÚNICO • CONTROL TOTAL';
    if (normalized == SystemRoles.admin) return 'GESTIÓN GLOBAL';
    return 'OPERACIÓN POR RAMA';
  }

  /// Construye la vista de solo lectura con banner informativo y tarjetas de los roles activos.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    return MasterLayout(
      title: 'Roles de Sistema',
      mode: PageMode.list,
      enableSearch: true,
      onSearch: (q) => setState(() {
        _currentQuery = q;
        _applyFilter();
      }),
      helpModuleKey: 'system_roles',
      child: Column(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.infoColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: colors.infoColor.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_outline, size: 18, color: colors.infoColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Catálogo técnico de solo lectura. Los permisos de reportes y jerarquía se gobiernan mediante Cargos Eclesiásticos (AuthorityLevel).',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.text.withValues(alpha: 0.85),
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
                    onRefresh: _loadData,
                    color: colors.iconBackground,
                    child: _filteredItems.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 110),
                              Center(
                                child: Text(
                                  'No se encontraron roles activos.',
                                  style: TextStyle(color: colors.text),
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: _filteredItems.length,
                            itemBuilder: (context, index) {
                              final item = _filteredItems[index] as Map;
                              final name = (item['name'] ?? 'Rol').toString();
                              final desc =
                                  (item['description'] ?? 'Sin descripción')
                                      .toString();
                              final badge = _roleScopeBadge(name);

                              return Card(
                                elevation: 2,
                                margin: const EdgeInsets.only(bottom: 12),
                                color: colors.cardBackground,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(
                                    color: colors.cardBorder,
                                    width: 1.5,
                                  ),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.all(14),
                                  leading: CircleAvatar(
                                    backgroundColor: colors.iconBackground,
                                    child: Icon(
                                      Icons.admin_panel_settings,
                                      color: colors.iconColor,
                                      size: 20,
                                    ),
                                  ),
                                  title: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          name,
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                            color: colors.text,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.iconBackground
                                              .withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          badge,
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: colors.iconBackground,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      desc,
                                      style: TextStyle(
                                        color: colors.text.withValues(
                                          alpha: 0.75,
                                        ),
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
