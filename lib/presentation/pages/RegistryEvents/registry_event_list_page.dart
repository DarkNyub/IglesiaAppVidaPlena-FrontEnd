import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../widgets/master_layout.dart';
import 'missing_reports_page.dart';
import 'registry_event_detail_page.dart';

/// Historial semanal de formularios enviados (Bitácora) agrupado por semana y evento.
/// Respeta FIRST_DAY_OF_WEEK global (Lunes o Domingo) y ofrece acceso rápido a Faltantes por Reportar.
class RegistryEventListPage extends StatefulWidget {
  const RegistryEventListPage({super.key});

  /// Calcula la etiqueta de semana ("Semana del dd/MM/yyyy al dd/MM/yyyy") según startDay (1=Lunes, 7=Domingo).
  static String computeWeekRangeLabel(DateTime date, int startDay) {
    final int daysToSubtract = startDay == 7
        ? (date.weekday == DateTime.sunday ? 0 : date.weekday)
        : (date.weekday - 1);

    final startDate = DateTime(
      date.year,
      date.month,
      date.day,
    ).subtract(Duration(days: daysToSubtract));
    final endDate = startDate.add(const Duration(days: 6));

    final formatter = DateFormat('dd/MM/yyyy');
    return 'Semana del ${formatter.format(startDate)} al ${formatter.format(endDate)}';
  }

  @override
  State<RegistryEventListPage> createState() => _RegistryEventListPageState();
}

class _RegistryEventListPageState extends State<RegistryEventListPage> {
  final GenericRepository _registryRepo = GenericRepository(
    endpoint: ApiConstants.registryEvents,
  );

  List<dynamic> _allReports = [];
  Map<String, Map<String, List<dynamic>>> _groupedByWeekAndEvent = {};
  bool _isLoading = true;
  int _firstDayOfWeek = 1;
  String _searchQuery = '';

  /// Carga los reportes visibles y el parámetro global FIRST_DAY_OF_WEEK al iniciar la pantalla.
  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Consulta la bitácora en servidor y agrupa por semana respetando la configuración global.
  Future<void> _loadData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final configuredStartDay =
          int.tryParse(prefs.getString('FIRST_DAY_OF_WEEK') ?? '1') ?? 1;
      final reports = await _registryRepo.getAll();

      if (!mounted) return;
      setState(() {
        _firstDayOfWeek = configuredStartDay == 7 ? 7 : 1;
        _allReports = reports;
        _processAndGroupData();
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Agrupa los registros filtrados por semana cronológica descendente y luego por nombre de evento.
  void _processAndGroupData() {
    final Map<String, Map<String, List<dynamic>>> groups = {};

    final now = DateTime.now();
    final currentWeekKey = RegistryEventListPage.computeWeekRangeLabel(
      now,
      _firstDayOfWeek,
    );
    groups[currentWeekKey] = {};

    final lowerQuery = _searchQuery.trim().toLowerCase();

    for (final raw in _allReports) {
      if (raw is! Map) continue;
      if (lowerQuery.isNotEmpty) {
        final evName = (raw['eventName'] ?? '').toString().toLowerCase();
        final leaderName = (raw['leaderName'] ?? '').toString().toLowerCase();
        final structName = (raw['organizationStructureName'] ?? '')
            .toString()
            .toLowerCase();
        if (!evName.contains(lowerQuery) &&
            !leaderName.contains(lowerQuery) &&
            !structName.contains(lowerQuery)) {
          continue;
        }
      }

      final dateStr = raw['registryDate']?.toString();
      final DateTime date = dateStr != null
          ? (DateTime.tryParse(dateStr) ?? now).toLocal()
          : now;

      final weekRange = RegistryEventListPage.computeWeekRangeLabel(
        date,
        _firstDayOfWeek,
      );
      final eventName = (raw['eventName'] ?? 'Evento sin Nombre').toString();

      groups.putIfAbsent(weekRange, () => {});
      groups[weekRange]!.putIfAbsent(eventName, () => []);
      groups[weekRange]![eventName]!.add(raw);
    }

    _groupedByWeekAndEvent = groups;
  }

  /// Abre el detalle de los reportes de un evento en una semana y recarga si hubo ediciones.
  Future<void> _navigateToEventDetail(
    String weekTitle,
    String eventName,
    List<dynamic> eventReports,
  ) async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RegistryEventDetailPage(
          weekTitle: weekTitle,
          eventName: eventName,
          reportsList: eventReports,
        ),
      ),
    );
    if (updated == true && mounted) {
      _loadData();
    }
  }

  /// Navega al tablero semanal de Faltantes por Reportar.
  void _openMissingReports() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MissingReportsPage()),
    );
  }

  /// Construye la bitácora semanal con búsqueda, acceso directo a Faltantes y tarjetas por evento.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final weekKeys = _groupedByWeekAndEvent.keys.toList();

    return MasterLayout(
      title: 'Bitácora de Formularios',
      mode: PageMode.list,
      enableSearch: true,
      onSearch: (q) {
        setState(() {
          _searchQuery = q;
          _processAndGroupData();
        });
      },
      customActions: [
        MasterAction(
          label: 'Faltantes por Reportar',
          icon: Icons.pending_actions,
          onPressed: _openMissingReports,
        ),
      ],
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colors.cardBackground,
              border: Border(bottom: BorderSide(color: colors.cardBorder)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.calendar_view_week,
                  size: 16,
                  color: colors.text.withValues(alpha: 0.65),
                ),
                const SizedBox(width: 6),
                Text(
                  _firstDayOfWeek == 7
                      ? 'Corte: Domingo a Sábado'
                      : 'Corte: Lunes a Domingo',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.text.withValues(alpha: 0.7),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _openMissingReports,
                  icon: Icon(
                    Icons.pending_actions,
                    size: 16,
                    color: colors.warningColor,
                  ),
                  label: Text(
                    'Ver Faltantes',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: colors.warningColor,
                    ),
                  ),
                ),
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
                : RefreshIndicator(
                    onRefresh: _loadData,
                    color: colors.iconBackground,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: weekKeys.length,
                      itemBuilder: (context, index) {
                        final weekTitle = weekKeys[index];
                        final eventsMap = _groupedByWeekAndEvent[weekTitle]!;

                        return Card(
                          elevation: 2,
                          margin: const EdgeInsets.only(bottom: 14),
                          color: colors.cardBackground,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: colors.cardBorder,
                              width: 1.5,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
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
                                        weekTitle,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: colors.text,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Divider(color: colors.cardBorder, height: 20),
                                if (eventsMap.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4.0,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.pending_actions,
                                          size: 14,
                                          color: colors.text.withValues(
                                            alpha: 0.5,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Sin reportes enviados en esta semana aún.',
                                          style: TextStyle(
                                            color: colors.text.withValues(
                                              alpha: 0.6,
                                            ),
                                            fontSize: 13,
                                            fontStyle: FontStyle.italic,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  Column(
                                    children: eventsMap.entries.map((entry) {
                                      final eventName = entry.key;
                                      final reports = entry.value;
                                      final noMeetingCount = reports
                                          .where(
                                            (r) =>
                                                r is Map &&
                                                r['isNoMeeting'] == true,
                                          )
                                          .length;

                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 6.0,
                                        ),
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          onTap: () => _navigateToEventDetail(
                                            weekTitle,
                                            eventName,
                                            reports,
                                          ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.inputBackground
                                                  .withValues(alpha: 0.4),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: colors.cardBorder
                                                    .withValues(alpha: 0.5),
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.assignment_turned_in,
                                                  size: 16,
                                                  color: colors.iconBackground,
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    eventName,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: colors.text,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                ),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: colors.iconBackground
                                                        .withValues(
                                                          alpha: 0.15,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    noMeetingCount > 0
                                                        ? '${reports.length} reg. ($noMeetingCount no reun.)'
                                                        : '${reports.length} cargado(s)',
                                                    style: TextStyle(
                                                      color:
                                                          colors.iconBackground,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                Icon(
                                                  Icons.chevron_right,
                                                  size: 18,
                                                  color: colors.text.withValues(
                                                    alpha: 0.5,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                              ],
                            ),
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
}
