import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:math_expressions/math_expressions.dart' hide Stack;
import '../../core/app_theme_colors.dart';
import '../../core/constants/api_constants.dart';
import '../../data/repositories/generic_repository.dart';
import '../../data/services/api_service.dart';
import 'ui_components/app_network_image.dart';

/// Widget dinámico que renderiza cada campo de un formulario según su DataType en PostgreSQL.
/// Soporta STRING, INT, BOOL, DATE, FORMULA (100% enteros con ceil), MEMBER_SELECTION multi-check e IMAGE_GALLERY (R2).
class DynamicFieldWidget extends StatefulWidget {
  final Map<String, dynamic> fieldConfig;
  final Map<String, dynamic> currentFormData;
  final Function(String, dynamic) onValueChanged;

  /// Inicializa el campo dinámico con su definición, los valores actuales del formulario y el callback de cambio.
  const DynamicFieldWidget({
    super.key,
    required this.fieldConfig,
    required this.currentFormData,
    required this.onValueChanged,
  });

  /// Evalúa una expresión matemática de fórmula devolviendo siempre un entero redondeado hacia arriba (ceil).
  /// Reemplaza variables [campo] desde formData (contando elementos si es lista) y devuelve 0 ante división entre 0 o error.
  static int evaluateIntegerFormula(
    String formula,
    Map<String, dynamic> formData,
  ) {
    final trimmed = formula.trim();
    if (trimmed.isEmpty) return 0;

    String expressionString = trimmed;

    formData.forEach((key, value) {
      int numericValue = 0;
      if (value is num) {
        numericValue = value.ceil();
      } else if (value is List) {
        numericValue = value.length;
      } else if (value is String) {
        final parsed = num.tryParse(value.trim());
        if (parsed != null) numericValue = parsed.ceil();
      }
      expressionString = expressionString.replaceAll(
        '[$key]',
        '($numericValue)',
      );
    });

    expressionString = expressionString.replaceAll(RegExp(r'\[[^\]]+\]'), '0');

    try {
      final parser = ShuntingYardParser();
      final expression = parser.parse(expressionString);
      final evaluator = RealEvaluator(ContextModel());
      final num rawEval = evaluator.evaluate(expression);
      final double evalDouble = rawEval.toDouble();

      if (evalDouble.isNaN || evalDouble.isInfinite) {
        return 0;
      }
      return evalDouble.ceil();
    } catch (_) {
      return 0;
    }
  }

  @override
  State<DynamicFieldWidget> createState() => _DynamicFieldWidgetState();
}

class _DynamicFieldWidgetState extends State<DynamicFieldWidget> {
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _memberSearchCtrl = TextEditingController();
  final ApiService _api = ApiService();
  late final GenericRepository _memberRepo;

  Future<List<dynamic>>? _membersFuture;
  List<int> _selectedMemberIds = [];
  List<String> _galleryUrls = [];
  int _currentStep = 1;
  bool _isUploadingImage = false;
  String _memberQuery = '';

  /// Hidrata el estado inicial del campo en modo edición y precarga miembros cuando corresponde.
  @override
  void initState() {
    super.initState();
    _memberRepo = GenericRepository(endpoint: ApiConstants.members);

    final dataType = _normalizedDataType;
    final keyName = (widget.fieldConfig['name'] ?? '').toString();

    if (widget.currentFormData.containsKey(keyName)) {
      final val = widget.currentFormData[keyName];
      if (val != null) {
        if (dataType == 'MEMBER_SELECTION') {
          _selectedMemberIds = _parseIntList(val);
        } else if (dataType == 'IMAGE_GALLERY') {
          _galleryUrls = _parseStringList(val);
        } else if (dataType == 'BOOL' || dataType == 'BOOLEAN') {
          _controller.text = (val == true || val.toString() == 'true')
              .toString();
        } else if (dataType == 'INT' ||
            dataType == 'NUMBER' ||
            dataType == 'INTEGER') {
          final parsed = num.tryParse(val.toString());
          _controller.text = parsed != null ? parsed.ceil().toString() : '0';
        } else {
          _controller.text = val.toString();
        }
      }
    }

    if (dataType == 'MEMBER_SELECTION') {
      _membersFuture = _memberRepo.getAll();
    }

    if (dataType == 'FORMULA') {
      _evaluateFormula();
    }
  }

  /// Recalcula automáticamente el valor entero del campo cuando otro campo del formulario cambia.
  @override
  void didUpdateWidget(covariant DynamicFieldWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_normalizedDataType == 'FORMULA') {
      _evaluateFormula();
    }
  }

  /// Libera los controladores de texto del campo y del buscador interno de miembros.
  @override
  void dispose() {
    _controller.dispose();
    _memberSearchCtrl.dispose();
    super.dispose();
  }

  /// Retorna el DataType normalizado en mayúsculas con respaldo STRING.
  String get _normalizedDataType =>
      (widget.fieldConfig['dataType'] ?? 'STRING').toString().toUpperCase();

  /// Evalúa la fórmula en enteros puros (ceil) y sincroniza el resultado hacia el estado del formulario padre.
  void _evaluateFormula() {
    final formula = (widget.fieldConfig['formulaExpression'] ?? '').toString();
    final key = (widget.fieldConfig['name'] ?? '').toString();
    if (formula.isEmpty || key.isEmpty) return;

    final int result = DynamicFieldWidget.evaluateIntegerFormula(
      formula,
      widget.currentFormData,
    );
    final String formatted = result.toString();

    if (_controller.text != formatted ||
        widget.currentFormData[key] != result) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_controller.text != formatted) {
          _controller.text = formatted;
        }
        if (widget.currentFormData[key] != result) {
          widget.onValueChanged(key, result);
        }
      });
    }
  }

  /// Convierte un valor previo (Lista o entero único heredado) en lista de IDs enteros de miembros.
  List<int> _parseIntList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => int.tryParse(e.toString()))
          .whereType<int>()
          .toList();
    }
    final single = int.tryParse(raw.toString());
    return single != null ? [single] : [];
  }

  /// Convierte un valor previo (Lista o cadena individual) en lista de rutas de imágenes de galería.
  List<String> _parseStringList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    final single = raw.toString().trim();
    return single.isNotEmpty ? [single] : [];
  }

  /// Despacha el widget adecuado según el DataType oficial sin permitir valores decimales.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final dataType = _normalizedDataType;

    String? labelRaw = widget.fieldConfig['label']?.toString();
    if (labelRaw == null || labelRaw.trim().isEmpty) {
      labelRaw = widget.fieldConfig['name']?.toString();
    }

    final String label = labelRaw ?? 'Campo';
    final String keyName = (widget.fieldConfig['name'] ?? '').toString();
    final bool isRequired = widget.fieldConfig['isRequired'] == true;
    final String? memberLogic = widget.fieldConfig['memberSelectionLogic']
        ?.toString();

    switch (dataType) {
      case 'INT':
      case 'NUMBER':
      case 'INTEGER':
      case 'DECIMAL':
      case 'FLOAT':
      case 'MONEY':
        return _buildIntegerStepperField(label, keyName, isRequired, colors);
      case 'BOOL':
      case 'BOOLEAN':
        return _buildCheckbox(label, keyName, colors);
      case 'DATE':
      case 'DATETIME':
        return _buildDateField(label, keyName, isRequired, colors);
      case 'MEMBER_SELECTION':
        return _buildMemberChecklistField(
          label,
          keyName,
          isRequired,
          memberLogic,
          colors,
        );
      case 'IMAGE_GALLERY':
        return _buildImageGalleryField(label, keyName, isRequired, colors);
      case 'FORMULA':
        return _buildFormulaField(label, colors);
      case 'TEXT':
      case 'STRING':
      default:
        return _buildTextField(label, keyName, isRequired, colors);
    }
  }

  /// Construye la decoración estándar compartida para todos los campos de entrada del formulario.
  InputDecoration _getSharedDecoration(
    String label,
    IconData prefix,
    AppThemeColors colors, {
    String? helper,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: colors.text.withValues(alpha: 0.7)),
      helperText: helper,
      helperStyle: TextStyle(color: colors.text.withValues(alpha: 0.5)),
      filled: true,
      fillColor: colors.inputBackground,
      prefixIcon: Icon(prefix, color: colors.text.withValues(alpha: 0.5)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.inputBorder, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: Theme.of(context).colorScheme.primary,
          width: 2,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.errorColor, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.errorColor, width: 2),
      ),
    );
  }

  /// Renderiza un campo de texto libre (STRING/TEXT) con soporte multilínea ligero.
  Widget _buildTextField(
    String label,
    String key,
    bool required,
    AppThemeColors colors,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: TextFormField(
        controller: _controller,
        style: TextStyle(color: colors.text),
        decoration: _getSharedDecoration(
          required ? '$label *' : label,
          Icons.text_fields,
          colors,
        ),
        validator: required
            ? (v) =>
                  (v == null || v.trim().isEmpty) ? 'Campo obligatorio' : null
            : null,
        onChanged: (val) => widget.onValueChanged(key, val),
      ),
    );
  }

  /// Renderiza un selector de fecha en formato ISO yyyy-MM-dd respetando el tema activo.
  Widget _buildDateField(
    String label,
    String key,
    bool required,
    AppThemeColors colors,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: TextFormField(
        controller: _controller,
        readOnly: true,
        style: TextStyle(color: colors.text),
        decoration:
            _getSharedDecoration(
              required ? '$label *' : label,
              Icons.calendar_today,
              colors,
            ).copyWith(
              suffixIcon: Icon(
                Icons.arrow_drop_down,
                color: colors.text.withValues(alpha: 0.5),
              ),
            ),
        validator: required
            ? (v) => (v == null || v.isEmpty) ? 'Seleccione una fecha' : null
            : null,
        onTap: () async {
          final DateTime? pickedDate = await showDatePicker(
            context: context,
            initialDate: DateTime.tryParse(_controller.text) ?? DateTime.now(),
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
            builder: (context, child) => Theme(
              data: Theme.of(context).copyWith(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: colors.iconBackground,
                  primary: colors.iconBackground,
                  onPrimary: colors.iconColor,
                  surface: colors.cardBackground,
                  onSurface: colors.text,
                  brightness: colors.brightness,
                ),
              ),
              child: child!,
            ),
          );
          if (pickedDate != null && mounted) {
            final formattedDate = DateFormat('yyyy-MM-dd').format(pickedDate);
            setState(() => _controller.text = formattedDate);
            widget.onValueChanged(key, formattedDate);
          }
        },
      ),
    );
  }

  /// Renderiza una casilla booleana independiente (Sí/No).
  Widget _buildCheckbox(String label, String key, AppThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Theme(
        data: Theme.of(
          context,
        ).copyWith(unselectedWidgetColor: colors.inputBorder),
        child: CheckboxListTile(
          title: Text(label, style: TextStyle(color: colors.text)),
          value: _controller.text == 'true',
          activeColor: colors.iconBackground,
          checkColor: colors.iconColor,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          onChanged: (bool? val) {
            final bool next = val ?? false;
            setState(() => _controller.text = next.toString());
            widget.onValueChanged(key, next);
          },
        ),
      ),
    );
  }

  /// Renderiza el campo numérico 100% entero con etiqueta superior completa (sin recortes) y stepper por incrementos.
  Widget _buildIntegerStepperField(
    String label,
    String key,
    bool required,
    AppThemeColors colors,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Text(
              required ? '$label *' : label,
              style: TextStyle(
                color: colors.text.withValues(alpha: 0.85),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: TextFormField(
                  controller: _controller,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: required
                      ? (v) =>
                            (v == null || v.trim().isEmpty) ? 'Requerido' : null
                      : null,
                  decoration: InputDecoration(
                    hintText: '0',
                    hintStyle: TextStyle(
                      color: colors.text.withValues(alpha: 0.4),
                    ),
                    filled: true,
                    fillColor: colors.inputBackground,
                    prefixIcon: Icon(
                      Icons.numbers,
                      color: colors.text.withValues(alpha: 0.5),
                      size: 20,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: colors.inputBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.primary,
                        width: 2,
                      ),
                    ),
                  ),
                  onChanged: (val) {
                    final parsed = int.tryParse(val);
                    widget.onValueChanged(key, parsed ?? 0);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 5,
                child: Container(
                  height: 56,
                  decoration: BoxDecoration(
                    color: colors.inputBackground,
                    border: Border.all(color: colors.inputBorder),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 1,
                        child: InkWell(
                          onTap: () => _modifyIntegerValue(-_currentStep, key),
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(12),
                          ),
                          child: Center(
                            child: Icon(
                              Icons.remove,
                              color: colors.iconBackground,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                      Container(width: 1, color: colors.inputBorder),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            isExpanded: true,
                            alignment: Alignment.center,
                            dropdownColor: colors.cardBackground,
                            value: _currentStep,
                            icon: Icon(
                              Icons.arrow_drop_down,
                              color: colors.text.withValues(alpha: 0.5),
                              size: 18,
                            ),
                            items: const [1, 10, 100, 1000, 10000].map((step) {
                              return DropdownMenuItem<int>(
                                value: step,
                                child: Center(
                                  child: Text(
                                    step.toString(),
                                    style: TextStyle(
                                      color: colors.text,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _currentStep = val);
                              }
                            },
                          ),
                        ),
                      ),
                      Container(width: 1, color: colors.inputBorder),
                      Expanded(
                        flex: 1,
                        child: InkWell(
                          onTap: () => _modifyIntegerValue(_currentStep, key),
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(12),
                          ),
                          child: Center(
                            child: Icon(
                              Icons.add,
                              color: colors.iconBackground,
                              size: 24,
                            ),
                          ),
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
    );
  }

  /// Incrementa o decrementa el valor entero evitando números negativos y notificando al formulario.
  void _modifyIntegerValue(int delta, String key) {
    final int current = int.tryParse(_controller.text) ?? 0;
    final int next = (current + delta) < 0 ? 0 : (current + delta);

    setState(() {
      _controller.text = next.toString();
    });
    widget.onValueChanged(key, next);
  }

  /// Renderiza un checklist multi-selección de miembros de la rama con buscador interno y totalizador en vivo.
  Widget _buildMemberChecklistField(
    String label,
    String key,
    bool required,
    String? logic,
    AppThemeColors colors,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: FormField<List<int>>(
        initialValue: _selectedMemberIds,
        validator: required
            ? (_) => _selectedMemberIds.isEmpty
                  ? 'Seleccione al menos un miembro'
                  : null
            : null,
        builder: (fieldState) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      required ? '$label *' : label,
                      style: TextStyle(
                        color: colors.text,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.iconBackground.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Total: ${_selectedMemberIds.length}',
                      style: TextStyle(
                        color: colors.iconBackground,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: fieldState.hasError
                        ? colors.errorColor
                        : colors.cardBorder,
                  ),
                ),
                child: FutureBuilder<List<dynamic>>(
                  future: _membersFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.iconBackground,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Cargando miembros de tu red...',
                              style: TextStyle(
                                color: colors.text.withValues(alpha: 0.6),
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    if (snapshot.hasError) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Error al cargar miembros disponibles.',
                          style: TextStyle(color: colors.errorColor),
                        ),
                      );
                    }

                    var members = (snapshot.data ?? [])
                        .where((m) => m is Map && m['isDeleted'] != true)
                        .toList();

                    if (logic == 'NETWORK_LEADERS') {
                      final leadersOnly = members.where((m) {
                        final roles = m['roles'];
                        return roles is List && roles.isNotEmpty;
                      }).toList();
                      if (leadersOnly.isNotEmpty) {
                        members = leadersOnly;
                      }
                    }

                    members.sort((a, b) {
                      final nameA =
                          '${a['firstName'] ?? ''} ${a['lastName'] ?? ''}'
                              .toLowerCase();
                      final nameB =
                          '${b['firstName'] ?? ''} ${b['lastName'] ?? ''}'
                              .toLowerCase();
                      return nameA.compareTo(nameB);
                    });

                    final filtered = _memberQuery.isEmpty
                        ? members
                        : members.where((m) {
                            final full =
                                '${m['firstName'] ?? ''} ${m['lastName'] ?? ''}'
                                    .toLowerCase();
                            return full.contains(_memberQuery.toLowerCase());
                          }).toList();

                    if (members.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'No hay miembros activos disponibles en tu rama.',
                          style: TextStyle(
                            color: colors.text.withValues(alpha: 0.6),
                          ),
                        ),
                      );
                    }

                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: TextField(
                            controller: _memberSearchCtrl,
                            style: TextStyle(color: colors.text, fontSize: 13),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'Filtrar por nombre...',
                              prefixIcon: Icon(
                                Icons.search,
                                size: 18,
                                color: colors.text.withValues(alpha: 0.5),
                              ),
                              suffixIcon: _memberQuery.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.close, size: 16),
                                      onPressed: () {
                                        _memberSearchCtrl.clear();
                                        setState(() => _memberQuery = '');
                                      },
                                    )
                                  : null,
                            ),
                            onChanged: (q) =>
                                setState(() => _memberQuery = q.trim()),
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 240),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: filtered.length,
                            itemBuilder: (ctx, idx) {
                              final m = filtered[idx];
                              final int id = m['id'] as int;
                              final String name =
                                  '${m['firstName'] ?? ''} ${m['lastName'] ?? ''}'
                                      .trim();
                              final rolesSummary = m['rolesSummary'] is List
                                  ? (m['rolesSummary'] as List)
                                        .take(1)
                                        .join(', ')
                                  : '';
                              final bool checked = _selectedMemberIds.contains(
                                id,
                              );

                              return CheckboxListTile(
                                dense: true,
                                value: checked,
                                activeColor: colors.iconBackground,
                                checkColor: colors.iconColor,
                                title: Text(
                                  name,
                                  style: TextStyle(
                                    color: colors.text,
                                    fontSize: 13,
                                    fontWeight: checked
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                subtitle: rolesSummary.isNotEmpty
                                    ? Text(
                                        rolesSummary,
                                        style: TextStyle(
                                          color: colors.text.withValues(
                                            alpha: 0.6,
                                          ),
                                          fontSize: 11,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      )
                                    : null,
                                onChanged: (val) {
                                  setState(() {
                                    if (val == true) {
                                      if (!_selectedMemberIds.contains(id)) {
                                        _selectedMemberIds.add(id);
                                      }
                                    } else {
                                      _selectedMemberIds.remove(id);
                                    }
                                  });
                                  final copy = List<int>.from(
                                    _selectedMemberIds,
                                  );
                                  fieldState.didChange(copy);
                                  widget.onValueChanged(key, copy);
                                },
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              if (fieldState.hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 8),
                  child: Text(
                    fieldState.errorText ?? '',
                    style: TextStyle(color: colors.errorColor, fontSize: 12),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// Renderiza la galería de fotos de evidencia con compresión local y subida privada a Cloudflare R2.
  Widget _buildImageGalleryField(
    String label,
    String key,
    bool required,
    AppThemeColors colors,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: FormField<List<String>>(
        initialValue: _galleryUrls,
        validator: required
            ? (_) => _galleryUrls.isEmpty
                  ? 'Adjunte al menos una fotografía'
                  : null
            : null,
        builder: (fieldState) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      required ? '$label *' : label,
                      style: TextStyle(
                        color: colors.text,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _isUploadingImage
                        ? null
                        : () => _pickAndUploadGalleryImage(
                            key,
                            fieldState,
                            colors,
                          ),
                    icon: _isUploadingImage
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.iconBackground,
                            ),
                          )
                        : Icon(
                            Icons.add_a_photo,
                            size: 18,
                            color: colors.iconBackground,
                          ),
                    label: Text(
                      _isUploadingImage ? 'Subiendo...' : 'Agregar Foto',
                      style: TextStyle(color: colors.iconBackground),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: fieldState.hasError
                        ? colors.errorColor
                        : colors.cardBorder,
                  ),
                ),
                child: _galleryUrls.isEmpty
                    ? Text(
                        'Sin fotografías adjuntas todavía.',
                        style: TextStyle(
                          color: colors.text.withValues(alpha: 0.5),
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                        ),
                      )
                    : Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: _galleryUrls.asMap().entries.map((entry) {
                          final index = entry.key;
                          final url = entry.value;
                          return Stack(
                            children: [
                              AppNetworkImage(
                                imageUrl: url,
                                width: 84,
                                height: 84,
                                borderRadius: BorderRadius.circular(10),
                                fallback: Container(
                                  width: 84,
                                  height: 84,
                                  decoration: BoxDecoration(
                                    color: colors.inputBackground,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    Icons.broken_image,
                                    color: colors.text.withValues(alpha: 0.4),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 2,
                                right: 2,
                                child: GestureDetector(
                                  onTap: () {
                                    setState(
                                      () => _galleryUrls.removeAt(index),
                                    );
                                    final copy = List<String>.from(
                                      _galleryUrls,
                                    );
                                    fieldState.didChange(copy);
                                    widget.onValueChanged(key, copy);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      color: colors.errorColor,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
              ),
              if (fieldState.hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 8),
                  child: Text(
                    fieldState.errorText ?? '',
                    style: TextStyle(color: colors.errorColor, fontSize: 12),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// Selecciona una foto de cámara o galería, la comprime y la sube al bucket privado R2 mediante /api/media/upload-evidence.
  Future<void> _pickAndUploadGalleryImage(
    String key,
    FormFieldState<List<String>> fieldState,
    AppThemeColors colors,
  ) async {
    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: colors.cardBackground,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.camera_alt, color: colors.iconBackground),
              title: Text('Tomar Foto', style: TextStyle(color: colors.text)),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: Icon(Icons.photo_library, color: colors.iconBackground),
              title: Text(
                'Elegir de Galería',
                style: TextStyle(color: colors.text),
              ),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );

    if (source == null) return;

    final picker = ImagePicker();
    final XFile? picked = await picker.pickImage(source: source);
    if (picked == null || !mounted) return;

    setState(() => _isUploadingImage = true);
    try {
      final base64 = await ImageCompressionHelper.compressToBase64(
        File(picked.path),
        maxWidth: 1080,
        maxHeight: 1080,
        quality: 78,
      );

      final response = await _api.post(ApiConstants.mediaUploadEvidence, {
        'base64Image': base64,
        'fileName': picked.name,
      });

      if (response is Map && response['url'] != null && mounted) {
        setState(() => _galleryUrls.add(response['url'].toString()));
        final copy = List<String>.from(_galleryUrls);
        fieldState.didChange(copy);
        widget.onValueChanged(key, copy);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Error subiendo foto: ${e.toString().replaceAll('Exception: ', '')}',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _isUploadingImage = false);
    }
  }

  /// Renderiza el campo calculado FORMULA en modo solo lectura con resultado 100% entero.
  Widget _buildFormulaField(String label, AppThemeColors colors) {
    if (_controller.text.isEmpty) _evaluateFormula();

    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: TextFormField(
        controller: _controller,
        readOnly: true,
        style: TextStyle(
          color: colors.iconBackground,
          fontWeight: FontWeight.bold,
          fontSize: 20,
        ),
        textAlign: TextAlign.center,
        decoration: _getSharedDecoration(
          '$label (Autocalculado)',
          Icons.calculate,
          colors,
        ).copyWith(fillColor: colors.iconBackground.withValues(alpha: 0.05)),
      ),
    );
  }
}
