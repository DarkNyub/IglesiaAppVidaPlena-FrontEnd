import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/system_role_manager.dart';
import '../../../../core/user_session.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../../widgets/master_layout.dart';
import 'event_form_page.dart';

/// Listado administrativo de eventos del calendario con búsqueda, ordenamiento y control por rol.
/// Corrige la lectura de organizationStructureName, reserva bajas a SuperAdmin y habilita ayuda "?".
class EventListPage extends StatefulWidget {
  const EventListPage({super.key});

  @override
  State<EventListPage> createState() => _EventListPageState();
}

class _EventListPageState extends State<EventListPage> {
  final GenericRepository _repository = GenericRepository(
    endpoint: ApiConstants.events,
  );

  List<dynamic> _allItems = [];
  List<dynamic> _filteredItems = [];
  bool _isLoading = true;
  String _currentQuery = '';
  String _sortBy = 'date';
  bool _ascending = false;

  /// Carga el listado completo de eventos visibles al iniciar la pantalla.
  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Obtiene GET /api/events desde el backend y aplica filtros locales.
  Future<void> _loadData() async {
    try {
      final data = await _repository.getAll();
      if (!mounted) return;
      setState(() {
        _allItems = data;
        _applyFilters();
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Filtra por nombre o sede y ordena por fecha o nombre según selección del usuario.
  void _applyFilters() {
    List<dynamic> temp = List<dynamic>.from(_allItems);
    if (_currentQuery.trim().isNotEmpty) {
      final lower = _currentQuery.trim().toLowerCase();
      temp = temp.where((item) {
        if (item is! Map) return false;
        final name = (item['name'] ?? '').toString().toLowerCase();
        final org =
            (item['organizationStructureName'] ??
                    item['organizationStructure']?['name'] ??
                    '')
                .toString()
                .toLowerCase();
        return name.contains(lower) || org.contains(lower);
      }).toList();
    }

    temp.sort((a, b) {
      int cmp = 0;
      if (_sortBy == 'name') {
        final nameA = (a['name'] ?? '').toString().toLowerCase();
        final nameB = (b['name'] ?? '').toString().toLowerCase();
        cmp = nameA.compareTo(nameB);
      } else {
        final dateA =
            DateTime.tryParse((a['date'] ?? '').toString()) ?? DateTime(2000);
        final dateB =
            DateTime.tryParse((b['date'] ?? '').toString()) ?? DateTime(2000);
        cmp = dateA.compareTo(dateB);
      }
      return _ascending ? cmp : -cmp;
    });

    _filteredItems = temp;
  }

  /// Abre EventFormPage para crear o editar un evento y recarga al guardar.
  Future<void> _navigateToForm([Map<String, dynamic>? item]) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => EventFormPage(event: item)),
    );
    if (result == true && mounted) {
      _loadData();
    }
  }

  /// Cancela o restaura lógicamente un evento (acción reservada al SuperAdmin).
  Future<void> _toggleDeleteStatus(Map<String, dynamic> item) async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final bool isDeleted = item['isDeleted'] == true;
    final int id = item['id'] as int;

    final bool confirm =
        await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            backgroundColor: colors.cardBackground,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colors.cardBorder),
            ),
            title: Text(
              isDeleted ? '¿Restaurar Evento?' : '¿Cancelar Evento?',
              style: TextStyle(color: colors.text),
            ),
            content: Text(
              isDeleted
                  ? 'El evento volverá a estar activo en la cartelera.'
                  : 'Se marcará como cancelado en el calendario.',
              style: TextStyle(color: colors.text.withValues(alpha: 0.8)),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text('Volver', style: TextStyle(color: colors.text)),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(c, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.buttonBackground,
                ),
                child: Text(
                  isDeleted ? 'Restaurar' : 'Cancelar Evento',
                  style: TextStyle(color: colors.buttonText),
                ),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirm || !mounted) return;

    setState(() => _isLoading = true);
    try {
      if (isDeleted) {
        await _repository.customPost(id, 'restore');
      } else {
        await _repository.delete(id);
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.toString().replaceAll('Exception: ', ''),
              style: const TextStyle(color: Colors.white),
            ),
            backgroundColor: colors.errorColor,
          ),
        );
      }
    }
  }

  /// Traduce recurringDays (bitmask o texto de enum Flags) a iniciales legibles (L,M,X...).
  String _decodeRecurringDays(dynamic raw) {
    int bitmask = 0;
    if (raw is int) {
      bitmask = raw;
    } else if (raw is num) {
      bitmask = raw.toInt();
    } else if (raw != null) {
      bitmask = int.tryParse(raw.toString()) ?? 0;
    }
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

  /// Construye la etiqueta compacta de recurrencia del evento.
  String _getRecurrenceText(Map<String, dynamic> item) {
    final type = (item['recurrenceType'] ?? 'NONE').toString().toUpperCase();
    if (type == 'NONE') return '';
    final int interval = (item['recurrenceInterval'] as int?) ?? 1;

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

  /// Construye un chip compacto para modalidad o recurrencia en la tarjeta.
  Widget _buildUnifiedBadge(String text, IconData icon, AppThemeColors colors) {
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

  /// Construye la cartelera de eventos con búsqueda, ordenamiento, ayuda "?" y permisos por rol.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final isAdmin = SystemRoles.isAdminOrSuper(UserSession().role);
    final isSuperAdmin = SystemRoles.isSuperAdmin(UserSession().role);

    return MasterLayout(
      title: 'Gestión de Eventos',
      mode: PageMode.list,
      enableSearch: true,
      onSearch: (q) => setState(() {
        _currentQuery = q;
        _applyFilters();
      }),
      enableSort: true,
      sortOptions: const [
        SortOption('Fecha del Evento', 'date'),
        SortOption('Nombre', 'name'),
      ],
      onSort: (val, asc) => setState(() {
        _sortBy = val;
        _ascending = asc;
        _applyFilters();
      }),
      onAdd: isAdmin ? () => _navigateToForm() : null,
      helpModuleKey: 'events_list',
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
                        const SizedBox(height: 110),
                        Center(
                          child: Text(
                            'No hay eventos registrados.',
                            style: TextStyle(color: colors.text),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _filteredItems.length,
                      itemBuilder: (context, index) {
                        final item = Map<String, dynamic>.from(
                          _filteredItems[index] as Map,
                        );
                        final dateRaw = item['date']?.toString();
                        final DateTime? dateObj = dateRaw != null
                            ? DateTime.tryParse(dateRaw)
                            : null;

                        final bool isDeleted = item['isDeleted'] == true;
                        final bool isInPerson = item['isInPerson'] == true;
                        final String recurrenceType =
                            (item['recurrenceType'] ?? 'NONE').toString();
                        final String orgName =
                            (item['organizationStructureName'] ??
                                    item['organizationStructure']?['name'] ??
                                    'Evento Global')
                                .toString();

                        final bool isPastSingleEvent =
                            !isDeleted &&
                            recurrenceType == 'NONE' &&
                            dateObj != null &&
                            dateObj.isBefore(DateTime.now());

                        String statusText;
                        Color statusColor;

                        if (isDeleted) {
                          statusText = 'CANCELADO';
                          statusColor = colors.errorColor;
                        } else if (isPastSingleEvent) {
                          statusText = 'PASADO';
                          statusColor = colors.text.withValues(alpha: 0.5);
                        } else {
                          statusText = 'ACTIVO';
                          statusColor = colors.successColor;
                        }

                        final monthShort = dateObj != null
                            ? DateFormat('MMM', 'es')
                                  .format(dateObj)
                                  .replaceAll('.', '')
                                  .toUpperCase()
                            : '-';

                        return Card(
                          elevation: 2,
                          margin: const EdgeInsets.only(bottom: 12),
                          color: colors.cardBackground,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: colors.cardBorder,
                              width: 1.5,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Column(
                                  children: [
                                    Container(
                                      width: 50,
                                      height: 50,
                                      decoration: BoxDecoration(
                                        color: colors.iconBackground,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: colors.iconBorder,
                                        ),
                                      ),
                                      child: recurrenceType != 'NONE'
                                          ? Icon(
                                              Icons.repeat,
                                              color: colors.iconColor,
                                              size: 24,
                                            )
                                          : Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Text(
                                                  dateObj != null
                                                      ? '${dateObj.day}'
                                                      : '?',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 18,
                                                    color: colors.iconColor,
                                                  ),
                                                ),
                                                Text(
                                                  monthShort,
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    color: colors.iconColor,
                                                  ),
                                                ),
                                              ],
                                            ),
                                    ),
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: statusColor.withValues(
                                          alpha: 0.1,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: statusColor.withValues(
                                            alpha: 0.3,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        statusText,
                                        style: TextStyle(
                                          fontSize: 8,
                                          fontWeight: FontWeight.bold,
                                          color: statusColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 15),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              (item['name'] ?? 'Evento')
                                                  .toString(),
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                                decoration: isDeleted
                                                    ? TextDecoration.lineThrough
                                                    : null,
                                                color:
                                                    (isDeleted ||
                                                        isPastSingleEvent)
                                                    ? colors.text.withValues(
                                                        alpha: 0.5,
                                                      )
                                                    : colors.text,
                                              ),
                                            ),
                                          ),
                                          if (isAdmin &&
                                              (!isDeleted || isSuperAdmin))
                                            SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: PopupMenuButton<String>(
                                                color: colors.cardBackground,
                                                padding: EdgeInsets.zero,
                                                icon: Icon(
                                                  Icons.more_vert,
                                                  size: 20,
                                                  color: colors.text.withValues(
                                                    alpha: 0.7,
                                                  ),
                                                ),
                                                onSelected: (val) {
                                                  if (val == 'edit') {
                                                    _navigateToForm(item);
                                                  }
                                                  if (val == 'toggle') {
                                                    _toggleDeleteStatus(item);
                                                  }
                                                },
                                                itemBuilder: (_) => [
                                                  if (!isDeleted)
                                                    PopupMenuItem(
                                                      value: 'edit',
                                                      child: Row(
                                                        children: [
                                                          Icon(
                                                            Icons.edit,
                                                            size: 16,
                                                            color: colors
                                                                .iconBackground,
                                                          ),
                                                          const SizedBox(
                                                            width: 8,
                                                          ),
                                                          Text(
                                                            'Editar',
                                                            style: TextStyle(
                                                              color:
                                                                  colors.text,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  if (isSuperAdmin)
                                                    PopupMenuItem(
                                                      value: 'toggle',
                                                      child: Row(
                                                        children: [
                                                          Icon(
                                                            isDeleted
                                                                ? Icons.restore
                                                                : Icons
                                                                      .cancel_outlined,
                                                            size: 16,
                                                            color: isDeleted
                                                                ? colors
                                                                      .successColor
                                                                : colors
                                                                      .errorColor,
                                                          ),
                                                          const SizedBox(
                                                            width: 8,
                                                          ),
                                                          Text(
                                                            isDeleted
                                                                ? 'Restaurar'
                                                                : 'Cancelar',
                                                            style: TextStyle(
                                                              color:
                                                                  colors.text,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.business,
                                            size: 12,
                                            color: colors.text.withValues(
                                              alpha: 0.5,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              orgName,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: colors.text.withValues(
                                                  alpha: 0.8,
                                                ),
                                                fontWeight: FontWeight.w500,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          _buildUnifiedBadge(
                                            isInPerson
                                                ? 'Presencial'
                                                : 'Virtual',
                                            isInPerson
                                                ? Icons.location_on
                                                : Icons.videocam,
                                            colors,
                                          ),
                                          if (recurrenceType != 'NONE')
                                            _buildUnifiedBadge(
                                              _getRecurrenceText(item),
                                              Icons.repeat,
                                              colors,
                                            ),
                                        ],
                                      ),
                                      if (item['description'] != null &&
                                          item['description']
                                              .toString()
                                              .trim()
                                              .isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          item['description'].toString(),
                                          style: TextStyle(
                                            color: colors.text.withValues(
                                              alpha: 0.6,
                                            ),
                                            fontSize: 12,
                                            fontStyle: FontStyle.italic,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}
