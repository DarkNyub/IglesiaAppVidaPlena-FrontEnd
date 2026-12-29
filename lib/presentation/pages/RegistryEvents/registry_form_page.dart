import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/system_role_manager.dart';
import '../../../../data/services/api_service.dart';
import '../../widgets/dynamic_field.dart';
import '../../widgets/master_layout.dart';
import '../../widgets/ui_components/organization_structure_selector.dart';

/// Pantalla de diligenciamiento y edición de reportes dinámicos por evento.
/// Soporta múltiples sombreros (specificRecordTypeId y organizationStructureId) y la acción "No hubo reunión".
class RegistryFormPage extends StatefulWidget {
  final int eventId;
  final String eventName;
  final int? specificRecordTypeId;
  final int? existingReportId;

  /// Inicializa el formulario para crear un nuevo reporte o editar uno existente dentro de la ventana de gracia.
  const RegistryFormPage({
    super.key,
    required this.eventId,
    required this.eventName,
    this.specificRecordTypeId,
    this.existingReportId,
  });

  @override
  State<RegistryFormPage> createState() => _RegistryFormState();
}

class _RegistryFormState extends State<RegistryFormPage> {
  final ApiService _api = ApiService();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _noMeetingReasonCtrl = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isNoMeeting = false;
  String? _errorMessage;

  Map<String, dynamic>? _formStructure;
  final Map<String, dynamic> _formData = {};

  List<dynamic> _availableStructures = [];
  int? _selectedStructureId;

  /// Carga la estructura del formulario, el reporte en modo edición y las estructuras disponibles del usuario.
  @override
  void initState() {
    super.initState();
    _loadFormStructure();
  }

  /// Libera el controlador de motivo de no reunión al desmontar la pantalla.
  @override
  void dispose() {
    _noMeetingReasonCtrl.dispose();
    super.dispose();
  }

  /// Obtiene la plantilla exacta (con respaldo a /api/record-types/{id} en modo edición) y pre-llena los datos.
  Future<void> _loadFormStructure() async {
    try {
      dynamic structureResponse;
      try {
        structureResponse = await _api.get(
          ApiConstants.eventStructure(widget.eventId),
        );
      } catch (_) {
        structureResponse = null;
      }

      try {
        final structs = await _api.get(ApiConstants.organizationStructures);
        if (structs is List) {
          _availableStructures = structs
              .where((s) => s is Map && s['isDeleted'] != true)
              .toList();
        }
      } catch (_) {}

      Map<String, dynamic>? targetStructure;

      if (widget.existingReportId != null) {
        final reportData = await _api.get(
          '${ApiConstants.registryEvents}/${widget.existingReportId}',
        );

        if (reportData is Map) {
          _isNoMeeting = reportData['isNoMeeting'] == true;
          _noMeetingReasonCtrl.text = (reportData['noMeetingReason'] ?? '')
              .toString();
          _selectedStructureId = reportData['organizationStructureId'] as int?;

          var rawJson = reportData['dataJson'];
          if (rawJson is String) {
            rawJson = jsonDecode(rawJson);
          }
          if (rawJson is Map) {
            _formData.addAll(Map<String, dynamic>.from(rawJson));
          }

          final int rId = reportData['recordTypeId'] as int;
          targetStructure = _findStructureByRecordTypeId(
            structureResponse,
            rId,
          );

          // Respaldo: si el formulario ya se envió hoy y no permite múltiples envíos, cargamos su molde directo.
          if (targetStructure == null) {
            final rtData = await _api.get('${ApiConstants.recordTypes}/$rId');
            if (rtData is Map) {
              targetStructure = {
                'recordTypeId': rtData['id'],
                'formName': rtData['name'],
                'formDescription': rtData['description'],
                'fields': rtData['fields'] ?? [],
              };
            }
          }
        }
      } else {
        targetStructure = _findStructureByRecordTypeId(
          structureResponse,
          widget.specificRecordTypeId,
        );
      }

      if (mounted) {
        setState(() {
          _formStructure = targetStructure;
          if (_formStructure == null) {
            _errorMessage =
                'No se encontró un formulario pendiente habilitado para este evento.';
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().contains('404')
              ? 'Este evento no tiene un formulario de reporte asignado.'
              : 'Error: ${e.toString().replaceAll("Exception: ", "")}';
          _isLoading = false;
        });
      }
    }
  }

  /// Localiza el objeto de formulario correspondiente a targetRecordTypeId dentro de la respuesta del endpoint.
  Map<String, dynamic>? _findStructureByRecordTypeId(
    dynamic response,
    int? targetRecordTypeId,
  ) {
    if (response is List) {
      if (response.isEmpty) return null;
      if (targetRecordTypeId != null) {
        for (final item in response) {
          if (item is Map && item['recordTypeId'] == targetRecordTypeId) {
            return Map<String, dynamic>.from(item);
          }
        }
      }
      return response.first is Map
          ? Map<String, dynamic>.from(response.first as Map)
          : null;
    }

    if (response is Map) {
      if (targetRecordTypeId == null ||
          response['recordTypeId'] == targetRecordTypeId) {
        return Map<String, dynamic>.from(response);
      }
    }
    return null;
  }

  /// Valida el formulario (o el motivo de "No hubo reunión") y envía POST o PUT a /api/registry-events.
  Future<void> _submitForm() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    if (!_formKey.currentState!.validate()) {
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

    if (_formStructure == null || _formStructure!['recordTypeId'] == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Error: Estructura de formulario inválida.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.errorColor,
        ),
      );
      return;
    }

    final int recordTypeId = _formStructure!['recordTypeId'] as int;
    setState(() => _isSaving = true);

    final Map<String, dynamic> payload = {
      'eventId': widget.eventId,
      'recordTypeId': recordTypeId,
      'organizationStructureId': _selectedStructureId,
      'isNoMeeting': _isNoMeeting,
      'noMeetingReason': _isNoMeeting ? _noMeetingReasonCtrl.text.trim() : null,
    };

    if (_isNoMeeting) {
      payload['dataJson'] = <String, dynamic>{};
    } else {
      final List<dynamic> fields =
          (_formStructure!['fields'] as List<dynamic>?) ?? [];
      final List<String> fieldOrder = fields
          .map((f) => f['name'].toString())
          .toList();
      _formData['_field_order'] = fieldOrder;
      payload['dataJson'] = _formData;
    }

    try {
      if (widget.existingReportId == null) {
        await _api.post(ApiConstants.registryEvents, payload);
      } else {
        await _api.put(
          '${ApiConstants.registryEvents}/${widget.existingReportId}',
          payload,
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isNoMeeting
                ? 'Justificación "No hubo reunión" registrada.'
                : (widget.existingReportId == null
                      ? 'Reporte enviado exitosamente.'
                      : 'Reporte actualizado exitosamente.'),
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.successColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Error al guardar: ${e.toString().replaceAll('Exception: ', '')}',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.errorColor,
        ),
      );
    }
  }

  /// Construye la pantalla con MasterLayout en modo formulario y botón de guardado en la barra superior.
  @override
  Widget build(BuildContext context) {
    return MasterLayout(
      title: widget.existingReportId != null
          ? 'Editar Reporte'
          : widget.eventName,
      mode: PageMode.form,
      onSave: _isLoading ? null : _submitForm,
      isSaving: _isSaving,
      child: _buildBody(),
    );
  }

  /// Renderiza los estados de carga, error o el formulario dinámico con la opción "No hubo reunión".
  Widget _buildBody() {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: colors.iconBackground),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.assignment_late_outlined,
                size: 60,
                color: colors.text.withValues(alpha: 0.3),
              ),
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                style: TextStyle(
                  fontSize: 16,
                  color: colors.text.withValues(alpha: 0.6),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.arrow_back, color: colors.buttonText),
                label: Text(
                  'Volver',
                  style: TextStyle(color: colors.buttonText),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.buttonBackground,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_formStructure == null) {
      return Center(
        child: Text(
          'Error desconocido cargando el formulario.',
          style: TextStyle(color: colors.text),
        ),
      );
    }

    final List<dynamic> fields =
        (_formStructure!['fields'] as List<dynamic>?) ?? [];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (_formStructure!['formName'] ?? 'Reporte de Evento').toString(),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: colors.text,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (_formStructure!['formDescription'] != null &&
                _formStructure!['formDescription'].toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6.0),
                child: Text(
                  _formStructure!['formDescription'].toString(),
                  style: TextStyle(color: colors.text.withValues(alpha: 0.7)),
                ),
              ),
            const SizedBox(height: 16),
            if (_availableStructures.length > 1)
              OrganizationStructureSelector(
                label: 'Estructura / Grupo que reporta (Opcional)',
                value: _selectedStructureId,
                structures: _availableStructures,
                allowNull: true,
                nullLabel: '(Automática según tu cargo principal)',
                onChanged: (val) => setState(() => _selectedStructureId = val),
              ),
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: _isNoMeeting
                    ? colors.warningColor.withValues(alpha: 0.12)
                    : colors.cardBackground,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isNoMeeting ? colors.warningColor : colors.cardBorder,
                ),
              ),
              child: SwitchListTile(
                title: Text(
                  'No hubo reunión',
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  'Actívalo si esta semana no se realizó la reunión para registrar el motivo y no figurar como faltante.',
                  style: TextStyle(
                    color: colors.text.withValues(alpha: 0.65),
                    fontSize: 12,
                  ),
                ),
                value: _isNoMeeting,
                activeThumbColor: colors.warningColor,
                onChanged: (val) => setState(() => _isNoMeeting = val),
              ),
            ),
            if (_isNoMeeting)
              TextFormField(
                controller: _noMeetingReasonCtrl,
                maxLines: 3,
                maxLength: 250,
                style: TextStyle(color: colors.text),
                decoration: InputDecoration(
                  labelText: 'Motivo por el cual no hubo reunión *',
                  hintText:
                      'Ej: Festivo nacional, retiro de iglesia, calamidad doméstica...',
                  prefixIcon: Icon(
                    Icons.event_busy,
                    color: colors.warningColor,
                  ),
                ),
                validator: (v) {
                  if (_isNoMeeting && (v == null || v.trim().isEmpty)) {
                    return 'Debes indicar el motivo de la no reunión.';
                  }
                  return null;
                },
              )
            else ...[
              Divider(color: colors.cardBorder),
              const SizedBox(height: 10),
              SystemRoleManager(
                allowedRoles: const [
                  SystemRoles.superAdmin,
                  SystemRoles.admin,
                  SystemRoles.lider,
                ],
                absorbPointer: true,
                child: Column(
                  children: fields.map((fieldConfig) {
                    return DynamicFieldWidget(
                      fieldConfig: Map<String, dynamic>.from(
                        fieldConfig as Map,
                      ),
                      currentFormData: _formData,
                      onValueChanged: (key, value) {
                        setState(() {
                          _formData[key] = value;
                        });
                      },
                    );
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                onPressed: _isSaving ? null : _submitForm,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isNoMeeting
                      ? colors.warningColor
                      : colors.buttonBackground,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _isSaving
                    ? const SizedBox.shrink()
                    : Icon(
                        _isNoMeeting ? Icons.event_busy : Icons.send,
                        color: colors.buttonText,
                      ),
                label: _isSaving
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.buttonText,
                        ),
                      )
                    : Text(
                        _isNoMeeting
                            ? 'REGISTRAR NO HUBO REUNIÓN'
                            : (widget.existingReportId == null
                                  ? 'ENVIAR REPORTE'
                                  : 'ACTUALIZAR REPORTE'),
                        style: TextStyle(
                          color: colors.buttonText,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}
