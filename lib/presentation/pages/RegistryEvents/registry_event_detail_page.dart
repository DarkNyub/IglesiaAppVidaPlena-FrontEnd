import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:file_saver/file_saver.dart';
import '../../widgets/master_layout.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/user_session.dart';
import '../RegistryEvents/registry_form_page.dart';

class RegistryEventDetailPage extends StatelessWidget {
  final String weekTitle;
  final String eventName;
  final List<dynamic> reportsList;

  const RegistryEventDetailPage({
    super.key,
    required this.weekTitle,
    required this.eventName,
    required this.reportsList,
  });

  // 🔥 NUEVO: TRADUCTOR DE FECHAS A FORMATO LARGO (Ej: domingo, 23 de noviembre del 2026)
  String _formatVerboseDate(DateTime date) {
    const days = [
      'lunes',
      'martes',
      'miércoles',
      'jueves',
      'viernes',
      'sábado',
      'domingo',
    ];
    const months = [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];

    final dayName = days[date.weekday - 1];
    final monthName = months[date.month - 1];

    return '$dayName, ${date.day} de $monthName del ${date.year}';
  }

  // 🔥 FORMATEADOR INTELIGENTE (Ahora también intercepta fechas)
  String _formatValue(dynamic rawValue) {
    if (rawValue == null || rawValue.toString().isEmpty) return '';

    // Si es número, le pone miles y decimales
    if (rawValue is num) {
      if (rawValue == rawValue.truncateToDouble()) {
        return NumberFormat('#,##0', 'es_CO').format(rawValue);
      } else {
        return NumberFormat('#,##0.00', 'es_CO').format(rawValue);
      }
    }

    // Si es texto, revisamos si tiene estructura de fecha (yyyy-MM-dd)
    if (rawValue is String) {
      final dateRegExp = RegExp(r'^\d{4}-\d{2}-\d{2}$');
      if (dateRegExp.hasMatch(rawValue)) {
        final d = DateTime.tryParse(rawValue);
        if (d != null) {
          return _formatVerboseDate(d);
        }
      }
    }

    return rawValue.toString();
  }

  Map<String, num> _calculateTotals() {
    Map<String, num> totals = {};
    List<String> masterFieldOrder = [];

    for (var report in reportsList) {
      var rawJson = report['dataJson'];
      if (rawJson is String) {
        try {
          rawJson = jsonDecode(rawJson);
        } catch (_) {
          rawJson = null;
        }
      }

      if (rawJson is Map<String, dynamic> &&
          rawJson.containsKey('_field_order')) {
        final List<dynamic> order = rawJson['_field_order'];
        masterFieldOrder = order.map((e) => e.toString()).toList();
        break;
      }
    }

    for (var report in reportsList) {
      if (report['isDeleted'] == true) continue;

      var rawJson = report['dataJson'];
      if (rawJson is String) {
        try {
          rawJson = jsonDecode(rawJson);
        } catch (_) {
          rawJson = null;
        }
      }

      if (rawJson is Map<String, dynamic>) {
        rawJson.forEach((key, value) {
          if (key == '_field_order') return;

          num? numericValue;
          if (value is num) {
            numericValue = value;
          } else if (value is String) {
            numericValue = num.tryParse(value);
          }

          if (numericValue != null) {
            totals[key] = (totals[key] ?? 0) + numericValue;
          }
        });
      }
    }

    if (masterFieldOrder.isEmpty) return totals;

    Map<String, num> orderedTotals = {};
    for (var fieldKey in masterFieldOrder) {
      if (totals.containsKey(fieldKey)) {
        orderedTotals[fieldKey] = totals[fieldKey]!;
      }
    }

    totals.forEach((key, value) {
      if (!orderedTotals.containsKey(key)) {
        orderedTotals[key] = value;
      }
    });

    return orderedTotals;
  }

  // 🔥 PDF COMPACTO Y LINEAL
  Future<void> _generateAndDownloadPdf(
    BuildContext context,
    Map<String, dynamic> report,
    String formName,
    String leaderName,
    String formattedFullDate,
  ) async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("Generando PDF...", style: TextStyle(color: colors.text)),
        backgroundColor: colors.iconBackground,
        duration: const Duration(seconds: 1),
      ),
    );

    try {
      final pdf = pw.Document();

      var rawJson = report['dataJson'];
      if (rawJson is String) {
        try {
          rawJson = jsonDecode(rawJson);
        } catch (_) {
          rawJson = null;
        }
      }

      Map<String, dynamic> dataMap = {};
      List<String> order = [];

      if (rawJson is Map) {
        dataMap = Map<String, dynamic>.from(rawJson);
        final dynamic orderObj = dataMap['_field_order'];

        if (orderObj != null && orderObj is List) {
          order = orderObj.map((e) => e.toString()).toList();
        } else {
          order = dataMap.keys.where((k) => k != '_field_order').toList();
        }
      }

      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(40), // Márgenes más limpios
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                // Cabecera súper compacta
                pw.Text(
                  'Reporte: $formName',
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Text(
                  'Líder Responsable: $leaderName',
                  style: const pw.TextStyle(fontSize: 12),
                ),
                pw.Text(
                  'Fecha de Registro: $formattedFullDate',
                  style: const pw.TextStyle(fontSize: 12),
                ),
                pw.SizedBox(height: 12),
                pw.Divider(thickness: 0.5),
                pw.SizedBox(height: 12),

                // Iterar sobre los datos del JSON en formato (Etiqueta: Valor)
                if (dataMap.isEmpty)
                  pw.Text(
                    'Sin datos registrados.',
                    style: const pw.TextStyle(fontSize: 11),
                  )
                else
                  ...order
                      .where(
                        (k) => k != '_field_order' && dataMap.containsKey(k),
                      )
                      .map((key) {
                        final value = dataMap[key];
                        final String label = key
                            .toString()
                            .replaceAll('_', ' ')
                            .toUpperCase();
                        final String displayValue = _formatValue(value);

                        return pw.Container(
                          margin: const pw.EdgeInsets.only(
                            bottom: 6,
                          ), // Espacio mínimo entre variables
                          child: pw.Row(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                '$label: ',
                                style: pw.TextStyle(
                                  fontSize: 11,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.Expanded(
                                child: pw.Text(
                                  displayValue,
                                  style: const pw.TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
              ],
            );
          },
        ),
      );

      final Uint8List bytes = await pdf.save();
      final String safeFormName = formName.replaceAll(
        RegExp(r'[^a-zA-Z0-9]'),
        '_',
      );
      final String safeDate = formattedFullDate.replaceAll(
        RegExp(r'[^a-zA-Z0-9]'),
        '_',
      );
      final String fileName = "Reporte_${safeFormName}_$safeDate";

      await FileSaver.instance.saveAs(
        name: fileName,
        bytes: bytes,
        fileExtension: "pdf",
        mimeType: MimeType.pdf,
      );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              "PDF descargado exitosamente",
              style: TextStyle(color: colors.text),
            ),
            backgroundColor: colors.successColor,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              "Error generando PDF: $e",
              style: TextStyle(color: colors.text),
            ),
            backgroundColor: colors.errorColor,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final currentMemberId = UserSession().currentUser?.memberId;
    final totals = _calculateTotals();

    return MasterLayout(
      title: eventName,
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
              child: Row(
                children: [
                  Icon(
                    Icons.date_range,
                    color: colors.iconBackground,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    weekTitle,
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),

            ...reportsList.map((report) {
              final formName = report['recordTypeName'] ?? 'Formulario';
              final rawLeaderName = report['leaderName'] ?? 'Sin líder';
              final leaderId = report['leaderId'];
              final isDeleted = report['isDeleted'] ?? false;
              final eventId = report['eventId'] ?? 0;

              final bool isMyOwn =
                  (leaderId != null &&
                  currentMemberId != null &&
                  leaderId == currentMemberId);
              final String displayLeader = isMyOwn ? "Mí (Yo)" : rawLeaderName;

              final dateStr = report['registryDate'];
              final DateTime? date = dateStr != null
                  ? DateTime.tryParse(dateStr)?.toLocal()
                  : null;

              // 🔥 APLICAMOS LA FECHA VERBOSA TAMBIÉN AQUÍ EN LA INTERFAZ
              final String formattedTime = date != null
                  ? DateFormat('HH:mm').format(date)
                  : '--:--';
              final String formattedFullDate = date != null
                  ? "${_formatVerboseDate(date)} a las $formattedTime"
                  : 'N/A';

              bool canEdit = false;
              if (isMyOwn && date != null && !isDeleted) {
                final now = DateTime.now();
                canEdit =
                    (date.year == now.year &&
                    date.month == now.month &&
                    date.day == now.day);
              }

              var rawJson = report['dataJson'];
              if (rawJson is String) {
                try {
                  rawJson = jsonDecode(rawJson);
                } catch (_) {
                  rawJson = null;
                }
              }

              return Card(
                margin: const EdgeInsets.only(bottom: 14),
                color: colors.cardBackground,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: isDeleted ? colors.errorColor : colors.cardBorder,
                    width: 1.2,
                  ),
                ),
                child: Theme(
                  data: Theme.of(
                    context,
                  ).copyWith(dividerColor: Colors.transparent),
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
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.person,
                                    size: 16,
                                    color: colors.iconBackground,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      displayLeader,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: colors.text,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                Icon(
                                  Icons.access_time,
                                  size: 13,
                                  color: colors.text.withValues(alpha: 0.6),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  formattedTime,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.text.withValues(alpha: 0.7),
                                  ),
                                ),
                                if (isDeleted) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    "ANULADO",
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: colors.errorColor,
                                    ),
                                  ),
                                ],
                                // 🔥 BOTÓN DE DESCARGA PDF
                                InkWell(
                                  onTap: () => _generateAndDownloadPdf(
                                    context,
                                    report,
                                    formName,
                                    displayLeader,
                                    formattedFullDate,
                                  ),
                                  borderRadius: BorderRadius.circular(20),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    margin: const EdgeInsets.only(left: 10),
                                    decoration: BoxDecoration(
                                      color: colors.successColor.withValues(
                                        alpha: 0.15,
                                      ),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: colors.successColor.withValues(
                                          alpha: 0.3,
                                        ),
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.picture_as_pdf,
                                      size: 14,
                                      color: colors.successColor,
                                    ),
                                  ),
                                ),
                                if (canEdit)
                                  InkWell(
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => RegistryFormPage(
                                            eventId: eventId,
                                            eventName: eventName,
                                            existingReportId: report['id'],
                                          ),
                                        ),
                                      );
                                    },
                                    borderRadius: BorderRadius.circular(20),
                                    child: Container(
                                      padding: const EdgeInsets.all(6),
                                      margin: const EdgeInsets.only(left: 10),
                                      decoration: BoxDecoration(
                                        color: colors.iconBackground.withValues(
                                          alpha: 0.15,
                                        ),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: colors.iconBorder,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.edit,
                                        size: 14,
                                        color: colors.iconBackground,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                "Formulario: $formName",
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.text.withValues(alpha: 0.7),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              date != null
                                  ? _formatVerboseDate(date)
                                  : 'N/A', // Fecha verbosa en el subtítulo
                              style: TextStyle(
                                fontSize: 10,
                                color: colors.text.withValues(alpha: 0.5),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          left: 16,
                          right: 16,
                          bottom: 16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Divider(color: colors.cardBorder, height: 20),
                            rawJson == null
                                ? Text(
                                    "Sin datos registrados",
                                    style: TextStyle(color: colors.text),
                                  )
                                : _buildDynamicJsonViewer(rawJson, colors),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),

            const SizedBox(height: 10),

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
                          "CONSOLIDADO TOTAL DE LA SEMANA",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: colors.text,
                            letterSpacing: 1.1,
                          ),
                        ),
                      ],
                    ),
                    Divider(color: colors.cardBorder, height: 20),

                    ...totals.entries.map((e) {
                      final label = e.key.replaceAll('_', ' ').toUpperCase();
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4.0),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              label,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: colors.text.withValues(alpha: 0.8),
                              ),
                            ),
                            Text(
                              _formatValue(e.value),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: colors.iconBackground,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDynamicJsonViewer(dynamic json, AppThemeColors colors) {
    if (json is! Map) return const SizedBox.shrink();

    final Map<String, dynamic> dataMap = Map<String, dynamic>.from(json);
    List<Widget> widgets = [];

    List<dynamic> order =
        dataMap['_field_order'] ??
        dataMap.keys.where((k) => k != '_field_order').toList();

    for (var key in order) {
      if (key == '_field_order' || !dataMap.containsKey(key)) continue;

      final value = dataMap[key];
      final String label = key.toString().replaceAll('_', ' ').toUpperCase();

      widgets.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6.0),
          // 🔥 EN LA INTERFAZ TAMBIÉN LO VOLVEMOS LINEAL
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$label: ',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: colors.text.withValues(alpha: 0.8),
                  fontSize: 13,
                ),
              ),
              Expanded(
                child: Text(
                  _formatValue(value),
                  style: TextStyle(color: colors.text, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(children: widgets);
  }
}
