import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_saver/file_saver.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_inputs.dart';
import '../../../widgets/ui_components/organization_structure_selector.dart';

/// Visor de gráficas de tendencias semanales en barras agrupadas con exportación PNG de alta resolución.
/// Fija la leyenda de métricas fuera del scroll horizontal y formatea todos los indicadores en enteros puros.
class ReportViewerPage extends StatefulWidget {
  final Map<String, dynamic> reportData;

  /// Inicializa el visor gráfico con la plantilla de reporte seleccionada.
  const ReportViewerPage({super.key, required this.reportData});

  @override
  State<ReportViewerPage> createState() => _ReportViewerPageState();
}

class _ReportViewerPageState extends State<ReportViewerPage> {
  static const List<Color> _barColors = [
    Colors.blueAccent,
    Colors.orangeAccent,
    Colors.greenAccent,
    Colors.redAccent,
    Colors.purpleAccent,
    Colors.tealAccent,
  ];

  final ApiService _api = ApiService();
  final GlobalKey _chartKey = GlobalKey();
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
  List<dynamic> _chartData = [];
  List<String> _uniqueMetrics = [];

  /// Carga el árbol de estructuras visibles para filtrar las tendencias por sede o red.
  @override
  void initState() {
    super.initState();
    _loadStructures();
  }

  /// Libera los controladores de fecha al cerrar la pantalla de tendencias.
  @override
  void dispose() {
    _startDateCtrl.dispose();
    _endDateCtrl.dispose();
    super.dispose();
  }

  /// Consulta las estructuras activas permitidas para el usuario autenticado.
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

  /// Abre el selector de fecha inicial o final adaptado al tema dinámico.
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
      final formatted = DateFormat('yyyy-MM-dd').format(picked);
      setState(() {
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

  /// Consulta POST /api/reports/generate-chart y extrae la lista ordenada de métricas enteras.
  Future<void> _fetchChartData() async {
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
            'Plantilla incompleta.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.warningColor,
        ),
      );
      return;
    }

    setState(() {
      _isLoading = true;
      _chartData.clear();
      _uniqueMetrics.clear();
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
        '${ApiConstants.reports}/generate-chart',
        payload,
      );
      final List<dynamic> data = response is List ? response : [];

      final Set<String> metricKeys = {};
      for (final group in data) {
        if (group is Map && group['metrics'] is Map) {
          metricKeys.addAll(
            (group['metrics'] as Map).keys.map((k) => k.toString()),
          );
        }
      }

      if (mounted) {
        setState(() {
          _uniqueMetrics = metricKeys.toList();
          _chartData = data;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Error cargando gráfica: ${e.toString().replaceAll('Exception: ', '')}',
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

  /// Captura el lienzo completo de la gráfica como imagen PNG en alta resolución (pixelRatio 3.0).
  Future<void> _exportChartToPNG() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    if (_chartData.isEmpty) return;

    try {
      final boundary =
          _chartKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;

      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) return;

      final Uint8List pngBytes = byteData.buffer.asUint8List();
      final reportName = (widget.reportData['name'] ?? 'Grafica')
          .toString()
          .replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
      final fileName =
          'Grafica_${reportName}_${DateFormat('yyyyMMdd').format(DateTime.now())}';

      await FileSaver.instance.saveAs(
        name: fileName,
        bytes: pngBytes,
        fileExtension: 'png',
        mimeType: MimeType.png,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              '¡Gráfica PNG exportada exitosamente!',
              style: TextStyle(color: Colors.white),
            ),
            backgroundColor: colors.successColor,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Error exportando gráfica: $e',
              style: const TextStyle(color: Colors.white),
            ),
            backgroundColor: colors.errorColor,
          ),
        );
      }
    }
  }

  /// Construye la leyenda de colores que permanece fija encima del área de scroll horizontal.
  Widget _buildLegendWrap(AppThemeColors colors) {
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: _uniqueMetrics.asMap().entries.map((entry) {
        final color = _barColors[entry.key % _barColors.length];
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 5),
            Text(
              entry.value,
              style: TextStyle(
                color: colors.text,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  /// Construye la pantalla de tendencias con leyenda fija fuera del scroll horizontal y gráfica exportable.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final double screenWidth = MediaQuery.of(context).size.width - 32;
    final double groupWidth = (_uniqueMetrics.length * 18.0) + 54.0;
    final double calculatedWidth = (_chartData.length * groupWidth) + 84.0;
    final double chartCanvasWidth = calculatedWidth > screenWidth
        ? calculatedWidth
        : screenWidth;

    return MasterLayout(
      title: 'Tendencias de Crecimiento',
      mode: PageMode.form,
      helpModuleKey: 'reports_trends',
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
                      (widget.reportData['name'] ?? 'Reporte Gráfico')
                          .toString(),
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
                            onPressed: _isLoading ? null : _fetchChartData,
                            icon: const Icon(Icons.show_chart, size: 18),
                            label: const Text('VER TENDENCIA'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.buttonBackground,
                              foregroundColor: colors.buttonText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: (_isLoading || _chartData.isEmpty)
                                ? null
                                : _exportChartToPNG,
                            icon: const Icon(Icons.image, size: 18),
                            label: const Text('DESCARGAR PNG'),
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
            const SizedBox(height: 12),
            if (!_isLoading && _chartData.isNotEmpty) ...[
              // Leyenda fija fuera del scroll horizontal para mantenerse visible al desplazar semanas.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.cardBorder),
                ),
                child: _buildLegendWrap(colors),
              ),
              const SizedBox(height: 10),
            ],
            Expanded(
              child: _isLoading
                  ? Center(
                      child: CircularProgressIndicator(
                        color: colors.iconBackground,
                      ),
                    )
                  : _chartData.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.bar_chart,
                            size: 60,
                            color: colors.text.withValues(alpha: 0.3),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Seleccione un rango y presione "VER TENDENCIA" para graficar.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.text.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: RepaintBoundary(
                          key: _chartKey,
                          child: Container(
                            width: chartCanvasWidth,
                            color: colors.background,
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Text(
                                  (widget.reportData['name'] ?? 'Reporte')
                                      .toString()
                                      .toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: colors.text,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 28),
                                SizedBox(
                                  height: 340,
                                  child: _buildGroupedBarChart(colors),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// Construye la gráfica de barras agrupadas con valores estrictamente enteros en eje Y y tooltips.
  Widget _buildGroupedBarChart(AppThemeColors colors) {
    double maxY = 0;
    for (final group in _chartData) {
      final metrics = (group is Map && group['metrics'] is Map)
          ? group['metrics'] as Map
          : const {};
      for (final val in metrics.values) {
        final dVal = (val as num).toDouble();
        if (dVal > maxY) maxY = dVal;
      }
    }

    maxY = maxY == 0 ? 10 : (maxY * 1.3).ceilToDouble();

    return BarChart(
      BarChartData(
        maxY: maxY,
        barTouchData: BarTouchData(
          enabled: false,
          touchTooltipData: BarTouchTooltipData(
            tooltipPadding: EdgeInsets.zero,
            tooltipMargin: 4,
            getTooltipColor: (_) => Colors.transparent,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final intValue = rod.toY.ceil();
              final label = intValue >= 10000
                  ? NumberFormat.compact(locale: 'es').format(intValue)
                  : NumberFormat('#,##0', 'es_CO').format(intValue);
              return BarTooltipItem(
                label,
                TextStyle(
                  color: colors.text,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 42,
              getTitlesWidget: (val, meta) {
                final index = val.toInt();
                if (index >= 0 && index < _chartData.length) {
                  final label = (_chartData[index]['groupName'] ?? '')
                      .toString();
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 10,
                        color: colors.text.withValues(alpha: 0.8),
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                return const Text('');
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 46,
              getTitlesWidget: (v, m) {
                if (v != v.roundToDouble()) return const SizedBox.shrink();
                return Text(
                  NumberFormat.compact(locale: 'es').format(v.toInt()),
                  style: TextStyle(
                    color: colors.text.withValues(alpha: 0.6),
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                );
              },
            ),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
        ),
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (v) => FlLine(
            color: colors.cardBorder.withValues(alpha: 0.5),
            strokeWidth: 1,
            dashArray: [5, 5],
          ),
        ),
        barGroups: _chartData.asMap().entries.map((e) {
          final groupIndex = e.key;
          final Map<dynamic, dynamic> metrics =
              (e.value is Map && e.value['metrics'] is Map)
              ? e.value['metrics'] as Map
              : const {};

          final List<BarChartRodData> rods = [];
          for (int i = 0; i < _uniqueMetrics.length; i++) {
            final metricName = _uniqueMetrics[i];
            final val = (metrics[metricName] as num?)?.ceil().toDouble() ?? 0.0;
            rods.add(
              BarChartRodData(
                toY: val,
                color: _barColors[i % _barColors.length],
                width: 14,
                borderRadius: BorderRadius.circular(4),
              ),
            );
          }

          return BarChartGroupData(
            x: groupIndex,
            barsSpace: 4,
            barRods: rods,
            showingTooltipIndicators: List.generate(rods.length, (idx) => idx),
          );
        }).toList(),
      ),
    );
  }
}
