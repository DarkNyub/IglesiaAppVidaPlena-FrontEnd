import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../widgets/master_layout.dart';
import 'registry_form_page.dart';

/// Pantalla principal operativa del rol Lider con los eventos pendientes de reportar.
/// Soporta múltiples sombreros mostrando un selector de formularios con specificRecordTypeId activo.
class RegistryEventPendingListPage extends StatefulWidget {
  const RegistryEventPendingListPage({super.key});

  @override
  State<RegistryEventPendingListPage> createState() =>
      _RegistryEventPendingListPageState();
}

class _RegistryEventPendingListPageState
    extends State<RegistryEventPendingListPage> {
  final GenericRepository _repository = GenericRepository(
    endpoint: ApiConstants.events,
  );
  final ApiService _api = ApiService();

  List<dynamic> _allItems = [];
  List<dynamic> _filteredItems = [];
  bool _isLoading = true;
  String _currentQuery = '';
  String _sortBy = 'date';
  bool _ascending = true;

  /// Carga los eventos pendientes del usuario autenticado al iniciar la pantalla.
  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Consulta GET /api/events desde el servidor y actualiza los filtros locales.
  Future<void> _loadData() async {
    try {
      final data = await _repository.getAll();
      if (mounted) {
        setState(() {
          _allItems = data;
          _applyFilters();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Calcula la próxima ocurrencia visible de un evento puntual o recurrente.
  DateTime _getNextOccurrenceDate(dynamic event) {
    final dateRaw = event['date'];
    if (dateRaw == null) return DateTime.now();

    final startDate = DateTime.tryParse(dateRaw.toString()) ?? DateTime.now();
    final type = (event['recurrenceType'] ?? 'NONE').toString().toUpperCase();

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDay = DateTime(startDate.year, startDate.month, startDate.day);

    if (type == 'NONE') {
      return startDate;
    }

    final DateTime cursor = startDay.isAfter(today) ? startDay : today;

    if (type == 'DAILY') {
      return cursor;
    }

    if (type == 'WEEKLY') {
      final bitmask = _parseWeekDaysBitmask(event['recurringDays']);
      if (bitmask == 0) return cursor;

      for (int i = 0; i < 7; i++) {
        final testDate = cursor.add(Duration(days: i));
        final int dayBit = 1 << (testDate.weekday - 1);
        if ((bitmask & dayBit) != 0) {
          return testDate;
        }
      }
    }

    if (type == 'MONTHLY') {
      DateTime testMonth = DateTime(cursor.year, cursor.month, startDate.day);
      if (testMonth.isBefore(cursor)) {
        testMonth = DateTime(cursor.year, cursor.month + 1, startDate.day);
      }
      return testMonth;
    }

    if (type == 'ANNUALLY' || type == 'YEARLY') {
      DateTime testYear = DateTime(cursor.year, startDate.month, startDate.day);
      if (testYear.isBefore(cursor)) {
        testYear = DateTime(cursor.year + 1, startDate.month, startDate.day);
      }
      return testYear;
    }

    return cursor;
  }

  /// Filtra por nombre/estructura y ordena los eventos pendientes según la selección del usuario.
  void _applyFilters() {
    List<dynamic> temp = List<dynamic>.from(_allItems);
    if (_currentQuery.isNotEmpty) {
      final lower = _currentQuery.toLowerCase();
      temp = temp.where((item) {
        final name = (item['name'] ?? '').toString().toLowerCase();
        final org = (item['organizationStructureName'] ?? '')
            .toString()
            .toLowerCase();
        return name.contains(lower) || org.contains(lower);
      }).toList();
    }

    temp.sort((a, b) {
      int cmp = 0;
      switch (_sortBy) {
        case 'name':
          final nameA = (a['name'] ?? '').toString().toLowerCase();
          final nameB = (b['name'] ?? '').toString().toLowerCase();
          cmp = nameA.compareTo(nameB);
          break;
        case 'date':
        default:
          final dateA = _getNextOccurrenceDate(a);
          final dateB = _getNextOccurrenceDate(b);
          cmp = dateA.compareTo(dateB);
          break;
      }
      return _ascending ? cmp : -cmp;
    });

    _filteredItems = temp;
  }

  /// Convierte recurringDays (entero bitmask o enum serializado como texto) a máscara de bits uniforme.
  int _parseWeekDaysBitmask(dynamic raw) {
    if (raw == null) return 0;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();

    final text = raw.toString().trim();
    final numeric = int.tryParse(text);
    if (numeric != null) return numeric;

    int mask = 0;
    final lower = text.toLowerCase();
    if (lower.contains('monday')) mask |= 1;
    if (lower.contains('tuesday')) mask |= 2;
    if (lower.contains('wednesday')) mask |= 4;
    if (lower.contains('thursday')) mask |= 8;
    if (lower.contains('friday')) mask |= 16;
    if (lower.contains('saturday')) mask |= 32;
    if (lower.contains('sunday')) mask |= 64;
    return mask;
  }

  /// Traduce la máscara de días semanales a abreviaturas compactas (L,M,X,J,V,S,D).
  String _decodeRecurringDays(dynamic raw) {
    final bitmask = _parseWeekDaysBitmask(raw);
    if (bitmask == 0) return '';
    final List<String> days = [];
    if ((bitmask & 1) != 0) days.add('L');
    if ((bitmask & 2) != 0) days.add('M');
    if ((bitmask & 4) != 0) days.add('X');
    if ((bitmask & 8) != 0) days.add('J');
    if ((bitmask & 16) != 0) days.add('V');
    if ((bitmask & 32) != 0) days.add('S');
    if ((bitmask & 64) != 0) days.add('D');
    return days.join(',');
  }

  /// Construye la etiqueta legible de recurrencia para la tarjeta del evento.
  String _getRecurrenceText(Map<String, dynamic> item) {
    final type = (item['recurrenceType'] ?? 'NONE').toString().toUpperCase();
    if (type == 'NONE') return '';
    final int interval = item['recurrenceInterval'] is int
        ? item['recurrenceInterval'] as int
        : 1;

    if (type == 'DAILY') {
      return interval == 1 ? 'Diario' : 'Cada $interval días';
    }
    if (type == 'WEEKLY') {
      final days = _decodeRecurringDays(item['recurringDays']);
      return interval == 1 ? 'Semanal ($days)' : 'Cada $interval sem ($days)';
    }
    if (type == 'MONTHLY') {
      return interval == 1 ? 'Mensual' : 'Cada $interval meses';
    }
    if (type == 'ANNUALLY' || type == 'YEARLY') {
      return interval == 1 ? 'Anual' : 'Cada $interval años';
    }
    return '';
  }

  /// Consulta los formularios habilitados para el evento y abre directamente el único o muestra el selector múltiple.
  Future<void> _handleEventTap(dynamic event, AppThemeColors colors) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Center(
        child: CircularProgressIndicator(color: colors.iconBackground),
      ),
    );

    try {
      final int eventId = event['id'] as int;
      final String eventName = (event['name'] ?? 'Evento').toString();

      final response = await _api.get(ApiConstants.eventStructure(eventId));

      if (!mounted) return;
      Navigator.pop(context);

      if (response is List && response.length > 1) {
        _showMultipleFormsBottomSheet(response, eventId, eventName, colors);
      } else {
        int? targetRecordTypeId;
        if (response is List && response.isNotEmpty) {
          targetRecordTypeId = response.first['recordTypeId'] as int?;
        } else if (response is Map) {
          targetRecordTypeId = response['recordTypeId'] as int?;
        }

        if (targetRecordTypeId != null) {
          await _openFormAndRefresh(
            eventId: eventId,
            eventName: eventName,
            specificRecordTypeId: targetRecordTypeId,
          );
        } else {
          _showErrorSnackbar(
            'Este evento no tiene formularios pendientes asignados a tus cargos.',
            colors,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        _showErrorSnackbar(e.toString().replaceAll('Exception: ', ''), colors);
      }
    }
  }

  /// Abre RegistryFormPage pasando el specificRecordTypeId elegido y recarga la lista al guardar exitosamente.
  Future<void> _openFormAndRefresh({
    required int eventId,
    required String eventName,
    required int specificRecordTypeId,
  }) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RegistryFormPage(
          eventId: eventId,
          eventName: eventName,
          specificRecordTypeId: specificRecordTypeId,
        ),
      ),
    );

    if (result == true && mounted) {
      setState(() => _isLoading = true);
      await _loadData();
    }
  }

  /// Muestra un SnackBar flotante de error adaptado al tema activo.
  void _showErrorSnackbar(String msg, AppThemeColors colors) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: colors.errorColor,
      ),
    );
  }

  /// Despliega el selector de formularios pendientes cuando el líder tiene múltiples sombreros en un mismo evento.
  void _showMultipleFormsBottomSheet(
    List<dynamic> forms,
    int eventId,
    String eventName,
    AppThemeColors colors,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: colors.cardBorder,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Múltiples Roles Detectados',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: colors.text,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                "Selecciona qué reporte deseas llenar ahora para '$eventName':",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: colors.text.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 20),
              ...forms.map((form) {
                final int? recordTypeId = form['recordTypeId'] as int?;
                return Card(
                  elevation: 0,
                  color: colors.inputBackground,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: colors.cardBorder),
                  ),
                  child: ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: colors.iconBackground.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.assignment,
                        color: colors.iconBackground,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      (form['formName'] ?? 'Formulario sin nombre').toString(),
                      style: TextStyle(
                        color: colors.text,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      (form['formDescription'] ?? 'Toca para llenar')
                          .toString(),
                      style: TextStyle(
                        color: colors.text.withValues(alpha: 0.6),
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      color: colors.text.withValues(alpha: 0.5),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      if (recordTypeId != null) {
                        _openFormAndRefresh(
                          eventId: eventId,
                          eventName: eventName,
                          specificRecordTypeId: recordTypeId,
                        );
                      }
                    },
                  ),
                );
              }),
              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  /// Construye el listado buscable y ordenable de eventos pendientes con pull-to-refresh.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    return MasterLayout(
      title: 'Eventos para Reportar',
      mode: PageMode.list,
      enableSearch: true,
      onSearch: (q) {
        setState(() {
          _currentQuery = q;
          _applyFilters();
        });
      },
      enableSort: true,
      sortOptions: const [
        SortOption('Fecha Más Próxima', 'date'),
        SortOption('Nombre', 'name'),
      ],
      onSort: (val, asc) {
        setState(() {
          _sortBy = val;
          _ascending = asc;
          _applyFilters();
        });
      },
      child: _isLoading
          ? Center(
              child: CircularProgressIndicator(color: colors.iconBackground),
            )
          : RefreshIndicator(
              onRefresh: _loadData,
              color: colors.iconBackground,
              child: _filteredItems.isEmpty
                  ? ListView(
                      children: [
                        const SizedBox(height: 120),
                        Icon(
                          Icons.event_available,
                          size: 80,
                          color: colors.text.withValues(alpha: 0.3),
                        ),
                        const SizedBox(height: 20),
                        Center(
                          child: Text(
                            'No tienes eventos pendientes por llenar.',
                            style: TextStyle(
                              fontSize: 16,
                              color: colors.text.withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _filteredItems.length,
                      itemBuilder: (context, index) => _buildEventCard(
                        context,
                        _filteredItems[index],
                        colors,
                      ),
                    ),
            ),
    );
  }

  /// Renderiza la tarjeta individual de un evento con fecha formateada vía intl, sede y badges.
  Widget _buildEventCard(
    BuildContext context,
    dynamic event,
    AppThemeColors colors,
  ) {
    final dateObj = _getNextOccurrenceDate(event);
    final dayStr = dateObj.day.toString();
    final monthStr = DateFormat(
      'MMM',
      'es',
    ).format(dateObj).replaceAll('.', '').toUpperCase();
    final orgName = (event['organizationStructureName'] ?? 'Evento Global')
        .toString();
    final bool isInPerson = event['isInPerson'] ?? true;
    final recurrenceText = _getRecurrenceText(
      Map<String, dynamic>.from(event as Map),
    );

    return Card(
      elevation: 2,
      margin: const EdgeInsets.only(bottom: 12),
      color: colors.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: colors.iconBackground.withValues(alpha: 0.3),
          width: 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _handleEventTap(event, colors),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colors.iconBackground,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.iconBorder),
                  boxShadow: [
                    BoxShadow(
                      color: colors.iconBackground.withValues(alpha: 0.3),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Text(
                      dayStr,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: colors.iconColor,
                      ),
                    ),
                    Text(
                      monthStr,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: colors.iconColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (event['name'] ?? 'Evento').toString(),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: colors.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.business,
                          size: 12,
                          color: colors.text.withValues(alpha: 0.5),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            orgName,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.text.withValues(alpha: 0.8),
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _buildBadge(
                          isInPerson ? 'Presencial' : 'Virtual',
                          isInPerson ? Icons.location_on : Icons.videocam,
                          colors,
                        ),
                        if (recurrenceText.isNotEmpty)
                          _buildBadge(recurrenceText, Icons.repeat, colors),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.iconBackground,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: colors.iconBackground.withValues(alpha: 0.4),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.edit_document,
                  color: colors.iconColor,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Construye un chip compacto de metadato (modalidad o recurrencia) para la tarjeta de evento.
  Widget _buildBadge(String text, IconData icon, AppThemeColors colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: colors.text.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: colors.text.withValues(alpha: 0.7)),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: colors.text.withValues(alpha: 0.8),
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
