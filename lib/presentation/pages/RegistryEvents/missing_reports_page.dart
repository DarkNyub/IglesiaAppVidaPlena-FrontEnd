import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/services/api_service.dart';
import '../../widgets/master_layout.dart';
import '../../widgets/ui_components/organization_structure_selector.dart';

/// Tablero semanal de Faltantes por Reportar para Facilitadores, Pastores y Administradores.
/// Consulta GET /api/registry-events/missing respetando RLS descendente y excluyendo reportes y "No hubo reunión".
class MissingReportsPage extends StatefulWidget {
  final DateTime? initialReferenceDate;

  /// Inicializa el tablero en la semana actual o en la fecha de referencia solicitada.
  const MissingReportsPage({super.key, this.initialReferenceDate});

  @override
  State<MissingReportsPage> createState() => _MissingReportsPageState();
}

class _MissingReportsPageState extends State<MissingReportsPage> {
  final ApiService _api = ApiService();

  late DateTime _referenceDate;
  int? _selectedStructureId;
  List<dynamic> _structures = [];

  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _summary;

  /// Carga el árbol de estructuras visibles y el resumen inicial de faltantes.
  @override
  void initState() {
    super.initState();
    _referenceDate = widget.initialReferenceDate ?? DateTime.now();
    _loadInitial();
  }

  /// Obtiene estructuras activas de la rama y dispara la consulta inicial de cumplimiento.
  Future<void> _loadInitial() async {
    try {
      final res = await _api.get(ApiConstants.organizationStructures);
      if (mounted && res is List) {
        _structures = res
            .where((s) => s is Map && s['isDeleted'] != true)
            .toList();
      }
    } catch (_) {}

    await _loadMissingReports();
  }

  /// Consulta GET /api/registry-events/missing para la semana y estructura seleccionadas.
  Future<void> _loadMissingReports() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final String? structureParam = _selectedStructureId?.toString();
    final params = <String, String>{
      'referenceDate': DateFormat('yyyy-MM-dd').format(_referenceDate),
      'structureId': ?structureParam,
    };

    try {
      final queryStr = Uri(queryParameters: params).query;
      final res = await _api.get(
        '${ApiConstants.registryEventsMissing}?$queryStr',
      );
      if (!mounted) return;
      setState(() {
        _summary = res is Map ? Map<String, dynamic>.from(res) : null;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  /// Desplaza la fecha de referencia 7 días atrás o adelante y recarga el resumen semanal.
  void _shiftWeek(int days) {
    setState(() {
      _referenceDate = _referenceDate.add(Duration(days: days));
    });
    _loadMissingReports();
  }

  /// Copia el número de teléfono del líder faltante para agilizar seguimiento pastoral.
  void _copyPhone(String phone, String leaderName) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    Clipboard.setData(ClipboardData(text: phone));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Teléfono de $leaderName copiado ($phone).',
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: colors.successColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Construye el tablero con navegador semanal, filtro jerárquico, tarjetas KPI y listado de faltantes.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final weekLabel =
        (_summary?['weekLabel'] ??
                'Semana de ${DateFormat('dd/MM/yyyy').format(_referenceDate)}')
            .toString();
    final int expected = (_summary?['totalExpected'] as int?) ?? 0;
    final int submitted = (_summary?['totalSubmitted'] as int?) ?? 0;
    final int noMeeting = (_summary?['totalNoMeeting'] as int?) ?? 0;
    final int missing = (_summary?['totalMissing'] as int?) ?? 0;
    final List<dynamic> missingItems =
        (_summary?['missingItems'] as List<dynamic>?) ?? [];

    return MasterLayout(
      title: 'Faltantes por Reportar',
      mode: PageMode.view,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            decoration: BoxDecoration(
              color: colors.cardBackground,
              border: Border(bottom: BorderSide(color: colors.cardBorder)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Semana anterior',
                      onPressed: _isLoading ? null : () => _shiftWeek(-7),
                      icon: Icon(Icons.chevron_left, color: colors.text),
                    ),
                    Expanded(
                      child: Text(
                        weekLabel,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.text,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Semana siguiente',
                      onPressed: _isLoading ? null : () => _shiftWeek(7),
                      icon: Icon(Icons.chevron_right, color: colors.text),
                    ),
                  ],
                ),
                if (_structures.length > 1)
                  OrganizationStructureSelector(
                    label: 'Filtrar por Sede / Red / Grupo',
                    value: _selectedStructureId,
                    structures: _structures,
                    allowNull: true,
                    nullLabel: 'Toda mi rama organizacional',
                    onChanged: (val) {
                      setState(() => _selectedStructureId = val);
                      _loadMissingReports();
                    },
                  ),
                Row(
                  children: [
                    _kpiBox('Esperados', expected, colors.infoColor, colors),
                    const SizedBox(width: 6),
                    _kpiBox('Enviados', submitted, colors.successColor, colors),
                    const SizedBox(width: 6),
                    _kpiBox(
                      'No Reunión',
                      noMeeting,
                      colors.warningColor,
                      colors,
                    ),
                    const SizedBox(width: 6),
                    _kpiBox('Faltantes', missing, colors.errorColor, colors),
                  ],
                ),
                const SizedBox(height: 6),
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
                : _errorMessage != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.errorColor),
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _loadMissingReports,
                    color: colors.iconBackground,
                    child: missingItems.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 100),
                              Icon(
                                Icons.verified,
                                size: 72,
                                color: colors.successColor,
                              ),
                              const SizedBox(height: 14),
                              Center(
                                child: Text(
                                  expected == 0
                                      ? 'No hay reportes programados para esta semana.'
                                      : '¡Cumplimiento del 100%! No hay faltantes esta semana.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: colors.text,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: missingItems.length,
                            itemBuilder: (context, index) {
                              final item = missingItems[index] as Map;
                              final leaderName =
                                  (item['leaderName'] ?? 'Sin nombre')
                                      .toString();
                              final phone = (item['leaderPhone'] ?? '')
                                  .toString()
                                  .trim();
                              final structureName =
                                  (item['structureName'] ?? 'Estructura')
                                      .toString();
                              final roleName = (item['roleName'] ?? '')
                                  .toString();
                              final eventName = (item['eventName'] ?? 'Evento')
                                  .toString();
                              final formName =
                                  (item['recordTypeName'] ?? 'Formulario')
                                      .toString();

                              return Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                color: colors.cardBackground,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(
                                    color: colors.errorColor.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: colors.errorColor
                                        .withValues(alpha: 0.14),
                                    child: Icon(
                                      Icons.pending_actions,
                                      color: colors.errorColor,
                                      size: 20,
                                    ),
                                  ),
                                  title: Text(
                                    '$structureName • $leaderName',
                                    style: TextStyle(
                                      color: colors.text,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '$eventName ($formName)${roleName.isNotEmpty ? ' • $roleName' : ''}',
                                      style: TextStyle(
                                        color: colors.text.withValues(
                                          alpha: 0.72,
                                        ),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  trailing: phone.isNotEmpty
                                      ? IconButton(
                                          tooltip: 'Copiar teléfono ($phone)',
                                          icon: Icon(
                                            Icons.phone,
                                            color: colors.iconBackground,
                                          ),
                                          onPressed: () =>
                                              _copyPhone(phone, leaderName),
                                        )
                                      : null,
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

  /// Construye un indicador numérico compacto para el tablero semanal de cumplimiento.
  Widget _kpiBox(String label, int value, Color accent, AppThemeColors colors) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Text(
              value.toString(),
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.bold,
                fontSize: 17,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                color: colors.text.withValues(alpha: 0.75),
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
