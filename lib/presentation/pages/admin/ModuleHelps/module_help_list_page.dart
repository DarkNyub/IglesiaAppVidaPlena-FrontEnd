import 'package:flutter/material.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/system_role_manager.dart';
import '../../../../core/user_session.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/module_help_sheet.dart';
import 'module_help_form_page.dart';

/// Listado administrativo móvil para gestionar las guías del botón de ayuda visual "?" desde PostgreSQL.
/// Permite previsualizar cada guía en vivo, crear/editar (Admin/SuperAdmin) y dar de baja o restaurar (SuperAdmin).
class ModuleHelpListPage extends StatefulWidget {
  const ModuleHelpListPage({super.key});

  @override
  State<ModuleHelpListPage> createState() => _ModuleHelpListPageState();
}

class _ModuleHelpListPageState extends State<ModuleHelpListPage> {
  final GenericRepository _repo = GenericRepository(
    endpoint: ApiConstants.moduleHelps,
  );

  List<dynamic> _allItems = [];
  List<dynamic> _filteredItems = [];
  bool _isLoading = true;
  String _currentQuery = '';

  /// Carga todas las guías registradas al abrir la pantalla administrativa.
  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Obtiene GET /api/module-helps y aplica el filtro de texto activo.
  Future<void> _loadData() async {
    try {
      final data = await _repo.getAll();
      if (!mounted) return;
      setState(() {
        _allItems = data;
        _applyFilter();
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnackbar(e.toString().replaceAll('Exception: ', ''), isError: true);
    }
  }

  /// Filtra guías localmente por clave técnica o título visible.
  void _applyFilter() {
    if (_currentQuery.trim().isEmpty) {
      _filteredItems = List<dynamic>.from(_allItems);
      return;
    }
    final q = _currentQuery.trim().toLowerCase();
    _filteredItems = _allItems.where((item) {
      if (item is! Map) return false;
      final key = (item['moduleKey'] ?? '').toString().toLowerCase();
      final title = (item['title'] ?? '').toString().toLowerCase();
      return key.contains(q) || title.contains(q);
    }).toList();
  }

  /// Abre el formulario de creación o edición y limpia la caché del visor de ayuda al guardar.
  Future<void> _navigateToForm([Map<String, dynamic>? item]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ModuleHelpFormPage(existingHelp: item)),
    );
    if (saved == true && mounted) {
      ModuleHelpSheet.clearCache();
      setState(() => _isLoading = true);
      await _loadData();
    }
  }

  /// Da de baja lógica o restaura una guía (exclusivo de SuperAdmin) limpiando su caché en sesión.
  Future<void> _toggleDelete(Map<String, dynamic> item) async {
    final int id = item['id'] as int;
    final bool isDeleted = item['isDeleted'] == true;

    try {
      if (isDeleted) {
        await _repo.customPost(id, 'restore');
        _showSnackbar('Guía restaurada exitosamente.');
      } else {
        await _repo.delete(id);
        _showSnackbar('Guía desactivada.');
      }
      ModuleHelpSheet.clearCache(item['moduleKey']?.toString());
      if (mounted) await _loadData();
    } catch (e) {
      if (mounted) {
        _showSnackbar(
          e.toString().replaceAll('Exception: ', ''),
          isError: true,
        );
      }
    }
  }

  /// Muestra SnackBar flotante de confirmación o error.
  void _showSnackbar(String message, {bool isError = false}) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.white)),
        backgroundColor: isError ? colors.errorColor : colors.successColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Construye el listado administrable con vista previa rápida del modal de ayuda.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final isAdminOrSuper = SystemRoles.isAdminOrSuper(UserSession().role);
    final isSuperAdmin = SystemRoles.isSuperAdmin(UserSession().role);

    return MasterLayout(
      title: 'Guías de Ayuda (?)',
      mode: PageMode.list,
      enableSearch: true,
      onSearch: (q) => setState(() {
        _currentQuery = q;
        _applyFilter();
      }),
      onAdd: isAdminOrSuper ? () => _navigateToForm() : null,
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
                        Icon(
                          Icons.help_outline,
                          size: 68,
                          color: colors.text.withValues(alpha: 0.3),
                        ),
                        const SizedBox(height: 14),
                        Center(
                          child: Text(
                            'No hay guías de ayuda configuradas todavía.',
                            style: TextStyle(
                              color: colors.text.withValues(alpha: 0.65),
                            ),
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
                        final moduleKey = (item['moduleKey'] ?? '').toString();
                        final title = (item['title'] ?? '').toString();
                        final isDeleted = item['isDeleted'] == true;
                        final stepsCount = ModuleHelpSheet.parseSteps(
                          item['stepsJson'],
                        ).length;
                        final faqsCount = ModuleHelpSheet.parseFaqs(
                          item['faqJson'],
                        ).length;

                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          color: colors.cardBackground,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: isDeleted
                                  ? colors.errorColor
                                  : colors.cardBorder,
                            ),
                          ),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: colors.iconBackground.withValues(
                                alpha: 0.15,
                              ),
                              child: Icon(
                                Icons.menu_book,
                                color: isDeleted
                                    ? colors.errorColor
                                    : colors.iconBackground,
                              ),
                            ),
                            title: Text(
                              title,
                              style: TextStyle(
                                color: colors.text,
                                fontWeight: FontWeight.bold,
                                decoration: isDeleted
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            subtitle: Text(
                              'Clave: $moduleKey • $stepsCount paso(s) • $faqsCount FAQ',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.text.withValues(alpha: 0.7),
                              ),
                            ),
                            trailing: PopupMenuButton<String>(
                              color: colors.cardBackground,
                              onSelected: (val) {
                                if (val == 'preview') {
                                  ModuleHelpSheet.show(context, moduleKey);
                                } else if (val == 'edit') {
                                  _navigateToForm(item);
                                } else if (val == 'toggle') {
                                  _toggleDelete(item);
                                }
                              },
                              itemBuilder: (_) => [
                                if (!isDeleted)
                                  PopupMenuItem(
                                    value: 'preview',
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.visibility,
                                          size: 18,
                                          color: colors.infoColor,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Vista previa',
                                          style: TextStyle(color: colors.text),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (isAdminOrSuper && !isDeleted)
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.edit,
                                          size: 18,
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
                                if (isSuperAdmin)
                                  PopupMenuItem(
                                    value: 'toggle',
                                    child: Row(
                                      children: [
                                        Icon(
                                          isDeleted
                                              ? Icons.restore_from_trash
                                              : Icons.delete_outline,
                                          size: 18,
                                          color: isDeleted
                                              ? colors.successColor
                                              : colors.errorColor,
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
                            onTap: isDeleted
                                ? null
                                : () =>
                                      ModuleHelpSheet.show(context, moduleKey),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}
