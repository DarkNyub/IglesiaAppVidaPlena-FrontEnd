import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_inputs.dart';
import '../../../widgets/ui_components/organization_structure_selector.dart';

/// Formulario de creación y edición de eventos con recurrencia configurable y formularios asociados.
/// Reemplaza controles Radio deprecados, soporta múltiples envíos diarios y agrega botón de ayuda "?".
class EventFormPage extends StatefulWidget {
  final Map<String, dynamic>? event;

  /// Inicializa el formulario en modo creación o edición de un evento existente.
  const EventFormPage({super.key, this.event});

  @override
  State<EventFormPage> createState() => _EventFormPageState();
}

class _EventFormPageState extends State<EventFormPage> {
  static const List<Map<String, dynamic>> _weekDaysMap = [
    {'label': 'D', 'value': 64},
    {'label': 'L', 'value': 1},
    {'label': 'M', 'value': 2},
    {'label': 'X', 'value': 4},
    {'label': 'J', 'value': 8},
    {'label': 'V', 'value': 16},
    {'label': 'S', 'value': 32},
  ];

  final GenericRepository _repo = GenericRepository(
    endpoint: ApiConstants.events,
  );
  final ApiService _api = ApiService();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final ScrollController _scrollCtrl = ScrollController();

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _dateCtrl = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isInPerson = true;
  bool _allowMultipleSubmissions = false;

  int? _structureId;
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _selectedTime = TimeOfDay.now();

  String _recurrenceType = 'NONE';
  String _uiRecurrenceSelection = 'NONE';
  int _recurrenceInterval = 1;
  int _recurringDaysBitmask = 0;
  String _endType = 'NEVER';
  DateTime? _endDate;
  int? _maxOccurrences;

  List<dynamic> _structures = [];
  List<dynamic> _availableRecordTypes = [];
  final List<int> _selectedRecordTypeIds = [];

  /// Carga catálogos de estructuras y plantillas de formularios e hidrata datos si es edición.
  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Libera los controladores de texto y scroll al salir de la pantalla.
  @override
  void dispose() {
    _scrollCtrl.dispose();
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  /// Consulta estructuras y formularios activos aplicando filtro anti-zombies en edición.
  Future<void> _loadData() async {
    try {
      final responses = await Future.wait([
        _api.get(ApiConstants.organizationStructures),
        _api.get(ApiConstants.recordTypes),
      ]);

      if (!mounted) return;
      setState(() {
        final currentStructId = widget.event?['organizationStructureId'];
        _structures = responses[0] is List
            ? (responses[0] as List)
                  .where(
                    (e) =>
                        e is Map &&
                        (e['isDeleted'] != true ||
                            (currentStructId != null &&
                                e['id'] == currentStructId)),
                  )
                  .toList()
            : [];

        final currentRecordTypes = List<int>.from(
          (widget.event?['recordTypeIds'] as List?) ?? [],
        );
        _availableRecordTypes = responses[1] is List
            ? (responses[1] as List)
                  .where(
                    (e) =>
                        e is Map &&
                        (e['isDeleted'] != true ||
                            currentRecordTypes.contains(e['id'])),
                  )
                  .toList()
            : [];

        if (widget.event != null) {
          _hydrateExistingEvent(widget.event!);
        }
        _updateDateText();
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Hidrata todos los campos y parámetros de recurrencia de un evento existente.
  void _hydrateExistingEvent(Map<String, dynamic> e) {
    _nameCtrl.text = (e['name'] ?? '').toString();
    _descCtrl.text = (e['description'] ?? '').toString();
    _isInPerson = e['isInPerson'] ?? true;
    _structureId = e['organizationStructureId'] as int?;
    _allowMultipleSubmissions = e['allowMultipleSubmissionsPerDay'] == true;

    _recurrenceType = (e['recurrenceType'] ?? 'NONE').toString();
    _recurrenceInterval = (e['recurrenceInterval'] as int?) ?? 1;
    _recurringDaysBitmask = _parseBitmask(e['recurringDays']);
    _endType = (e['endType'] ?? 'NEVER').toString();

    if (e['endDate'] != null) {
      _endDate = DateTime.tryParse(e['endDate'].toString());
    }
    _maxOccurrences = e['maxOccurrences'] as int?;

    if (_recurrenceType == 'NONE') {
      _uiRecurrenceSelection = 'NONE';
    } else if (_recurrenceInterval == 1 &&
        _endType == 'NEVER' &&
        (_recurrenceType == 'DAILY' ||
            _recurrenceType == 'WEEKLY' ||
            _recurrenceType == 'MONTHLY' ||
            _recurrenceType == 'ANNUALLY')) {
      _uiRecurrenceSelection = _recurrenceType;
    } else {
      _uiRecurrenceSelection = 'CUSTOM';
    }

    if (e['date'] != null) {
      final dt = DateTime.tryParse(e['date'].toString());
      if (dt != null) {
        _selectedDate = dt;
        _selectedTime = TimeOfDay.fromDateTime(dt);
      }
    }

    if (e['recordTypeIds'] is List) {
      _selectedRecordTypeIds.addAll(
        (e['recordTypeIds'] as List).whereType<int>(),
      );
    }
  }

  /// Convierte recurringDays (entero o texto de enum Flags) a entero bitmask uniforme.
  int _parseBitmask(dynamic raw) {
    if (raw == null) return 0;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    final parsed = int.tryParse(raw.toString());
    if (parsed != null) return parsed;

    int mask = 0;
    final lower = raw.toString().toLowerCase();
    if (lower.contains('monday')) mask |= 1;
    if (lower.contains('tuesday')) mask |= 2;
    if (lower.contains('wednesday')) mask |= 4;
    if (lower.contains('thursday')) mask |= 8;
    if (lower.contains('friday')) mask |= 16;
    if (lower.contains('saturday')) mask |= 32;
    if (lower.contains('sunday')) mask |= 64;
    return mask;
  }

  /// Sincroniza el campo de texto de fecha y hora con el estado seleccionado.
  void _updateDateText() {
    final dt = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _selectedTime.hour,
      _selectedTime.minute,
    );
    _dateCtrl.text = DateFormat('yyyy-MM-dd HH:mm').format(dt);
  }

  /// Devuelve el bit correspondiente al día de la semana ISO (1=Lunes ... 7=Domingo).
  int _getBitmaskForDay(int weekday) {
    switch (weekday) {
      case 1:
        return 1;
      case 2:
        return 2;
      case 3:
        return 4;
      case 4:
        return 8;
      case 5:
        return 16;
      case 6:
        return 32;
      case 7:
        return 64;
      default:
        return 1;
    }
  }

  /// Envuelve los selectores nativos de fecha/hora respetando la paleta dinámica del tema.
  Widget _themeWrapper(Widget child, AppThemeColors colors) {
    return Theme(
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
      child: child,
    );
  }

  /// Permite seleccionar fecha y hora principal del evento.
  Future<void> _pickDateTime() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder: (context, child) => _themeWrapper(child!, colors),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
      builder: (context, child) => _themeWrapper(child!, colors),
    );
    if (time == null || !mounted) return;

    setState(() {
      _selectedDate = date;
      _selectedTime = time;
      if (_recurrenceType == 'WEEKLY' && _recurringDaysBitmask == 0) {
        _recurringDaysBitmask = _getBitmaskForDay(date.weekday);
      }
      _updateDateText();
    });
  }

  /// Gestiona el cambio en el selector principal de recurrencia y abre el modal personalizado si aplica.
  void _handleMainDropdownChange(String? val) {
    if (val == null) return;
    if (val == 'CUSTOM') {
      _openCustomRecurrenceDialog();
      return;
    }

    setState(() {
      _uiRecurrenceSelection = val;
      _recurrenceType = val;
      _recurrenceInterval = 1;
      _endType = 'NEVER';
      _endDate = null;
      _maxOccurrences = null;
      _recurringDaysBitmask = val == 'WEEKLY'
          ? _getBitmaskForDay(_selectedDate.weekday)
          : 0;
    });
  }

  /// Abre el modal de recurrencia personalizada usando controles accesibles sin Radio deprecados.
  Future<void> _openCustomRecurrenceDialog() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    String tempType = _recurrenceType == 'NONE' ? 'WEEKLY' : _recurrenceType;
    int tempInterval = _recurrenceInterval < 1 ? 1 : _recurrenceInterval;
    int tempMask = _recurringDaysBitmask == 0
        ? _getBitmaskForDay(_selectedDate.weekday)
        : _recurringDaysBitmask;
    String tempEndType = _endType;
    DateTime? tempEndDate =
        _endDate ?? _selectedDate.add(const Duration(days: 30));
    int tempMaxOcc = _maxOccurrences ?? 10;

    final intervalCtrl = TextEditingController(text: tempInterval.toString());
    final occCtrl = TextEditingController(text: tempMaxOcc.toString());

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          backgroundColor: colors.cardBackground,
          title: Text(
            'Recurrencia Personalizada',
            style: TextStyle(color: colors.text, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Cada ', style: TextStyle(color: colors.text)),
                    SizedBox(
                      width: 64,
                      child: TextField(
                        controller: intervalCtrl,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.text),
                        onChanged: (v) {
                          final parsed = int.tryParse(v);
                          if (parsed != null && parsed > 0) {
                            tempInterval = parsed;
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: tempType,
                        dropdownColor: colors.cardBackground,
                        style: TextStyle(color: colors.text),
                        items: const [
                          DropdownMenuItem(value: 'DAILY', child: Text('días')),
                          DropdownMenuItem(
                            value: 'WEEKLY',
                            child: Text('semanas'),
                          ),
                          DropdownMenuItem(
                            value: 'MONTHLY',
                            child: Text('meses'),
                          ),
                          DropdownMenuItem(
                            value: 'ANNUALLY',
                            child: Text('años'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setModalState(() => tempType = v);
                        },
                      ),
                    ),
                  ],
                ),
                if (tempType == 'WEEKLY') ...[
                  const SizedBox(height: 16),
                  Text(
                    'Se repite el:',
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _weekDaysMap.map((day) {
                      final int bit = day['value'] as int;
                      final bool active = (tempMask & bit) != 0;
                      return FilterChip(
                        label: Text(day['label'].toString()),
                        selected: active,
                        selectedColor: colors.iconBackground,
                        labelStyle: TextStyle(
                          color: active ? colors.iconColor : colors.text,
                          fontWeight: FontWeight.bold,
                        ),
                        onSelected: (sel) {
                          setModalState(() {
                            if (sel) {
                              tempMask |= bit;
                            } else {
                              tempMask &= ~bit;
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 18),
                Text(
                  'Termina:',
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 6),
                _buildOptionTile(
                  label: 'Nunca',
                  selected: tempEndType == 'NEVER',
                  colors: colors,
                  onTap: () => setModalState(() => tempEndType = 'NEVER'),
                ),
                _buildOptionTile(
                  label: 'El ${DateFormat('dd/MM/yyyy').format(tempEndDate!)}',
                  selected: tempEndType == 'UNTIL_DATE',
                  colors: colors,
                  onTap: () async {
                    setModalState(() => tempEndType = 'UNTIL_DATE');
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: tempEndDate!,
                      firstDate: _selectedDate,
                      lastDate: DateTime(2100),
                      builder: (c, ch) => _themeWrapper(ch!, colors),
                    );
                    if (picked != null) {
                      setModalState(() => tempEndDate = picked);
                    }
                  },
                ),
                _buildOptionTile(
                  label: 'Después de N repeticiones',
                  selected: tempEndType == 'AFTER_OCCURRENCES',
                  colors: colors,
                  onTap: () =>
                      setModalState(() => tempEndType = 'AFTER_OCCURRENCES'),
                ),
                if (tempEndType == 'AFTER_OCCURRENCES')
                  Padding(
                    padding: const EdgeInsets.only(left: 36, top: 6),
                    child: TextField(
                      controller: occCtrl,
                      keyboardType: TextInputType.number,
                      style: TextStyle(color: colors.text),
                      decoration: const InputDecoration(
                        labelText: 'Número de repeticiones',
                        isDense: true,
                      ),
                      onChanged: (v) {
                        final parsed = int.tryParse(v);
                        if (parsed != null && parsed > 0) tempMaxOcc = parsed;
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancelar', style: TextStyle(color: colors.text)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.buttonBackground,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                'Aplicar',
                style: TextStyle(
                  color: colors.buttonText,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    intervalCtrl.dispose();
    occCtrl.dispose();

    if (confirmed == true && mounted) {
      setState(() {
        _uiRecurrenceSelection = 'CUSTOM';
        _recurrenceType = tempType;
        _recurrenceInterval = tempInterval < 1 ? 1 : tempInterval;
        _recurringDaysBitmask = tempType == 'WEEKLY' ? tempMask : 0;
        _endType = tempEndType;
        _endDate = tempEndType == 'UNTIL_DATE' ? tempEndDate : null;
        _maxOccurrences = tempEndType == 'AFTER_OCCURRENCES'
            ? (tempMaxOcc < 1 ? 1 : tempMaxOcc)
            : null;
      });
    }
  }

  /// Construye una fila de selección única sin usar Radio deprecado.
  Widget _buildOptionTile({
    required String label,
    required bool selected,
    required AppThemeColors colors,
    required VoidCallback onTap,
  }) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        color: selected
            ? colors.iconBackground
            : colors.text.withValues(alpha: 0.5),
      ),
      title: Text(label, style: TextStyle(color: colors.text, fontSize: 13)),
      onTap: onTap,
    );
  }

  /// Genera un resumen textual legible de la regla personalizada de recurrencia.
  String _getCustomSummaryText() {
    final unit = switch (_recurrenceType) {
      'DAILY' => _recurrenceInterval == 1 ? 'día' : '$_recurrenceInterval días',
      'WEEKLY' =>
        _recurrenceInterval == 1 ? 'semana' : '$_recurrenceInterval semanas',
      'MONTHLY' =>
        _recurrenceInterval == 1 ? 'mes' : '$_recurrenceInterval meses',
      'ANNUALLY' =>
        _recurrenceInterval == 1 ? 'año' : '$_recurrenceInterval años',
      _ => '',
    };
    final freq = unit.isEmpty ? '' : 'Cada $unit';

    String endStr = '';
    if (_endType == 'UNTIL_DATE' && _endDate != null) {
      endStr = ', hasta el ${DateFormat('dd/MM/yyyy').format(_endDate!)}';
    } else if (_endType == 'AFTER_OCCURRENCES') {
      endStr = ', termina después de $_maxOccurrences repeticiones';
    }
    return '$freq$endStr';
  }

  /// Valida el formulario con SnackBar + auto-scroll y guarda el evento vía GenericRepository.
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
        ),
      );
      return;
    }

    if (_recurrenceType == 'WEEKLY' && _recurringDaysBitmask == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Seleccione al menos un día para la recurrencia semanal.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.warningColor,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    final finalDate = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _selectedTime.hour,
      _selectedTime.minute,
    );

    final payload = <String, dynamic>{
      'id': widget.event?['id'],
      'name': _nameCtrl.text.trim(),
      'date': finalDate.toIso8601String(),
      'description': _descCtrl.text.trim(),
      'isInPerson': _isInPerson,
      'allowMultipleSubmissionsPerDay': _allowMultipleSubmissions,
      'organizationStructureId': _structureId,
      'recordTypeIds': _selectedRecordTypeIds,
      'recurrenceType': _recurrenceType,
      'recurrenceInterval': _recurrenceInterval,
      'recurringDays': _recurrenceType == 'WEEKLY'
          ? _recurringDaysBitmask
          : null,
      'endType': _endType,
      'endDate': _endType == 'UNTIL_DATE' ? _endDate?.toIso8601String() : null,
      'maxOccurrences': _endType == 'AFTER_OCCURRENCES'
          ? _maxOccurrences
          : null,
    };

    try {
      await _repo.save(payload);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Evento guardado exitosamente.',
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

  /// Construye el formulario de evento con modalidad, recurrencia y formularios asociados.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final sectionTitleStyle = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.bold,
      color: colors.text.withValues(alpha: 0.8),
    );

    return MasterLayout(
      title: widget.event != null ? 'Editar Evento' : 'Nuevo Evento',
      mode: PageMode.form,
      onSave: _save,
      isSaving: _isSaving,
      helpModuleKey: 'event_form',
      child: _isLoading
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
                    Text('Información Principal', style: sectionTitleStyle),
                    const SizedBox(height: 15),
                    AppTextField(
                      controller: _nameCtrl,
                      label: 'Nombre del Evento *',
                      prefixIcon: Icons.festival,
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Requerido' : null,
                    ),
                    OrganizationStructureSelector(
                      value: _structureId,
                      structures: _structures,
                      label: 'Organizado por (Sede / Red / Grupo)',
                      allowNull: true,
                      nullLabel: 'Evento Global (Iglesia)',
                      onChanged: (v) => setState(() => _structureId = v),
                    ),
                    AppTextField(
                      controller: _descCtrl,
                      label: 'Descripción (Opcional)',
                      prefixIcon: Icons.description,
                      maxLines: 2,
                    ),
                    const SizedBox(height: 10),
                    Theme(
                      data: Theme.of(
                        context,
                      ).copyWith(unselectedWidgetColor: colors.inputBorder),
                      child: CheckboxListTile(
                        title: Text(
                          'Permitir múltiples reportes diarios',
                          style: TextStyle(
                            color: colors.text,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          'Útil para reportar "Nuevos Creyentes" o eventos continuos varias veces el mismo día.',
                          style: TextStyle(
                            color: colors.text.withValues(alpha: 0.6),
                            fontSize: 12,
                          ),
                        ),
                        value: _allowMultipleSubmissions,
                        activeColor: colors.iconBackground,
                        checkColor: colors.iconColor,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: (val) => setState(
                          () => _allowMultipleSubmissions = val ?? false,
                        ),
                      ),
                    ),
                    const Divider(height: 30),
                    Text('Tiempo y Modalidad', style: sectionTitleStyle),
                    const SizedBox(height: 15),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: colors.inputBackground,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.inputBorder),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _isInPerson = true),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: _isInPerson
                                      ? colors.iconBackground
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Center(
                                  child: Text(
                                    'Presencial',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: _isInPerson
                                          ? colors.iconColor
                                          : colors.text.withValues(alpha: 0.6),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _isInPerson = false),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: !_isInPerson
                                      ? colors.iconBackground
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Center(
                                  child: Text(
                                    'Virtual',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: !_isInPerson
                                          ? colors.iconColor
                                          : colors.text.withValues(alpha: 0.6),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    AppTextField(
                      controller: _dateCtrl,
                      label: 'Fecha y Hora del Evento',
                      prefixIcon: Icons.calendar_month,
                      readOnly: true,
                      onTap: _pickDateTime,
                    ),
                    AppDropdown<String>(
                      value: _uiRecurrenceSelection,
                      label: 'Repetir',
                      items: const [
                        DropdownMenuItem(
                          value: 'NONE',
                          child: Text('No se repite'),
                        ),
                        DropdownMenuItem(
                          value: 'DAILY',
                          child: Text('Todos los días'),
                        ),
                        DropdownMenuItem(
                          value: 'WEEKLY',
                          child: Text('Cada semana'),
                        ),
                        DropdownMenuItem(
                          value: 'MONTHLY',
                          child: Text('Cada mes'),
                        ),
                        DropdownMenuItem(
                          value: 'ANNUALLY',
                          child: Text('Anualmente'),
                        ),
                        DropdownMenuItem(
                          value: 'CUSTOM',
                          child: Text('Personalizado...'),
                        ),
                      ],
                      onChanged: _handleMainDropdownChange,
                    ),
                    if (_uiRecurrenceSelection == 'CUSTOM')
                      Padding(
                        padding: const EdgeInsets.only(
                          left: 12,
                          top: 4,
                          bottom: 16,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.repeat_on,
                              size: 14,
                              color: colors.text.withValues(alpha: 0.5),
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                _getCustomSummaryText(),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.text.withValues(alpha: 0.7),
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 40),
                    Text('Formularios a Llenar', style: sectionTitleStyle),
                    Text(
                      'Selecciona los reportes (ej. Asistencia, Ofrendas) habilitados para este evento.',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.text.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 15),
                    _availableRecordTypes.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(8.0),
                            child: Text(
                              'No hay formularios diseñados o activos.',
                              style: TextStyle(
                                color: colors.text.withValues(alpha: 0.5),
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          )
                        : Material(
                            color: colors.inputBackground,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(color: colors.inputBorder),
                            ),
                            child: Column(
                              children: _availableRecordTypes.map((type) {
                                final int id = type['id'] as int;
                                final bool isSelected = _selectedRecordTypeIds
                                    .contains(id);
                                return Theme(
                                  data: Theme.of(context).copyWith(
                                    unselectedWidgetColor: colors.text
                                        .withValues(alpha: 0.4),
                                  ),
                                  child: CheckboxListTile(
                                    title: Text(
                                      (type['name'] ?? '').toString(),
                                      style: TextStyle(
                                        color: colors.text,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    value: isSelected,
                                    activeColor: colors.iconBackground,
                                    checkColor: colors.iconColor,
                                    onChanged: (val) {
                                      setState(() {
                                        if (val == true) {
                                          _selectedRecordTypeIds.add(id);
                                        } else {
                                          _selectedRecordTypeIds.remove(id);
                                        }
                                      });
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                    const SizedBox(height: 50),
                  ],
                ),
              ),
            ),
    );
  }
}
