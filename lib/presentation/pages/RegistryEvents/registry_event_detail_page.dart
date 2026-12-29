import 'dart:convert';
import 'dart:typed_data';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/user_session.dart';
import '../../../../data/services/api_service.dart';
import '../../widgets/master_layout.dart';
import '../../widgets/ui_components/app_network_image.dart';
import 'registry_form_page.dart';

/// Vista detallada semanal de los reportes de un evento con PDF individual limpio y PDF Consolidado Semanal.
/// Resuelve etiquetas legibles desde la plantilla, formatea Sí/No, moneda ($) y enteros, y muestra "No hubo reunión".
class RegistryEventDetailPage extends StatefulWidget {
  final String weekTitle;
  final String eventName;
  final List<dynamic> reportsList;

  /// Inicializa el visor de detalle semanal conservando el contrato existente desde Bitácora.
  const RegistryEventDetailPage({
    super.key,
    required this.weekTitle,
    required this.eventName,
    required this.reportsList,
  });

  /// Determina por nombre/etiqueta si una métrica numérica corresponde a moneda para anteponer "$".
  static bool isCurrencyField(String key, [String? label]) {
    final probe = '$key ${label ?? ''}'.toLowerCase();
    const keywords = [
      'ofrenda',
      'diezmo',
      'dinero',
      'monto',
      'valor',
      'efectivo',
      'transferencia',
      'finanza',
      'donacion',
      'donación',
      'recaudo',
      'primicia',
      'siembra',
    ];
    return keywords.any(probe.contains);
  }

  /// Formatea cualquier valor dinámico para UI o PDF: Sí/No, enteros con miles, moneda ($) o conteos de listas.
  static String formatReportValue(
    String fieldKey,
    dynamic rawValue, {
    String? label,
  }) {
    if (rawValue == null) return '-';

    if (rawValue is bool) {
      return rawValue ? 'Sí' : 'No';
    }

    if (rawValue is num) {
      final int intVal = rawValue.ceil();
      final formatted = NumberFormat('#,##0', 'es_CO').format(intVal);
      return isCurrencyField(fieldKey, label) ? '\$ $formatted' : formatted;
    }

    if (rawValue is List) {
      if (rawValue.isEmpty) return '0';
      final first = rawValue.first.toString();
      if (first.contains('media/') || first.startsWith('http')) {
        return '${rawValue.length} fotografía(s) adjunta(s)';
      }
      return '${rawValue.length} seleccionado(s)';
    }

    final text = rawValue.toString().trim();
    if (text.isEmpty) return '-';
    if (text.toLowerCase() == 'true') return 'Sí';
    if (text.toLowerCase() == 'false') return 'No';

    final parsedNum = num.tryParse(text);
    if (parsedNum != null && !fieldKey.toLowerCase().contains('fecha')) {
      final formatted = NumberFormat('#,##0', 'es_CO').format(parsedNum.ceil());
      return isCurrencyField(fieldKey, label) ? '\$ $formatted' : formatted;
    }

    return text;
  }

  /// Consolida en enteros puros (int) todas las variables numéricas de los reportes activos de la semana.
  /// Ignora claves técnicas (_field_order) y reportes marcados como "No hubo reunión".
  static Map<String, int> calculateWeeklyIntegerTotals(
    List<dynamic> reportsList,
  ) {
    final Map<String, int> totals = {};

    for (final rawReport in reportsList) {
      if (rawReport is! Map) continue;
      if (rawReport['isDeleted'] == true || rawReport['isNoMeeting'] == true) {
        continue;
      }

      final Map<String, dynamic>? dataMap = _decodeJsonMap(
        rawReport['dataJson'],
      );
      if (dataMap == null) continue;

      dataMap.forEach((key, value) {
        if (key.startsWith('_')) return;

        int? numeric;
        if (value is num) {
          numeric = value.ceil();
        } else if (value is String) {
          final parsed = num.tryParse(value.trim());
          if (parsed != null && !key.toLowerCase().contains('fecha')) {
            numeric = parsed.ceil();
          }
        }

        if (numeric != null) {
          totals[key] = (totals[key] ?? 0) + numeric;
        }
      });
    }

    return totals;
  }

  /// Decodifica de forma segura dataJson ya sea Map o String serializado.
  static Map<String, dynamic>? _decodeJsonMap(dynamic rawJson) {
    if (rawJson == null) return null;
    if (rawJson is Map) return Map<String, dynamic>.from(rawJson);
    if (rawJson is String && rawJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  @override
  State<RegistryEventDetailPage> createState() =>
      _RegistryEventDetailPageState();
}

class _RegistryEventDetailPageState extends State<RegistryEventDetailPage> {
  final ApiService _api = ApiService();
  final Map<int, Map<String, String>> _fieldLabelsByRecordType = {};
  bool _isGeneratingPdf = false;
  bool _wasModified = false;

  /// Carga en segundo plano las etiquetas humanas de cada RecordType presente en esta semana.
  @override
  void initState() {
    super.initState();
    _loadFieldLabels();
  }

  /// Consulta /api/record-types/{id} una vez por plantilla distinta para mostrar etiquetas limpias en UI y PDF.
  Future<void> _loadFieldLabels() async {
    final recordTypeIds = widget.reportsList
        .whereType()
        .map((r) => r['recordTypeId'])
        .whereType<int>()
        .toSet();

    for (final rtId in recordTypeIds) {
      try {
        final res = await _api.get('${ApiConstants.recordTypes}/$rtId');
        if (res is Map && res['fields'] is List) {
          final map = <String, String>{};
          for (final f in res['fields'] as List) {
            if (f is Map && f['name'] != null) {
              final key = f['name'].toString();
              final label = (f['label'] ?? key).toString().trim();
              map[key] = label.isNotEmpty ? label : _humanizeKey(key);
            }
          }
          _fieldLabelsByRecordType[rtId] = map;
        }
      } catch (_) {}
    }

    if (mounted) setState(() {});
  }

  /// Resuelve la etiqueta humana de un campo usando el catálogo cargado o humanizando la clave snake_case.
  String _resolveLabel(int? recordTypeId, String fieldKey) {
    if (recordTypeId != null) {
      final map = _fieldLabelsByRecordType[recordTypeId];
      if (map != null && map.containsKey(fieldKey)) {
        return map[fieldKey]!;
      }
    }
    return _humanizeKey(fieldKey);
  }

  /// Convierte una clave snake_case (ej. total_personas) en etiqueta capitalizada legible.
  String _humanizeKey(String rawKey) {
    final cleaned = rawKey.replaceAll('_', ' ').trim();
    if (cleaned.isEmpty) return rawKey;
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }

  /// Formatea fecha en español largo (ej. domingo, 23 de noviembre del 2026).
  String _formatVerboseDate(DateTime date) {
    return DateFormat("EEEE, d 'de' MMMM 'del' yyyy", 'es').format(date);
  }

  /// Retorna las claves ordenadas según `_field_order` ignorando metadatos internos.
  List<String> _orderedKeys(Map<String, dynamic> dataMap) {
    final List<String> ordered = [];
    final rawOrder = dataMap['_field_order'];
    if (rawOrder is List) {
      for (final item in rawOrder) {
        final k = item.toString();
        if (!k.startsWith('_') && dataMap.containsKey(k)) {
          ordered.add(k);
        }
      }
    }
    for (final k in dataMap.keys) {
      if (!k.startsWith('_') && !ordered.contains(k)) {
        ordered.add(k);
      }
    }
    return ordered;
  }

  /// Genera y descarga el PDF individual limpio con etiquetas humanas, estructura real, Sí/No y moneda ($).
  Future<void> _generateSinglePdf(Map<String, dynamic> report) async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    setState(() => _isGeneratingPdf = true);

    try {
      final pdf = pw.Document();
      final int? recordTypeId = report['recordTypeId'] as int?;
      final formName = (report['recordTypeName'] ?? 'Formulario').toString();
      final leaderName = (report['leaderName'] ?? 'Desconocido').toString();
      final structureName =
          (report['organizationStructureName'] ?? 'Sede / General').toString();
      final bool isNoMeeting = report['isNoMeeting'] == true;
      final String noMeetingReason =
          (report['noMeetingReason'] ?? 'Sin motivo especificado').toString();

      final dateStr = report['registryDate']?.toString();
      final date = dateStr != null
          ? DateTime.tryParse(dateStr)?.toLocal()
          : null;
      final fullDate = date != null
          ? '${_formatVerboseDate(date)} • ${DateFormat('HH:mm').format(date)}'
          : 'N/A';

      final dataMap = RegistryEventDetailPage._decodeJsonMap(
        report['dataJson'],
      );
      final orderedKeys = dataMap != null ? _orderedKeys(dataMap) : <String>[];

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.all(28),
          build: (_) => [
            pw.Header(
              level: 0,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    widget.eventName.toUpperCase(),
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    '${widget.weekTitle}  |  Formulario: $formName',
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(color: PdfColors.grey400),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Estructura / Grupo: $structureName'),
                  pw.Text('Líder responsable: $leaderName'),
                  pw.Text('Fecha de registro: $fullDate'),
                ],
              ),
            ),
            pw.SizedBox(height: 14),
            if (isNoMeeting)
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: PdfColors.amber50,
                  border: pw.Border.all(color: PdfColors.amber700),
                ),
                child: pw.Text(
                  'NO HUBO REUNIÓN — Motivo: $noMeetingReason',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                ),
              )
            else if (orderedKeys.isNotEmpty)
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey400),
                columnWidths: const {
                  0: pw.FlexColumnWidth(2),
                  1: pw.FlexColumnWidth(3),
                },
                children: [
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(
                      color: PdfColors.grey200,
                    ),
                    children: [
                      _pdfCell('Campo', bold: true),
                      _pdfCell('Valor Registrado', bold: true),
                    ],
                  ),
                  ...orderedKeys.map((k) {
                    final label = _resolveLabel(recordTypeId, k);
                    final formatted = RegistryEventDetailPage.formatReportValue(
                      k,
                      dataMap![k],
                      label: label,
                    );
                    return pw.TableRow(
                      children: [_pdfCell(label), _pdfCell(formatted)],
                    );
                  }),
                ],
              ),
          ],
        ),
      );

      final bytes = Uint8List.fromList(await pdf.save());
      final safeName =
          'Reporte_${widget.eventName.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_')}_${report['id']}';

      await FileSaver.instance.saveAs(
        name: safeName,
        bytes: bytes,
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'PDF individual descargado exitosamente.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.successColor,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Error generando PDF: $e',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  /// Genera y descarga el PDF Consolidado Semanal con todos los reportes de la vista y los totales enteros.
  Future<void> _generateWeeklyConsolidatedPdf() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    setState(() => _isGeneratingPdf = true);

    try {
      final pdf = pw.Document();
      final totals = RegistryEventDetailPage.calculateWeeklyIntegerTotals(
        widget.reportsList,
      );
      final int? primaryRtId =
          widget.reportsList.isNotEmpty && widget.reportsList.first is Map
          ? (widget.reportsList.first as Map)['recordTypeId'] as int?
          : null;

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => [
            pw.Header(
              level: 0,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'CONSOLIDADO SEMANAL — ${widget.eventName.toUpperCase()}',
                    style: pw.TextStyle(
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    '${widget.weekTitle}  |  Total reportes: ${widget.reportsList.length}',
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
            ),
            if (totals.isNotEmpty) ...[
              pw.Text(
                'RESUMEN CONSOLIDADO DE MÉTRICAS',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey400),
                columnWidths: const {
                  0: pw.FlexColumnWidth(3),
                  1: pw.FlexColumnWidth(2),
                },
                children: [
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(
                      color: PdfColors.blueGrey100,
                    ),
                    children: [
                      _pdfCell('Indicador', bold: true),
                      _pdfCell('Total Semanal', bold: true),
                    ],
                  ),
                  ...totals.entries.map((entry) {
                    final label = _resolveLabel(primaryRtId, entry.key);
                    final formatted = RegistryEventDetailPage.formatReportValue(
                      entry.key,
                      entry.value,
                      label: label,
                    );
                    return pw.TableRow(
                      children: [
                        _pdfCell(label),
                        _pdfCell(formatted, bold: true),
                      ],
                    );
                  }),
                ],
              ),
              pw.SizedBox(height: 16),
            ],
            pw.Text(
              'DETALLE POR ESTRUCTURA Y LÍDER',
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            ...widget.reportsList.whereType().map((raw) {
              final report = Map<String, dynamic>.from(raw);
              final int? rtId = report['recordTypeId'] as int?;
              final structureName =
                  (report['organizationStructureName'] ?? 'Sede / General')
                      .toString();
              final leaderName = (report['leaderName'] ?? 'Desconocido')
                  .toString();
              final bool isNoMeeting = report['isNoMeeting'] == true;
              final reason = (report['noMeetingReason'] ?? '').toString();
              final dataMap = RegistryEventDetailPage._decodeJsonMap(
                report['dataJson'],
              );
              final keys = dataMap != null ? _orderedKeys(dataMap) : <String>[];

              return pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 10),
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      '$structureName  —  $leaderName',
                      style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 10,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    if (isNoMeeting)
                      pw.Text(
                        'NO HUBO REUNIÓN: $reason',
                        style: const pw.TextStyle(
                          fontSize: 9,
                          color: PdfColors.orange900,
                        ),
                      )
                    else
                      pw.Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: keys.map((k) {
                          final lbl = _resolveLabel(rtId, k);
                          final val = RegistryEventDetailPage.formatReportValue(
                            k,
                            dataMap![k],
                            label: lbl,
                          );
                          return pw.Text(
                            '$lbl: $val',
                            style: const pw.TextStyle(fontSize: 9),
                          );
                        }).toList(),
                      ),
                  ],
                ),
              );
            }),
          ],
        ),
      );

      final bytes = Uint8List.fromList(await pdf.save());
      final safeName =
          'Consolidado_${widget.eventName.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_')}_${DateFormat('yyyyMMdd').format(DateTime.now())}';

      await FileSaver.instance.saveAs(
        name: safeName,
        bytes: bytes,
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'PDF Consolidado Semanal descargado exitosamente.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.successColor,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Error generando consolidado: $e',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  /// Crea una celda de tabla PDF con relleno estándar y peso tipográfico opcional.
  pw.Widget _pdfCell(String text, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 9,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  /// Construye la vista detallada de reportes semanales, botón de Consolidado PDF y tarjetas limpias.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final currentMemberId = UserSession().currentUser?.memberId;
    final totals = RegistryEventDetailPage.calculateWeeklyIntegerTotals(
      widget.reportsList,
    );
    final int? primaryRtId =
        widget.reportsList.isNotEmpty && widget.reportsList.first is Map
        ? (widget.reportsList.first as Map)['recordTypeId'] as int?
        : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _wasModified);
      },
      child: MasterLayout(
        title: widget.eventName,
        mode: PageMode.view,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.date_range,
                          color: colors.iconBackground,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.weekTitle,
                            style: TextStyle(
                              color: colors.text,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _isGeneratingPdf
                            ? null
                            : _generateWeeklyConsolidatedPdf,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.successColor,
                          foregroundColor: Colors.white,
                        ),
                        icon: _isGeneratingPdf
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.picture_as_pdf, size: 18),
                        label: Text(
                          _isGeneratingPdf
                              ? 'Generando PDF...'
                              : 'DESCARGAR PDF CONSOLIDADO SEMANAL',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              ...widget.reportsList.whereType().map((raw) {
                final report = Map<String, dynamic>.from(raw);
                return _buildReportCard(report, currentMemberId, colors);
              }),
              if (totals.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(top: 10, bottom: 30),
                  decoration: BoxDecoration(
                    color: colors.iconBackground.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colors.iconBackground.withValues(alpha: 0.4),
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.functions,
                            color: colors.iconBackground,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'CONSOLIDADO TOTAL DE LA SEMANA',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: colors.text,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                      Divider(color: colors.cardBorder, height: 20),
                      ...totals.entries.map((e) {
                        final label = _resolveLabel(primaryRtId, e.key);
                        final formatted =
                            RegistryEventDetailPage.formatReportValue(
                              e.key,
                              e.value,
                              label: label,
                            );
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.0),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                    color: colors.text.withValues(alpha: 0.85),
                                  ),
                                ),
                              ),
                              Text(
                                formatted,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: colors.iconBackground,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Renderiza la tarjeta expandible de un reporte individual con PDF, edición por ventana y galería R2.
  Widget _buildReportCard(
    Map<String, dynamic> report,
    int? currentMemberId,
    AppThemeColors colors,
  ) {
    final int? recordTypeId = report['recordTypeId'] as int?;
    final formName = (report['recordTypeName'] ?? 'Formulario').toString();
    final rawLeaderName = (report['leaderName'] ?? 'Sin líder').toString();
    final structureName =
        (report['organizationStructureName'] ?? 'Sede / General').toString();
    final leaderId = report['leaderId'];
    final int eventId = (report['eventId'] as int?) ?? 0;
    final bool isNoMeeting = report['isNoMeeting'] == true;
    final String noMeetingReason = (report['noMeetingReason'] ?? '').toString();

    final bool isMyOwn =
        leaderId != null &&
        currentMemberId != null &&
        leaderId == currentMemberId;
    final String displayLeader = isMyOwn ? 'Mí (Yo)' : rawLeaderName;

    final dateStr = report['registryDate']?.toString();
    final DateTime? date = dateStr != null
        ? DateTime.tryParse(dateStr)?.toLocal()
        : null;
    final String formattedTime = date != null
        ? DateFormat('HH:mm').format(date)
        : '--:--';

    // Prioriza la bandera canEdit calculada por el servidor contra REPORT_EDIT_WINDOW_HOURS.
    final bool canEdit = report['canEdit'] is bool
        ? report['canEdit'] as bool
        : (isMyOwn &&
              date != null &&
              DateTime.now().difference(date).inHours <= 24);

    final dataMap = RegistryEventDetailPage._decodeJsonMap(report['dataJson']);

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: colors.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isNoMeeting ? colors.warningColor : colors.cardBorder,
          width: 1.2,
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.only(
            left: 16,
            right: 12,
            top: 8,
            bottom: 8,
          ),
          iconColor: colors.iconBackground,
          collapsedIconColor: colors.text.withValues(alpha: 0.5),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isNoMeeting ? Icons.event_busy : Icons.person,
                    size: 16,
                    color: isNoMeeting
                        ? colors.warningColor
                        : colors.iconBackground,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$structureName • $displayLeader',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: colors.text,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    formattedTime,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.text.withValues(alpha: 0.7),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Descargar PDF Individual',
                    visualDensity: VisualDensity.compact,
                    onPressed: _isGeneratingPdf
                        ? null
                        : () => _generateSinglePdf(report),
                    icon: Icon(
                      Icons.picture_as_pdf,
                      size: 18,
                      color: colors.successColor,
                    ),
                  ),
                  if (canEdit)
                    IconButton(
                      tooltip: 'Editar Reporte',
                      visualDensity: VisualDensity.compact,
                      onPressed: () async {
                        final ok = await Navigator.push<bool>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RegistryFormPage(
                              eventId: eventId,
                              eventName: widget.eventName,
                              existingReportId: report['id'] as int?,
                            ),
                          ),
                        );
                        if (ok == true && mounted) {
                          _wasModified = true;
                          Navigator.pop(context, true);
                        }
                      },
                      icon: Icon(
                        Icons.edit,
                        size: 18,
                        color: colors.iconBackground,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      isNoMeeting
                          ? 'NO HUBO REUNIÓN ($formName)'
                          : 'Formulario: $formName',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isNoMeeting
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: isNoMeeting
                            ? colors.warningColor
                            : colors.text.withValues(alpha: 0.7),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    date != null ? _formatVerboseDate(date) : 'N/A',
                    style: TextStyle(
                      fontSize: 10,
                      color: colors.text.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ],
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Divider(color: colors.cardBorder, height: 18),
                  if (isNoMeeting)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.warningColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Motivo: $noMeetingReason',
                        style: TextStyle(
                          color: colors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else if (dataMap == null || dataMap.isEmpty)
                    Text(
                      'Sin datos registrados.',
                      style: TextStyle(color: colors.text),
                    )
                  else
                    _buildDynamicJsonViewer(recordTypeId, dataMap, colors),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Pinta cada variable del reporte usando su etiqueta legible, Sí/No, moneda ($) y miniaturas R2 si es galería.
  Widget _buildDynamicJsonViewer(
    int? recordTypeId,
    Map<String, dynamic> dataMap,
    AppThemeColors colors,
  ) {
    final keys = _orderedKeys(dataMap);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: keys.map((key) {
        final label = _resolveLabel(recordTypeId, key);
        final rawValue = dataMap[key];

        if (rawValue is List &&
            rawValue.isNotEmpty &&
            (rawValue.first.toString().contains('media/') ||
                rawValue.first.toString().startsWith('http'))) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colors.text.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: rawValue
                      .map(
                        (url) => AppNetworkImage(
                          imageUrl: url.toString(),
                          width: 72,
                          height: 72,
                          borderRadius: BorderRadius.circular(8),
                          fallback: Container(
                            width: 72,
                            height: 72,
                            color: colors.inputBackground,
                            child: const Icon(Icons.broken_image, size: 20),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          );
        }

        final display = RegistryEventDetailPage.formatReportValue(
          key,
          rawValue,
          label: label,
        );

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.text.withValues(alpha: 0.78),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: Text(
                  display,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: colors.text,
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
