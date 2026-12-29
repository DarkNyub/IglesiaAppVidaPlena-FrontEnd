import 'package:flutter/material.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_inputs.dart';

/// Diseñador de plantillas de formularios dinámicos con targeting organizacional y campos reordenables.
/// Opera bajo la regla 100% enteros (sin DECIMAL), soporta fórmulas vivas y migra a onReorderItem.
class RecordTypeFormPage extends StatefulWidget {
  final Map<String, dynamic>? existingRecordType;

  /// Inicializa el diseñador para crear una nueva plantilla o editar una existente.
  const RecordTypeFormPage({super.key, this.existingRecordType});

  @override
  State<RecordTypeFormPage> createState() => _RecordTypeFormPageState();
}

class _RecordTypeFormPageState extends State<RecordTypeFormPage> {
  static const List<String> _dataTypes = [
    'STRING',
    'INT',
    'BOOL',
    'DATE',
    'IMAGE_GALLERY',
    'MEMBER_SELECTION',
    'FORMULA',
  ];

  static const List<String> _memberSelectionModes = [
    'NETWORK_LEADERS',
    'GROUP_MEMBERS',
    'ALL_BRANCH_MEMBERS',
  ];

  final ApiService _api = ApiService();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final ScrollController _scrollCtrl = ScrollController();

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();

  int? _targetOrgTypeId;
  int? _targetRoleId;
  List<dynamic> _orgTypes = [];
  List<dynamic> _churchRoles = [];
  List<Map<String, dynamic>> _fields = [];

  bool _isSaving = false;
  bool _isLoadingInitial = true;
  int _tempIdCounter = 0;

  /// Genera una clave temporal estable para cada tarjeta dentro de ReorderableListView.
  String _generateUiId() {
    _tempIdCounter++;
    return '${DateTime.now().millisecondsSinceEpoch}_$_tempIdCounter';
  }

  /// Carga catálogos de targeting (Tipos de Organización y Cargos) e hidrata campos en edición.
  @override
  void initState() {
    super.initState();
    _loadCatalogs();
  }

  /// Libera los controladores de texto y scroll al salir del diseñador.
  @override
  void dispose() {
    _scrollCtrl.dispose();
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  /// Consulta los catálogos activos para el targeting del formulario.
  Future<void> _loadCatalogs() async {
    try {
      final responses = await Future.wait([
        _api.get(ApiConstants.organizationTypes),
        _api.get(ApiConstants.churchRoles),
      ]);

      if (!mounted) return;
      setState(() {
        final currentTargetOrg =
            widget.existingRecordType?['targetOrganizationTypeId'];
        _orgTypes = responses[0] is List
            ? (responses[0] as List)
                  .where(
                    (e) =>
                        e is Map &&
                        (e['isDeleted'] != true ||
                            (currentTargetOrg != null &&
                                e['id'] == currentTargetOrg)),
                  )
                  .toList()
            : [];

        final currentTargetRole =
            widget.existingRecordType?['targetFunctionRoleId'];
        _churchRoles = responses[1] is List
            ? (responses[1] as List)
                  .where(
                    (e) =>
                        e is Map &&
                        (e['isDeleted'] != true ||
                            (currentTargetRole != null &&
                                e['id'] == currentTargetRole)),
                  )
                  .toList()
            : [];

        if (widget.existingRecordType != null) {
          _initFormData();
        }
        _isLoadingInitial = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingInitial = false);
    }
  }

  /// Hidrata cabecera, targeting y campos existentes normalizando tipos heredados (DECIMAL->INT, TEXT->STRING).
  void _initFormData() {
    final e = widget.existingRecordType!;
    _nameCtrl.text = (e['name'] ?? '').toString();
    _descCtrl.text = (e['description'] ?? '').toString();
    _targetOrgTypeId = e['targetOrganizationTypeId'] as int?;
    _targetRoleId = e['targetFunctionRoleId'] as int?;

    final rawFields = e['fields'];
    if (rawFields is List) {
      _fields = rawFields
          .whereType()
          .map((x) => Map<String, dynamic>.from(x))
          .toList();

      for (final f in _fields) {
        f['uiId'] = _generateUiId();
        var dt = (f['dataType'] ?? 'STRING').toString().toUpperCase();
        if (dt == 'IMAGE') dt = 'IMAGE_GALLERY';
        if (dt == 'TEXT') dt = 'STRING';
        if (dt == 'DECIMAL' || dt == 'FLOAT' || dt == 'MONEY') dt = 'INT';
        if (!_dataTypes.contains(dt)) dt = 'STRING';
        f['dataType'] = dt;
        f['isFormula'] = dt == 'FORMULA';
      }
    }
  }

  /// Agrega un nuevo campo dinámico al final de la plantilla.
  void _addField() {
    setState(() {
      _fields.add({
        'uiId': _generateUiId(),
        'name': '',
        'label': '',
        'dataType': 'STRING',
        'isRequired': false,
        'isFormula': false,
        'formulaExpression': '',
        'memberSelectionLogic': 'NETWORK_LEADERS',
        'fieldOrder': _fields.length + 1,
      });
    });
  }

  /// Retira un campo de la lista local por índice.
  void _removeField(int index) {
    setState(() => _fields.removeAt(index));
  }

  /// Genera automáticamente una clave snake_case sugerida a partir de la etiqueta visual del campo.
  String _slugifyLabel(String label) {
    return label
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[áàäâ]'), 'a')
        .replaceAll(RegExp(r'[éèëê]'), 'e')
        .replaceAll(RegExp(r'[íìïî]'), 'i')
        .replaceAll(RegExp(r'[óòöô]'), 'o')
        .replaceAll(RegExp(r'[úùüû]'), 'u')
        .replaceAll('ñ', 'n')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
  }

  /// Retorna las variables numéricas (INT/FORMULA) ya definidas para insertarlas fácilmente en fórmulas.
  List<String> _numericVariableNames(String excludeName) {
    return _fields
        .where((f) {
          final dt = (f['dataType'] ?? '').toString().toUpperCase();
          final name = (f['name'] ?? '').toString().trim();
          return (dt == 'INT' || dt == 'FORMULA') &&
              name.isNotEmpty &&
              name != excludeName;
        })
        .map((f) => f['name'].toString().trim())
        .toList();
  }

  /// Valida el formulario con SnackBar + auto-scroll y persiste la plantilla completa en /api/record-types.
  Future<void> _save() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    if (!_formKey.currentState!.validate()) {
      _scrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Revisa los campos obligatorios marcados antes de guardar.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.warningColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_fields.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Agrega al menos un campo al formulario.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.warningColor,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    final List<Map<String, dynamic>> cleanFields = [];
    for (int i = 0; i < _fields.length; i++) {
      final f = Map<String, dynamic>.from(_fields[i]);
      final dt = (f['dataType'] ?? 'STRING').toString().toUpperCase();
      final rawName = (f['name'] ?? '').toString().trim();
      final rawLabel = (f['label'] ?? '').toString().trim();
      final resolvedName = rawName.isNotEmpty
          ? rawName.toLowerCase()
          : _slugifyLabel(rawLabel);

      cleanFields.add({
        if (widget.existingRecordType != null)
          'recordTypeId': widget.existingRecordType!['id'],
        'name': resolvedName,
        'label': rawLabel.isNotEmpty ? rawLabel : resolvedName,
        'dataType': dt,
        'isFormula': dt == 'FORMULA',
        'formulaExpression': dt == 'FORMULA'
            ? (f['formulaExpression'] ?? '').toString().trim()
            : null,
        'memberSelectionLogic': dt == 'MEMBER_SELECTION'
            ? (f['memberSelectionLogic'] ?? 'NETWORK_LEADERS').toString()
            : null,
        'isRequired': f['isRequired'] == true,
        'fieldOrder': i + 1,
      });
    }

    final payload = <String, dynamic>{
      'id': widget.existingRecordType?['id'],
      'name': _nameCtrl.text.trim(),
      'description': _descCtrl.text.trim(),
      'targetOrganizationTypeId': _targetOrgTypeId,
      'targetFunctionRoleId': _targetRoleId,
      'fields': cleanFields,
    };

    try {
      if (widget.existingRecordType == null) {
        await _api.post(ApiConstants.recordTypes, payload);
      } else {
        await _api.put(
          '${ApiConstants.recordTypes}/${widget.existingRecordType!['id']}',
          payload,
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Formulario guardado exitosamente.',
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

  /// Construye el diseñador con cabecera, targeting y lista reordenable mediante onReorderItem.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    return MasterLayout(
      title: widget.existingRecordType != null
          ? 'Editar Formulario'
          : 'Nuevo Formulario',
      mode: PageMode.form,
      onSave: _save,
      isSaving: _isSaving,
      helpModuleKey: 'record_type_form',
      child: _isLoadingInitial
          ? Center(
              child: CircularProgressIndicator(color: colors.iconBackground),
            )
          : SingleChildScrollView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppTextField(
                      controller: _nameCtrl,
                      label: 'Nombre del Formulario *',
                      prefixIcon: Icons.assignment,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'El nombre es obligatorio.'
                          : null,
                    ),
                    AppTextField(
                      controller: _descCtrl,
                      label: 'Descripción (Opcional)',
                      prefixIcon: Icons.description_outlined,
                      maxLines: 2,
                    ),
                    const Divider(height: 28),
                    Text(
                      'Visibilidad (Targeting)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colors.text,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      initialValue: _targetOrgTypeId,
                      dropdownColor: colors.cardBackground,
                      style: TextStyle(color: colors.text),
                      decoration: const InputDecoration(
                        labelText: 'Tipo de Estructura (Opcional)',
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('Global (Cualquier estructura)'),
                        ),
                        ..._orgTypes.map(
                          (t) => DropdownMenuItem<int?>(
                            value: t['id'] as int,
                            child: Text((t['name'] ?? '').toString()),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _targetOrgTypeId = v),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<int?>(
                      initialValue: _targetRoleId,
                      dropdownColor: colors.cardBackground,
                      style: TextStyle(color: colors.text),
                      decoration: const InputDecoration(
                        labelText: 'Cargo Eclesiástico Destinatario (Opcional)',
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('Todos los cargos'),
                        ),
                        ..._churchRoles.map(
                          (r) => DropdownMenuItem<int?>(
                            value: r['id'] as int,
                            child: Text((r['name'] ?? '').toString()),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _targetRoleId = v),
                    ),
                    const Divider(height: 32),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Campos Dinámicos (${_fields.length})',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: colors.text,
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: _addField,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colors.buttonBackground,
                            foregroundColor: colors.buttonText,
                          ),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Agregar Campo'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_fields.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: colors.cardBackground,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: colors.cardBorder),
                        ),
                        child: Text(
                          'Agrega campos y arrástralos desde el ícono ≡ para definir su orden.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.text.withValues(alpha: 0.65),
                          ),
                        ),
                      )
                    else
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: _fields.length,
                        onReorderItem: (oldIndex, newIndex) {
                          setState(() {
                            final moved = _fields.removeAt(oldIndex);
                            _fields.insert(newIndex, moved);
                          });
                        },
                        itemBuilder: (context, index) {
                          final field = _fields[index];
                          return _buildFieldCard(field, index, colors);
                        },
                      ),
                    const SizedBox(height: 50),
                  ],
                ),
              ),
            ),
    );
  }

  /// Renderiza la tarjeta editable de un campo con soporte para 7 tipos oficiales (100% enteros sin DECIMAL).
  Widget _buildFieldCard(
    Map<String, dynamic> field,
    int index,
    AppThemeColors colors,
  ) {
    final String uiId = field['uiId'].toString();
    final String currentType = (field['dataType'] ?? 'STRING').toString();
    final String currentName = (field['name'] ?? '').toString();
    final availableVars = _numericVariableNames(currentName);

    return Card(
      key: ValueKey(uiId),
      margin: const EdgeInsets.only(bottom: 12),
      color: colors.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.cardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Icon(
                    Icons.drag_handle,
                    color: colors.text.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Campo #${index + 1}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: colors.text,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Eliminar campo',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline, color: colors.errorColor),
                  onPressed: () => _removeField(index),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextFormField(
              initialValue: (field['label'] ?? '').toString(),
              style: TextStyle(color: colors.text),
              decoration: const InputDecoration(
                labelText: 'Etiqueta visible (ej. Total Adultos) *',
                isDense: true,
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'La etiqueta es obligatoria.'
                  : null,
              onChanged: (v) {
                field['label'] = v;
                if ((field['name'] ?? '').toString().trim().isEmpty) {
                  field['name'] = _slugifyLabel(v);
                }
              },
            ),
            const SizedBox(height: 10),
            TextFormField(
              initialValue: currentName,
              style: TextStyle(color: colors.text),
              decoration: const InputDecoration(
                labelText: 'Variable técnica (snake_case, ej. total_adultos) *',
                isDense: true,
              ),
              validator: (v) {
                final clean = (v ?? '').trim().toLowerCase();
                if (clean.isEmpty) return 'La variable técnica es obligatoria.';
                if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(clean)) {
                  return 'Solo minúsculas, números y guion bajo (iniciando con letra).';
                }
                return null;
              },
              onChanged: (v) => field['name'] = v.trim().toLowerCase(),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _dataTypes.contains(currentType)
                  ? currentType
                  : 'STRING',
              dropdownColor: colors.cardBackground,
              style: TextStyle(color: colors.text),
              decoration: const InputDecoration(
                labelText: 'Tipo de Dato (100% Enteros)',
                isDense: true,
              ),
              items: _dataTypes
                  .map(
                    (dt) =>
                        DropdownMenuItem<String>(value: dt, child: Text(dt)),
                  )
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() {
                  field['dataType'] = val;
                  field['isFormula'] = val == 'FORMULA';
                  if (val == 'MEMBER_SELECTION' &&
                      (field['memberSelectionLogic'] == null ||
                          field['memberSelectionLogic'].toString().isEmpty)) {
                    field['memberSelectionLogic'] = 'NETWORK_LEADERS';
                  }
                });
              },
            ),
            if (currentType == 'MEMBER_SELECTION') ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue:
                    _memberSelectionModes.contains(
                      field['memberSelectionLogic'],
                    )
                    ? field['memberSelectionLogic'].toString()
                    : 'NETWORK_LEADERS',
                dropdownColor: colors.cardBackground,
                style: TextStyle(color: colors.text),
                decoration: const InputDecoration(
                  labelText: 'Lógica de Lista de Miembros',
                  isDense: true,
                ),
                items: _memberSelectionModes
                    .map(
                      (m) => DropdownMenuItem<String>(value: m, child: Text(m)),
                    )
                    .toList(),
                onChanged: (v) =>
                    setState(() => field['memberSelectionLogic'] = v),
              ),
            ],
            if (currentType == 'FORMULA') ...[
              const SizedBox(height: 10),
              TextFormField(
                key: ValueKey('${uiId}_formula_${field['formulaExpression']}'),
                initialValue: (field['formulaExpression'] ?? '').toString(),
                style: TextStyle(color: colors.text),
                decoration: const InputDecoration(
                  labelText: 'Expresión de Fórmula (ej. [adultos] + [ninos]) *',
                  helperText:
                      'Solo variables INT/FORMULA, enteros y operadores + - * / ()',
                  isDense: true,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Define la expresión de la fórmula.'
                    : null,
                onChanged: (v) => field['formulaExpression'] = v,
              ),
              if (availableVars.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: availableVars
                      .map(
                        (vName) => ActionChip(
                          label: Text(
                            '[$vName]',
                            style: TextStyle(color: colors.text, fontSize: 11),
                          ),
                          onPressed: () {
                            setState(() {
                              final prev = (field['formulaExpression'] ?? '')
                                  .toString();
                              field['formulaExpression'] = prev.isEmpty
                                  ? '[$vName]'
                                  : '$prev + [$vName]';
                            });
                          },
                        ),
                      )
                      .toList(),
                ),
              ],
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                'Campo obligatorio',
                style: TextStyle(color: colors.text, fontSize: 13),
              ),
              value: field['isRequired'] == true,
              activeThumbColor: colors.iconBackground,
              onChanged: (v) => setState(() => field['isRequired'] = v),
            ),
          ],
        ),
      ),
    );
  }
}
