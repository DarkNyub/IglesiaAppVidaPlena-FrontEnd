import 'dart:async';
import 'package:excel/excel.dart' hide Border;
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/system_role_manager.dart';
import '../../../../core/user_session.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_network_image.dart';
import '../../../widgets/ui_components/organization_structure_selector.dart';
import '../Users/user_form_page.dart';
import 'member_bulk_upload_page.dart';
import 'member_form_page.dart';

/// Directorio de miembros con paginación y filtros en servidor, privacidad reforzada y exportación nativa .xlsx.
/// Respeta la matriz de roles: Lider consulta su rama y agrega/carga nuevos; Admin edita; SuperAdmin da de baja/reactiva.
class MemberListPage extends StatefulWidget {
  const MemberListPage({super.key});

  @override
  State<MemberListPage> createState() => _MemberListPageState();
}

class _MemberListPageState extends State<MemberListPage> {
  final ApiService _api = ApiService();
  final GenericRepository _repo = GenericRepository(
    endpoint: ApiConstants.members,
  );
  final ScrollController _scrollCtrl = ScrollController();
  final UserSession _session = UserSession();

  List<dynamic> _items = [];
  List<dynamic> _structures = [];

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isExporting = false;
  bool _hasNextPage = false;
  int _currentPage = 1;
  int _totalCount = 0;

  String _currentQuery = '';
  String _sortBy = 'name';
  bool _ascending = true;
  String? _statusFilter;
  int? _structureFilterId;
  bool? _hasUserFilter;

  bool _showSensitiveData = false;
  Timer? _searchDebounce;

  /// Inicializa estructuras de filtro, primera página del directorio y listener de scroll infinito.
  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadStructures();
    _loadPage(reset: true);
  }

  /// Libera el temporizador de búsqueda y el controlador de scroll al salir de la pantalla.
  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  /// Dispara la carga incremental de la siguiente página cuando el usuario se acerca al final.
  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
            _scrollCtrl.position.maxScrollExtent - 220 &&
        !_isLoading &&
        !_isLoadingMore &&
        _hasNextPage) {
      _loadPage(reset: false);
    }
  }

  /// Carga el árbol de estructuras visibles del actor para el filtro por sede/red/grupo.
  Future<void> _loadStructures() async {
    try {
      final res = await _api.get(ApiConstants.organizationStructures);
      if (!mounted) return;
      setState(() {
        _structures = res is List
            ? res.where((s) => s is Map && s['isDeleted'] != true).toList()
            : [];
      });
    } catch (_) {}
  }

  /// Construye los parámetros de consulta compartidos entre paginación y exportación .xlsx.
  Map<String, String> _buildQueryParams(int page, {int? pageSize}) {
    return <String, String>{
      'page': page.toString(),
      if (pageSize != null) 'pageSize': pageSize.toString(),
      'sortBy': _sortBy,
      'ascending': _ascending.toString(),
      if (_currentQuery.trim().isNotEmpty) 'search': _currentQuery.trim(),
      if (_statusFilter != null) 'status': _statusFilter!,
      if (_structureFilterId != null)
        'structureId': _structureFilterId.toString(),
      if (_hasUserFilter != null) 'hasUserAccount': _hasUserFilter.toString(),
    };
  }

  /// Consulta GET /api/members/paged aplicando filtros en servidor y RLS descendente.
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
    final queryStr = Uri(queryParameters: _buildQueryParams(targetPage)).query;

    try {
      final response = await _api.get('${ApiConstants.membersPaged}?$queryStr');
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

  /// Aplica debounce de 350 ms a la búsqueda en servidor del directorio.
  void _onSearchChanged(String query) {
    _currentQuery = query;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _loadPage(reset: true);
    });
  }

  /// Navega al formulario de miembro y refresca la lista si hubo cambios.
  Future<void> _navigateToForm([Map<String, dynamic>? item]) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => MemberFormPage(existingMember: item)),
    );
    if (result == true && mounted) {
      _loadPage(reset: true);
    }
  }

  /// Abre la pantalla de Carga Masiva Unificada (.xlsx de 2 pestañas + .txt) y refresca al volver.
  Future<void> _openBulkUploadPage() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const MemberBulkUploadPage()),
    );
    if (result == true && mounted) {
      _loadPage(reset: true);
    }
  }

  /// Consulta la cuenta de usuario vinculada y abre su ficha en UserFormPage.
  Future<void> _navigateToUser(Map<String, dynamic> userSimple) async {
    final userRepo = GenericRepository(endpoint: ApiConstants.users);
    try {
      final userFull = await userRepo.getById(userSimple['id'] as int);
      if (!mounted) return;
      if (userFull is Map<String, dynamic>) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UserFormPage(existingUser: userFull),
          ),
        );
      }
    } catch (e) {
      if (mounted) _showSnackbar('Error cargando usuario: $e', isError: true);
    }
  }

  /// Alterna estado activo/inactivo del miembro (exclusivo de SuperAdmin).
  Future<void> _toggleMemberStatus(Map<String, dynamic> item) async {
    try {
      await _repo.customPost(item['id'] as int, 'toggle-status');
      if (!mounted) return;
      final wasDeleted = item['isDeleted'] == true;
      _showSnackbar(
        wasDeleted
            ? 'Miembro reactivado (su cuenta de usuario permanece suspendida hasta activación explícita).'
            : 'Miembro dado de baja y cuenta desactivada.',
      );
      _loadPage(reset: true);
    } catch (e) {
      if (mounted) {
        _showSnackbar(
          e.toString().replaceAll('Exception: ', ''),
          isError: true,
        );
      }
    }
  }

  /// Copia datos sensibles al portapapeles únicamente cuando el modo privacidad está visible.
  void _copyToClipboard(String text, String label) {
    if (!_showSensitiveData) {
      _showSnackbar(
        'Activa "Mostrar Privacidad" para copiar datos de contacto.',
        isWarning: true,
      );
      return;
    }
    if (text.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    _showSnackbar('$label copiado al portapapeles.');
  }

  /// Exporta el directorio filtrado completo en formato nativo Excel (.xlsx) reemplazando CSV.
  Future<void> _exportToXlsx() async {
    if (_totalCount == 0) {
      _showSnackbar('No hay miembros para exportar.', isWarning: true);
      return;
    }

    setState(() => _isExporting = true);
    try {
      final List<dynamic> allFiltered = [];
      int page = 1;
      bool hasMore = true;

      while (hasMore) {
        final queryStr = Uri(
          queryParameters: _buildQueryParams(page, pageSize: 100),
        ).query;
        final res = await _api.get('${ApiConstants.membersPaged}?$queryStr');
        if (res is Map<String, dynamic>) {
          final pageItems = (res['items'] as List<dynamic>?) ?? [];
          allFiltered.addAll(pageItems);
          hasMore = res['hasNextPage'] == true;
          page++;
        } else {
          hasMore = false;
        }
      }

      if (allFiltered.isEmpty) {
        if (mounted) {
          _showSnackbar('No hay miembros para exportar.', isWarning: true);
        }
        return;
      }

      final excel = Excel.createExcel();
      const sheetName = 'Directorio_Miembros';
      final defaultSheet = excel.getDefaultSheet();
      final sheet = excel[sheetName];
      if (defaultSheet != null && defaultSheet != sheetName) {
        excel.delete(defaultSheet);
      }

      sheet.appendRow(<CellValue?>[
        TextCellValue('ID'),
        TextCellValue('Nombres'),
        TextCellValue('Apellidos'),
        TextCellValue('Documento'),
        TextCellValue('Teléfono'),
        TextCellValue('Email'),
        TextCellValue('Dirección'),
        TextCellValue('Estado'),
        TextCellValue('Tiene Usuario'),
        TextCellValue('Cargos y Estructuras'),
      ]);

      for (final raw in allFiltered) {
        final item = raw as Map;
        final rolesList = (item['rolesSummary'] as List<dynamic>?) ?? [];
        final rolesFormatted = rolesList.map((r) => r.toString()).join(' ; ');

        sheet.appendRow(<CellValue?>[
          IntCellValue((item['id'] as int?) ?? 0),
          TextCellValue((item['firstName'] ?? '').toString()),
          TextCellValue((item['lastName'] ?? '').toString()),
          TextCellValue((item['document'] ?? '').toString()),
          TextCellValue((item['phone'] ?? '').toString()),
          TextCellValue((item['email'] ?? '').toString()),
          TextCellValue((item['address'] ?? '').toString()),
          TextCellValue(item['isDeleted'] == true ? 'INACTIVO' : 'ACTIVO'),
          TextCellValue(item['hasUserAccount'] == true ? 'SÍ' : 'NO'),
          TextCellValue(rolesFormatted),
        ]);
      }

      final encoded = excel.encode();
      if (encoded == null) {
        throw Exception('No se pudo codificar el archivo Excel.');
      }

      final fileName =
          'Directorio_Miembros_${DateTime.now().millisecondsSinceEpoch}';
      await FileSaver.instance.saveAs(
        name: fileName,
        bytes: Uint8List.fromList(encoded),
        fileExtension: 'xlsx',
        mimeType: MimeType.microsoftExcel,
      );

      if (mounted) {
        _showSnackbar(
          'Directorio exportado en Excel (.xlsx): ${allFiltered.length} miembro(s).',
        );
      }
    } catch (e) {
      if (mounted) {
        _showSnackbar(
          'Error al exportar: ${e.toString().replaceAll('Exception: ', '')}',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  /// Abre el modal de filtros por Sede/Estructura, Cuenta de Usuario y Estado.
  void _showFiltersBottomSheet(AppThemeColors colors, bool isAdminOrSuper) {
    String? tempStatus = _statusFilter;
    int? tempStructureId = _structureFilterId;
    bool? tempHasUser = _hasUserFilter;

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
                  'Filtrar Miembros',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: colors.text,
                  ),
                ),
                const SizedBox(height: 16),
                if (isAdminOrSuper) ...[
                  DropdownButtonFormField<String?>(
                    initialValue: tempStatus,
                    dropdownColor: colors.cardBackground,
                    style: TextStyle(color: colors.text),
                    decoration: const InputDecoration(labelText: 'Estado'),
                    items: const [
                      DropdownMenuItem(value: null, child: Text('Todos')),
                      DropdownMenuItem(value: 'active', child: Text('Activos')),
                      DropdownMenuItem(
                        value: 'deleted',
                        child: Text('Dados de baja'),
                      ),
                    ],
                    onChanged: (v) => setModalState(() => tempStatus = v),
                  ),
                  const SizedBox(height: 14),
                ],
                DropdownButtonFormField<bool?>(
                  initialValue: tempHasUser,
                  dropdownColor: colors.cardBackground,
                  style: TextStyle(color: colors.text),
                  decoration: const InputDecoration(
                    labelText: 'Cuenta de Acceso',
                  ),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Todos')),
                    DropdownMenuItem(
                      value: true,
                      child: Text('Con cuenta de usuario'),
                    ),
                    DropdownMenuItem(
                      value: false,
                      child: Text('Sin cuenta de usuario'),
                    ),
                  ],
                  onChanged: (v) => setModalState(() => tempHasUser = v),
                ),
                const SizedBox(height: 14),
                if (_structures.isNotEmpty)
                  OrganizationStructureSelector(
                    label: 'Sede / Red / Grupo',
                    value: tempStructureId,
                    structures: _structures,
                    allowNull: true,
                    nullLabel: 'Todas las estructuras visibles',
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
                            _structureFilterId = null;
                            _hasUserFilter = null;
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
                            _structureFilterId = tempStructureId;
                            _hasUserFilter = tempHasUser;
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

  /// Muestra un diálogo compacto con todos los cargos asignados al miembro seleccionado.
  void _showRolesPopup(List<dynamic> rolesSummary, AppThemeColors colors) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.cardBackground,
        title: Text(
          'Cargos y Estructuras',
          style: TextStyle(color: colors.text, fontWeight: FontWeight.bold),
        ),
        content: rolesSummary.isEmpty
            ? Text(
                'Sin cargos asignados.',
                style: TextStyle(color: colors.text.withValues(alpha: 0.7)),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: rolesSummary
                    .map(
                      (r) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Icon(
                              Icons.verified_user,
                              size: 16,
                              color: colors.iconBackground,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                r.toString(),
                                style: TextStyle(color: colors.text),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  /// Muestra SnackBar flotante de confirmación, advertencia o error.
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

  /// Retorna la cantidad de filtros activos para el indicador superior.
  int get _activeFilterCount =>
      (_statusFilter != null ? 1 : 0) +
      (_structureFilterId != null ? 1 : 0) +
      (_hasUserFilter != null ? 1 : 0);

  /// Construye el directorio paginado de miembros con filtros, privacidad, exportación .xlsx y carga masiva.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final isSuperAdmin = SystemRoles.isSuperAdmin(_session.role);
    final isAdminOrSuper = SystemRoles.isAdminOrSuper(_session.role);

    return MasterLayout(
      title: 'Directorio de Miembros',
      mode: PageMode.list,
      enableSearch: true,
      onSearch: _onSearchChanged,
      enableSort: true,
      sortOptions: const [
        SortOption('Nombre Completo', 'name'),
        SortOption('Email', 'email'),
        SortOption('Estado', 'status'),
      ],
      onSort: (val, asc) {
        _sortBy = val;
        _ascending = asc;
        _loadPage(reset: true);
      },
      onAdd: () => _navigateToForm(),
      customActions: [
        MasterAction(
          label: _showSensitiveData
              ? 'Ocultar Privacidad'
              : 'Mostrar Privacidad',
          icon: _showSensitiveData ? Icons.visibility_off : Icons.visibility,
          onPressed: () =>
              setState(() => _showSensitiveData = !_showSensitiveData),
        ),
        MasterAction(
          label: _isExporting ? 'Exportando...' : 'Exportar Excel (.xlsx)',
          icon: Icons.download,
          onPressed: () {
            if (!_isLoading && !_isExporting) _exportToXlsx();
          },
        ),
        MasterAction(
          label: 'Carga Masiva Unificada',
          icon: Icons.upload_file,
          onPressed: () {
            if (!_isLoading) _openBulkUploadPage();
          },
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
                  'Mostrando ${_items.length} de $_totalCount miembro(s)',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.text.withValues(alpha: 0.7),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                if (_isExporting)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                TextButton.icon(
                  onPressed: () =>
                      _showFiltersBottomSheet(colors, isAdminOrSuper),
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
                                  'No se encontraron miembros.',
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
                              return _MemberCardItem(
                                item: item,
                                colors: colors,
                                canEdit: isAdminOrSuper,
                                canToggleStatus: isSuperAdmin,
                                showSensitiveData: _showSensitiveData,
                                onEdit: () => _navigateToForm(item),
                                onToggle: () => _toggleMemberStatus(item),
                                onUser: () {
                                  final linkedUser = item['linkedUser'];
                                  if (linkedUser is Map<String, dynamic>) {
                                    _navigateToUser(linkedUser);
                                  }
                                },
                                onShowRoles: () => _showRolesPopup(
                                  (item['rolesSummary'] as List<dynamic>?) ??
                                      [],
                                  colors,
                                ),
                                onCopy: _copyToClipboard,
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

/// Tarjeta individual de miembro con avatar R2 cacheado, enmascaramiento de datos sensibles y roles.
class _MemberCardItem extends StatelessWidget {
  final Map<String, dynamic> item;
  final AppThemeColors colors;
  final bool canEdit;
  final bool canToggleStatus;
  final bool showSensitiveData;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onUser;
  final VoidCallback onShowRoles;
  final void Function(String text, String label) onCopy;

  const _MemberCardItem({
    required this.item,
    required this.colors,
    required this.canEdit,
    required this.canToggleStatus,
    required this.showSensitiveData,
    required this.onEdit,
    required this.onToggle,
    required this.onUser,
    required this.onShowRoles,
    required this.onCopy,
  });

  /// Enmascara documentos, teléfonos o correos cuando el modo privacidad está cerrado.
  String _mask(String raw) {
    if (showSensitiveData || raw.isEmpty) return raw;
    if (raw.length <= 4) return '****';
    return '${raw.substring(0, 2)}****${raw.substring(raw.length - 2)}';
  }

  @override
  Widget build(BuildContext context) {
    final fullName = '${item['firstName'] ?? ''} ${item['lastName'] ?? ''}'
        .trim();
    final document = (item['document'] ?? '').toString();
    final phone = (item['phone'] ?? '').toString();
    final email = (item['email'] ?? '').toString();
    final bool isDeleted = item['isDeleted'] == true;
    final bool hasUser = item['hasUserAccount'] == true;
    final List<dynamic> rolesSummary =
        (item['rolesSummary'] as List<dynamic>?) ?? [];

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
        padding: const EdgeInsets.all(12),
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
                      imageUrl: item['photoUrl']?.toString(),
                      width: 48,
                      height: 48,
                      fallback: Center(
                        child: Text(
                          fullName.isNotEmpty ? fullName[0].toUpperCase() : 'M',
                          style: TextStyle(
                            color: colors.iconColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: (isDeleted ? colors.errorColor : colors.successColor)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    isDeleted ? 'INACTIVO' : 'ACTIVO',
                    style: TextStyle(
                      fontSize: 8,
                      fontWeight: FontWeight.bold,
                      color: isDeleted
                          ? colors.errorColor
                          : colors.successColor,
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
                    children: [
                      Expanded(
                        child: Text(
                          fullName,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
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
                      if (canEdit || canToggleStatus)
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
                              if (val == 'edit') onEdit();
                              if (val == 'toggle') onToggle();
                            },
                            itemBuilder: (_) => [
                              if (canEdit && !isDeleted)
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
                              if (canToggleStatus)
                                PopupMenuItem(
                                  value: 'toggle',
                                  child: Row(
                                    children: [
                                      Icon(
                                        isDeleted
                                            ? Icons.restore_from_trash
                                            : Icons.person_off,
                                        size: 16,
                                        color: isDeleted
                                            ? colors.successColor
                                            : colors.errorColor,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isDeleted ? 'Reactivar' : 'Dar de baja',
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
                  const SizedBox(height: 4),
                  if (document.isNotEmpty)
                    _buildContactRow(
                      Icons.badge_outlined,
                      _mask(document),
                      () => onCopy(document, 'Documento'),
                    ),
                  if (phone.isNotEmpty)
                    _buildContactRow(
                      Icons.phone,
                      _mask(phone),
                      () => onCopy(phone, 'Teléfono'),
                    ),
                  if (email.isNotEmpty)
                    _buildContactRow(
                      Icons.email_outlined,
                      _mask(email),
                      () => onCopy(email, 'Email'),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      InkWell(
                        onTap: onShowRoles,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.text.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: colors.cardBorder),
                          ),
                          child: Text(
                            rolesSummary.isEmpty
                                ? 'Sin cargos'
                                : '${rolesSummary.first}${rolesSummary.length > 1 ? ' (+${rolesSummary.length - 1})' : ''}',
                            style: TextStyle(
                              fontSize: 10,
                              color: colors.text.withValues(alpha: 0.85),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (hasUser && canEdit)
                        InkWell(
                          onTap: onUser,
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colors.iconBackground,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.account_circle,
                                  size: 11,
                                  color: colors.iconColor,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Cuenta',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: colors.iconColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Construye una línea de contacto que permite copiar solo si el modo privacidad está desbloqueado.
  Widget _buildContactRow(IconData icon, String display, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Row(
          children: [
            Icon(icon, size: 12, color: colors.text.withValues(alpha: 0.55)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                display,
                style: TextStyle(
                  fontSize: 12,
                  color: colors.text.withValues(alpha: 0.78),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
