import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart' hide Border;
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_inputs.dart';
import '../../../widgets/ui_components/organization_structure_selector.dart';

/// Consola de ejecución y exportación de reportes tabulares semanales en formato nativo Excel (.xlsx).
/// Opera 100% en enteros (sin decimales) respetando filtros de fecha y jerarquía organizacional.
class ReportExportPage extends StatefulWidget {
  final Map<String, dynamic> reportData;

  /// Inicializa la consola con la plantilla de reporte seleccionada.
  const ReportExportPage({super.key, required this.reportData});

  /// Construye los bytes binarios de un libro Excel (.xlsx) con celdas enteras nativas (IntCellValue).
  static Uint8List buildXlsxBytes({
    required String sheetName,
    required List<String> headers,
    required List<Map<String, dynamic>> rows,
  }) {
    final excel = Excel.createExcel();
    final safeSheetName = sheetName
        .replaceAll(RegExp(r'[\[\]\*\?\/\\:]'), '')
        .trim();
    final finalSheetName = safeSheetName.isEmpty
        ? 'Reporte'
        : (safeSheetName.length > 31
              ? safeSheetName.substring(0, 31)
              : safeSheetName);

    final defaultSheet = excel.getDefaultSheet();
    final sheet = excel[finalSheetName];
    if (defaultSheet != null && defaultSheet != finalSheetName) {
      excel.delete(defaultSheet);
    }

    sheet.appendRow(headers.map<CellValue?>((h) => TextCellValue(h)).toList());

    const textColumns = {
      'Semana',
      'Fecha de Registro',
      'Evento',
      'Red / Estructura',
      'Líder Responsable',
    };

    for (final row in rows) {
      final List<CellValue?> excelRow = [];
      for (final h in headers) {
        final rawValue = row[h];
        if (rawValue == null) {
          excelRow.add(TextCellValue(''));
          continue;
        }

        if (!textColumns.contains(h)) {
          if (rawValue is num) {
            excelRow.add(IntCellValue(rawValue.ceil()));
            continue;
          }
          if (rawValue is String) {
            final parsed = num.tryParse(rawValue.trim());
            if (parsed != null) {
              excelRow.add(IntCellValue(parsed.ceil()));
              continue;
            }
          }
        }

        excelRow.add(TextCellValue(rawValue.toString()));
      }
      sheet.appendRow(excelRow);
    }

    final encoded = excel.encode();
    if (encoded == null) {
      throw Exception('No se pudo codificar el archivo Excel (.xlsx).');
    }
    return Uint8List.fromList(encoded);
  }

  @override
  State<ReportExportPage> createState() => _ReportExportPageState();
}

class _ReportExportPageState extends State<ReportExportPage> {
  final ApiService _api = ApiService();
  final TextEditingController _startDateCtrl = TextEditingController(
    text: 'Desde inicio',
  );
  final TextEditingController _endDateCtrl = TextEditingController(
    text: 'Hasta hoy',
  );

  DateTime? _startDate;
  DateTime? _endDate;
  int? _selectedStructureId;

  List<dynamic> _structures = [];
  bool _isLoading = false;
  List<Map<String, dynamic>> _previewData = [];
  List<String> _headers = [];

  /// Carga el árbol de estructuras visibles para habilitar el filtro jerárquico del reporte.
  @override
  void initState() {
    super.initState();
    _loadStructures();
  }

  /// Libera los controladores de fecha al cerrar la consola de exportación.
  @override
  void dispose() {
    _startDateCtrl.dispose();
    _endDateCtrl.dispose();
    super.dispose();
  }

  /// Obtiene las estructuras activas disponibles dentro de la rama del usuario autenticado.
  Future<void> _loadStructures() async {
    try {
      final res = await _api.get(ApiConstants.organizationStructures);
      if (mounted) {
        setState(() {
          _structures = res is List
              ? res.where((e) => e is Map && e['isDeleted'] != true).toList()
              : [];
        });
      }
    } catch (_) {}
  }

  /// Abre el selector de fecha inicial o final y actualiza el controlador correspondiente.
  Future<void> _pickDate(bool isStart) async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final picked = await showDatePicker(
      context: context,
      initialDate: (isStart ? _startDate : _endDate) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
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

    if (picked != null && mounted) {
      setState(() {
        final formatted = DateFormat('yyyy-MM-dd').format(picked);
        if (isStart) {
          _startDate = picked;
          _startDateCtrl.text = formatted;
        } else {
          _endDate = picked;
          _endDateCtrl.text = formatted;
        }
      });
    }
  }

  /// Ejecuta POST /api/reports/generate-flat y pobla la matriz semanal en pantalla.
  Future<void> _fetchPreviewData() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    dynamic configRaw = widget.reportData['configuration'];
    Map<String, dynamic> configMap = {};

    if (configRaw is String) {
      try {
        final decoded = jsonDecode(configRaw);
        if (decoded is Map) configMap = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    } else if (configRaw is Map) {
      configMap = Map<String, dynamic>.from(configRaw);
    }

    final int? recordTypeId = configMap['recordTypeId'] as int?;
    final List<String>? selectedColumns = configMap['selectedColumns'] is List
        ? List<String>.from(configMap['selectedColumns'] as List)
        : null;

    if (recordTypeId == null ||
        selectedColumns == null ||
        selectedColumns.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'La plantilla está incompleta. Edítela e intente nuevamente.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.warningColor,
        ),
      );
      return;
    }

    setState(() {
      _isLoading = true;
      _previewData.clear();
      _headers.clear();
    });

    try {
      final payload = {
        'recordTypeId': recordTypeId,
        'startDate': _startDate?.toIso8601String(),
        'endDate': _endDate?.toIso8601String(),
        'structureId': _selectedStructureId,
        'selectedColumns': selectedColumns,
      };

      final response = await _api.post(
        '${ApiConstants.reports}/generate-flat',
        payload,
      );
      final List<dynamic> data = response is List ? response : [];

      if (data.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'No se encontraron registros para los filtros seleccionados.',
                style: TextStyle(color: Colors.white),
              ),
              backgroundColor: colors.warningColor,
            ),
          );
        }
        return;
      }

      final firstRow = Map<String, dynamic>.from(data.first as Map);
      if (mounted) {
        setState(() {
          _headers = firstRow.keys.toList();
          _previewData = data
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Error cargando reporte: ${e.toString().replaceAll('Exception: ', '')}',
              style: const TextStyle(color: Colors.white),
            ),
            backgroundColor: colors.errorColor,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Exporta la matriz semanal en formato Excel nativo (.xlsx) con celdas enteras.
  Future<void> _exportToXlsx() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    if (_previewData.isEmpty) {
      await _fetchPreviewData();
      if (_previewData.isEmpty || !mounted) return;
    }

    try {
      final reportName = (widget.reportData['name'] ?? 'Reporte').toString();
      final bytes = ReportExportPage.buildXlsxBytes(
        sheetName: reportName,
        headers: _headers,
        rows: _previewData,
      );

      final safeFileName =
          'Reporte_${reportName.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_')}_${DateFormat('yyyyMMdd').format(DateTime.now())}';

      await FileSaver.instance.saveAs(
        name: safeFileName,
        bytes: bytes,
        fileExtension: 'xlsx',
        mimeType: MimeType.microsoftExcel,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            '¡Reporte Excel (.xlsx) exportado correctamente!',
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
            'Error exportando .xlsx: $e',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.errorColor,
        ),
      );
    }
  }

  /// Formatea valores numéricos de la tabla en enteros puros con separador de miles (cero decimales).
  String _formatUIValue(dynamic rawValue, bool isStringColumn) {
    if (rawValue == null) return '';
    if (isStringColumn) return rawValue.toString();

    if (rawValue is num) {
      return NumberFormat('#,##0', 'es_CO').format(rawValue.ceil());
    }
    if (rawValue is String) {
      final parsed = num.tryParse(rawValue.trim());
      if (parsed != null) {
        return NumberFormat('#,##0', 'es_CO').format(parsed.ceil());
      }
    }
    return rawValue.toString();
  }

  /// Construye la consola de filtros, vista previa tabular semanal y descarga nativa .xlsx.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    return MasterLayout(
      title: 'Consola de Reportes',
      mode: PageMode.form,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              color: colors.cardBackground,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: colors.cardBorder),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (widget.reportData['name'] ?? 'Reporte').toString(),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: colors.text,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OrganizationStructureSelector(
                      value: _selectedStructureId,
                      structures: _structures,
                      label: 'Filtrar por Sede / Red / Ministerio',
                      allowNull: true,
                      nullLabel: '(Todas las Estructuras)',
                      onChanged: (val) =>
                          setState(() => _selectedStructureId = val),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: AppTextField(
                            controller: _startDateCtrl,
                            label: 'Fecha Inicial',
                            readOnly: true,
                            onTap: () => _pickDate(true),
                            prefixIcon: Icons.calendar_today,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: AppTextField(
                            controller: _endDateCtrl,
                            label: 'Fecha Final',
                            readOnly: true,
                            onTap: () => _pickDate(false),
                            prefixIcon: Icons.calendar_today,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isLoading ? null : _fetchPreviewData,
                            icon: const Icon(Icons.search, size: 18),
                            label: const Text('CONSULTAR'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.buttonBackground,
                              foregroundColor: colors.buttonText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isLoading ? null : _exportToXlsx,
                            icon: const Icon(Icons.download, size: 18),
                            label: const Text('DESCARGAR .XLSX'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.successColor,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _isLoading
                  ? Center(
                      child: CircularProgressIndicator(
                        color: colors.iconBackground,
                      ),
                    )
                  : _previewData.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.table_chart_outlined,
                            size: 60,
                            color: colors.text.withValues(alpha: 0.3),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            "Seleccione filtros y presione 'CONSULTAR' para generar la matriz semanal.",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.text.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: colors.cardBackground,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Text(
                              'Matriz Semanal de Registros (${_previewData.length - 1} filas + Totales):',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: colors.text,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          Divider(color: colors.cardBorder, height: 1),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.vertical,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  headingRowColor: WidgetStateProperty.all(
                                    colors.inputBackground,
                                  ),
                                  columns: _headers
                                      .map(
                                        (h) => DataColumn(
                                          label: Text(
                                            h,
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: colors.text,
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  rows: _previewData.map((row) {
                                    final rowTitle =
                                        row['Semana']
                                            ?.toString()
                                            .toUpperCase() ??
                                        '';
                                    final isSubtotal = rowTitle.startsWith(
                                      'SUBTOTAL',
                                    );
                                    final isGrandTotal = rowTitle.startsWith(
                                      'TOTAL GENERAL',
                                    );
                                    final isHighlightRow =
                                        isSubtotal || isGrandTotal;

                                    return DataRow(
                                      color: isGrandTotal
                                          ? WidgetStateProperty.all(
                                              colors.iconBackground.withValues(
                                                alpha: 0.25,
                                              ),
                                            )
                                          : isSubtotal
                                          ? WidgetStateProperty.all(
                                              colors.iconBackground.withValues(
                                                alpha: 0.1,
                                              ),
                                            )
                                          : null,
                                      cells: _headers.map((h) {
                                        final isStringColumn =
                                            h == 'Semana' ||
                                            h == 'Fecha de Registro' ||
                                            h == 'Evento' ||
                                            h == 'Red / Estructura' ||
                                            h == 'Líder Responsable';
                                        final displayValue = _formatUIValue(
                                          row[h],
                                          isStringColumn,
                                        );

                                        return DataCell(
                                          Text(
                                            displayValue,
                                            style: TextStyle(
                                              color: isHighlightRow
                                                  ? colors.text
                                                  : colors.text.withValues(
                                                      alpha: 0.9,
                                                    ),
                                              fontWeight: isHighlightRow
                                                  ? FontWeight.bold
                                                  : FontWeight.normal,
                                              fontSize: isGrandTotal ? 14 : 13,
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    );
                                  }).toList(),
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
      ),
    );
  }
}
