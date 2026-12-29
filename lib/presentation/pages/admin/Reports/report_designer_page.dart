import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_inputs.dart';

/// Diseñador de plantillas de reportes dinámicos para exportación nativa .xlsx y gráficas de tendencias.
/// Permite vincular un formulario origen (RecordType) y elegir las columnas variables a consolidar.
class ReportDesignerPage extends StatefulWidget {
  final Map<String, dynamic>? existingReport;

  /// Inicializa el diseñador en modo creación o edición de plantilla existente.
  const ReportDesignerPage({super.key, this.existingReport});

  @override
  State<ReportDesignerPage> createState() => _ReportDesignerPageState();
}

class _ReportDesignerPageState extends State<ReportDesignerPage> {
  final ApiService _api = ApiService();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();

  int? _selectedRecordTypeId;
  String? _selectedRecordTypeName;
  List<dynamic> _availableRecordTypes = [];
  List<dynamic> _availableColumns = [];
  List<String> _selectedColumns = [];

  bool _isSaving = false;
  bool _isLoadingInitial = true;
  bool _isLoadingColumns = false;

  /// Carga los formularios origen disponibles e hidrata la plantilla si es edición.
  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  /// Libera los controladores de nombre y descripción al cerrar el diseñador.
  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  /// Obtiene las plantillas de formularios activas y la configuración actual del reporte en edición.
  Future<void> _loadInitialData() async {
    try {
      final rtData = await _api.get(ApiConstants.recordTypes);
      _availableRecordTypes = rtData is List
          ? rtData.where((r) => r is Map && r['isDeleted'] != true).toList()
          : [];

      if (widget.existingReport != null) {
        final e = widget.existingReport!;
        _nameCtrl.text = (e['name'] ?? '').toString();
        _descCtrl.text = (e['description'] ?? '').toString();

        dynamic configRaw = e['configuration'];
        if (configRaw is String) {
          try {
            configRaw = jsonDecode(configRaw);
          } catch (_) {}
        }

        if (configRaw is Map) {
          _selectedRecordTypeId = configRaw['recordTypeId'] as int?;
          if (configRaw['selectedColumns'] is List) {
            _selectedColumns = List<String>.from(
              configRaw['selectedColumns'] as List,
            );
          }
          if (_selectedRecordTypeId != null) {
            final found = _availableRecordTypes.firstWhere(
              (rt) => rt['id'] == _selectedRecordTypeId,
              orElse: () => null,
            );
            if (found != null) {
              _selectedRecordTypeName = found['name']?.toString();
            }
            await _fetchColumns(_selectedRecordTypeId!);
          }
        }
      }

      if (mounted) setState(() => _isLoadingInitial = false);
    } catch (_) {
      if (mounted) setState(() => _isLoadingInitial = false);
    }
  }

  /// Consulta las columnas fijas y dinámicas disponibles para el RecordType seleccionado.
  Future<void> _fetchColumns(int recordTypeId) async {
    setState(() => _isLoadingColumns = true);
    try {
      final cols = await _api.get(
        '${ApiConstants.reports}/available-columns/$recordTypeId',
      );
      if (!mounted) return;
      setState(() {
        _availableColumns = cols is List ? cols : [];
        for (final col in _availableColumns) {
          if (col is Map &&
              col['isRequired'] == true &&
              !_selectedColumns.contains(col['key'])) {
            _selectedColumns.add(col['key'].toString());
          }
        }
        _isLoadingColumns = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingColumns = false);
    }
  }

  /// Abre el modal buscador de formularios origen (RecordType).
  void _openRecordTypeSearchModal(AppThemeColors colors) {
    showDialog<void>(
      context: context,
      builder: (_) => _RecordTypeSearchModal(
        recordTypes: _availableRecordTypes,
        colors: colors,
        onSelected: (selected) {
          final int id = selected['id'] as int;
          setState(() {
            _selectedRecordTypeId = id;
            _selectedRecordTypeName = selected['name']?.toString();
            _selectedColumns.clear();
          });
          _fetchColumns(id);
        },
      ),
    );
  }

  /// Valida campos y columnas seleccionadas y persiste la plantilla en /api/reports.
  Future<void> _save() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    if (!_formKey.currentState!.validate()) return;

    if (_selectedRecordTypeId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Seleccione el Origen de Datos (Formulario/Evento).',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.warningColor,
        ),
      );
      return;
    }

    if (_selectedColumns.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Seleccione al menos una columna para el reporte.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.warningColor,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    final payload = <String, dynamic>{
      'name': _nameCtrl.text.trim(),
      'description': _descCtrl.text.trim(),
      'typeReport': 4,
      'configuration': {
        'recordTypeId': _selectedRecordTypeId,
        'selectedColumns': _selectedColumns,
      },
    };

    try {
      if (widget.existingReport == null) {
        await _api.post(ApiConstants.reports, payload);
      } else {
        await _api.put(
          '${ApiConstants.reports}/${widget.existingReport!['id']}',
          payload,
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Plantilla de reporte guardada exitosamente.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.successColor,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceAll('Exception: ', ''),
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Construye el diseñador de plantilla de reportes con selección de origen y columnas.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final sectionTitleStyle = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.bold,
      color: colors.text.withValues(alpha: 0.85),
    );

    return MasterLayout(
      title: widget.existingReport != null
          ? 'Editar Plantilla Reporte'
          : 'Nueva Plantilla Reporte',
      mode: PageMode.form,
      onSave: _save,
      isSaving: _isSaving,
      helpModuleKey: 'report_designer',
      child: _isLoadingInitial
          ? Center(
              child: CircularProgressIndicator(color: colors.iconBackground),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppTextField(
                      controller: _nameCtrl,
                      label: 'Nombre de la Plantilla *',
                      prefixIcon: Icons.table_chart,
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Requerido' : null,
                    ),
                    AppTextField(
                      controller: _descCtrl,
                      label: 'Descripción (Opcional)',
                      prefixIcon: Icons.description,
                      maxLines: 2,
                    ),
                    const Divider(height: 35),
                    Text(
                      '1. Seleccione Origen de Datos',
                      style: sectionTitleStyle,
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: () => _openRecordTypeSearchModal(colors),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: colors.cardBackground,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _selectedRecordTypeId == null
                                ? colors.cardBorder
                                : colors.iconBackground,
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.assignment_outlined,
                              color: colors.iconBackground,
                              size: 22,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Formulario / Tipo de Evento',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.text.withValues(alpha: 0.6),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _selectedRecordTypeName ??
                                        'Toca para buscar origen de datos...',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: _selectedRecordTypeName != null
                                          ? colors.text
                                          : colors.text.withValues(alpha: 0.5),
                                      fontWeight:
                                          _selectedRecordTypeName != null
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.search,
                              color: colors.text.withValues(alpha: 0.7),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      '2. Seleccione Columnas para Reporte',
                      style: sectionTitleStyle,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Las columnas de auditoría vienen fijas. Marque las variables que desea incluir en .xlsx y gráficas:',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.text.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 15),
                    if (_selectedRecordTypeId == null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(
                            'Seleccione un origen de datos arriba para cargar los campos disponibles.',
                            style: TextStyle(
                              color: colors.text.withValues(alpha: 0.5),
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ),
                    if (_isLoadingColumns)
                      Padding(
                        padding: const EdgeInsets.all(30),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: colors.iconBackground,
                          ),
                        ),
                      ),
                    if (!_isLoadingColumns && _availableColumns.isNotEmpty)
                      Card(
                        elevation: 0,
                        color: colors.cardBackground,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: colors.cardBorder),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _availableColumns.length,
                          separatorBuilder: (_, _) =>
                              Divider(color: colors.cardBorder, height: 1),
                          itemBuilder: (ctx, i) {
                            final col = _availableColumns[i] as Map;
                            final key = col['key'].toString();
                            final label = col['label'].toString();
                            final isDynamic = col['isDynamic'] == true;
                            final isRequired = col['isRequired'] == true;
                            final dataType = (col['dataType'] ?? 'STRING')
                                .toString();

                            return Theme(
                              data: Theme.of(context).copyWith(
                                unselectedWidgetColor: colors.inputBorder,
                              ),
                              child: CheckboxListTile(
                                enabled: !isRequired,
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: colors.text,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    if (isDynamic)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.iconBackground
                                              .withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          dataType,
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: colors.iconBackground,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                subtitle: Text(
                                  isRequired
                                      ? 'Columna obligatoria de auditoría'
                                      : 'Variable de datos ($key)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.text.withValues(alpha: 0.6),
                                  ),
                                ),
                                value: _selectedColumns.contains(key),
                                activeColor: colors.iconBackground,
                                checkColor: colors.iconColor,
                                onChanged: isRequired
                                    ? null
                                    : (bool? checked) {
                                        setState(() {
                                          if (checked == true) {
                                            _selectedColumns.add(key);
                                          } else {
                                            _selectedColumns.remove(key);
                                          }
                                        });
                                      },
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Modal buscador de plantillas de formularios origen para el Constructor de Reportes.
class _RecordTypeSearchModal extends StatefulWidget {
  final List<dynamic> recordTypes;
  final AppThemeColors colors;
  final ValueChanged<Map<String, dynamic>> onSelected;

  const _RecordTypeSearchModal({
    required this.recordTypes,
    required this.colors,
    required this.onSelected,
  });

  @override
  State<_RecordTypeSearchModal> createState() => _RecordTypeSearchModalState();
}

class _RecordTypeSearchModalState extends State<_RecordTypeSearchModal> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.recordTypes.where((rt) {
      final name = (rt['name'] ?? '').toString().toLowerCase();
      return name.contains(_query.toLowerCase());
    }).toList();

    return Dialog(
      backgroundColor: widget.colors.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: widget.colors.cardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Buscar Origen de Datos',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: widget.colors.text,
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: widget.colors.text),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              autofocus: true,
              style: TextStyle(color: widget.colors.text, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Ej. Dominical, Célula, Asistencia...',
                hintStyle: TextStyle(
                  color: widget.colors.text.withValues(alpha: 0.5),
                  fontSize: 13,
                ),
                prefixIcon: Icon(
                  Icons.search,
                  color: widget.colors.iconBackground,
                  size: 20,
                ),
                filled: true,
                fillColor: widget.colors.inputBackground,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onChanged: (val) => setState(() => _query = val),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          'No se encontraron coincidencias.',
                          style: TextStyle(
                            color: widget.colors.text.withValues(alpha: 0.5),
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) =>
                          Divider(color: widget.colors.cardBorder, height: 1),
                      itemBuilder: (ctx, idx) {
                        final item = Map<String, dynamic>.from(
                          filtered[idx] as Map,
                        );
                        return ListTile(
                          title: Text(
                            (item['name'] ?? '').toString(),
                            style: TextStyle(
                              color: widget.colors.text,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            (item['description'] ?? 'Formulario Activo')
                                .toString(),
                            style: TextStyle(
                              color: widget.colors.text.withValues(alpha: 0.6),
                              fontSize: 11,
                            ),
                          ),
                          onTap: () {
                            widget.onSelected(item);
                            Navigator.pop(context);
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
