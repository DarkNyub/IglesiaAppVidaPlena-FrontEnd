import 'package:flutter/material.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/system_role_manager.dart';
import '../../../../core/user_session.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../../widgets/master_layout.dart';
import 'report_designer_page.dart';
import 'report_export_page.dart';
import 'report_viewer_page.dart';

/// Listado de plantillas del Constructor de Reportes accesible para Admin/SuperAdmin y líderes con canAccessReports.
/// Permite ejecutar matrices semanales (.xlsx) y gráficas de tendencias, reservando el diseño a administradores.
class ReportListPage extends StatefulWidget {
  const ReportListPage({super.key});

  @override
  State<ReportListPage> createState() => _ReportListPageState();
}

class _ReportListPageState extends State<ReportListPage> {
  final GenericRepository _repo = GenericRepository(
    endpoint: ApiConstants.reports,
  );

  List<dynamic> _allItems = [];
  List<dynamic> _filteredItems = [];
  bool _isLoading = true;
  String _currentQuery = '';

  /// Carga las plantillas de reportes autorizadas al abrir la pantalla.
  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Obtiene GET /api/reports desde el servidor y actualiza la lista filtrada.
  Future<void> _loadData() async {
    try {
      final data = await _repo.getAll();
      if (!mounted) return;
      setState(() {
        _allItems = data;
        _applyFilters();
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Filtra localmente por nombre o descripción de la plantilla.
  void _applyFilters() {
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

  /// Abre el diseñador de plantillas para crear o editar y refresca al volver.
  Future<void> _navigateToDesigner([Map<String, dynamic>? item]) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReportDesignerPage(existingReport: item),
      ),
    );
    if (result == true && mounted) _loadData();
  }

  /// Abre la consola de exportación tabular (.xlsx) validando que la plantilla esté activa.
  Future<void> _navigateToExporter(Map<String, dynamic> item) async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    if (item['isDeleted'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Restaure la plantilla para exportar.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.warningColor,
        ),
      );
      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ReportExportPage(reportData: item)),
    );
  }

  /// Abre la vista gráfica de tendencias validando que la plantilla esté activa.
  Future<void> _navigateToViewer(Map<String, dynamic> item) async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    if (item['isDeleted'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Restaure la plantilla para visualizar.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.warningColor,
        ),
      );
      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ReportViewerPage(reportData: item)),
    );
  }

  /// Elimina o restaura lógicamente una plantilla de reporte (exclusivo de SuperAdmin).
  Future<void> _toggleDeleteStatus(Map<String, dynamic> item) async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final bool isDeleted = item['isDeleted'] == true;
    final int id = item['id'] as int;

    setState(() => _isLoading = true);
    try {
      if (isDeleted) {
        await _repo.customPost(id, 'restore');
      } else {
        await _repo.delete(id);
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.toString().replaceAll('Exception: ', ''),
              style: const TextStyle(color: Colors.white),
            ),
            backgroundColor: colors.errorColor,
          ),
        );
      }
    }
  }

  /// Construye el listado de plantillas con accesos directos a Excel (.xlsx), Tendencias y ayuda "?".
  @override
  Widget build(BuildContext context) {
    final isAdmin = SystemRoles.isAdminOrSuper(UserSession().role);
    final isSuperAdmin = SystemRoles.isSuperAdmin(UserSession().role);
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    return MasterLayout(
      title: 'Reportes y Tendencias',
      mode: PageMode.list,
      enableSearch: true,
      onSearch: (q) => setState(() {
        _currentQuery = q;
        _applyFilters();
      }),
      onAdd: isAdmin ? () => _navigateToDesigner() : null,
      helpModuleKey: 'reports_list',
      child: _isLoading
          ? Center(
              child: CircularProgressIndicator(color: colors.iconBackground),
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
                            'No hay plantillas de reportes disponibles.',
                            style: TextStyle(color: colors.text),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _filteredItems.length,
                      itemBuilder: (context, index) {
                        final item = Map<String, dynamic>.from(
                          _filteredItems[index] as Map,
                        );
                        final name = (item['name'] ?? 'Sin Nombre').toString();
                        final desc = (item['description'] ?? '').toString();
                        final bool isDeleted = item['isDeleted'] == true;

                        return Card(
                          elevation: 2,
                          margin: const EdgeInsets.only(bottom: 12),
                          color: colors.cardBackground,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: isDeleted
                                  ? colors.errorColor
                                  : colors.cardBorder,
                              width: 1.5,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    CircleAvatar(
                                      backgroundColor: colors.iconBackground,
                                      child: Icon(
                                        Icons.bar_chart,
                                        color: colors.iconColor,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            name,
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                              color: isDeleted
                                                  ? colors.text.withValues(
                                                      alpha: 0.5,
                                                    )
                                                  : colors.text,
                                              decoration: isDeleted
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                            ),
                                          ),
                                          if (desc.trim().isNotEmpty)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 4,
                                              ),
                                              child: Text(
                                                desc,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: colors.text.withValues(
                                                    alpha: 0.7,
                                                  ),
                                                ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (isAdmin && (!isDeleted || isSuperAdmin))
                                      PopupMenuButton<String>(
                                        color: colors.cardBackground,
                                        icon: Icon(
                                          Icons.more_vert,
                                          size: 20,
                                          color: colors.text.withValues(
                                            alpha: 0.7,
                                          ),
                                        ),
                                        onSelected: (val) {
                                          if (val == 'edit') {
                                            _navigateToDesigner(item);
                                          }
                                          if (val == 'toggle') {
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
                                                    color:
                                                        colors.iconBackground,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    'Editar plantilla',
                                                    style: TextStyle(
                                                      color: colors.text,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          if (isSuperAdmin)
                                            PopupMenuItem(
                                              value: 'toggle',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    isDeleted
                                                        ? Icons.restore
                                                        : Icons.delete_outline,
                                                    size: 16,
                                                    color: isDeleted
                                                        ? colors.successColor
                                                        : colors.errorColor,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    isDeleted
                                                        ? 'Restaurar'
                                                        : 'Eliminar',
                                                    style: TextStyle(
                                                      color: colors.text,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: isDeleted
                                            ? null
                                            : () => _navigateToExporter(item),
                                        icon: const Icon(
                                          Icons.table_chart,
                                          size: 16,
                                        ),
                                        label: const Text('Matriz / .xlsx'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: ElevatedButton.icon(
                                        onPressed: isDeleted
                                            ? null
                                            : () => _navigateToViewer(item),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              colors.buttonBackground,
                                          foregroundColor: colors.buttonText,
                                        ),
                                        icon: const Icon(
                                          Icons.show_chart,
                                          size: 16,
                                        ),
                                        label: const Text('Tendencias'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}
