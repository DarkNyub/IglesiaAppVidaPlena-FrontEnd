import 'package:flutter/material.dart';
import '../../../core/app_theme_colors.dart';
import '../../../core/constants/api_constants.dart';
import '../../widgets/master_layout.dart';
import '../RegistryEvents/missing_reports_page.dart';
import '../RegistryEvents/registry_event_list_page.dart';
import 'ChurchFunctionRoles/church_role_list_page.dart';
import 'Events/event_list_page.dart';
import 'Members/member_list_page.dart';
import 'ModuleHelps/module_help_list_page.dart';
import 'OrganizationStructures/organization_structure_list_page.dart';
import 'RecordTypes/record_type_list_page.dart';
import 'Reports/report_list_page.dart';
import 'Users/user_list_page.dart';
import 'simplesPages/simple_catalog_page.dart';
import 'simplesPages/system_role_list_page.dart';

/// Panel central de administración para SuperAdmin y Admin con accesos agrupados por dominio funcional.
/// Conecta la gestión de usuarios, directorio, eventos, formularios, guías de ayuda (?) y reportes.
class AdminDashboardPage extends StatelessWidget {
  const AdminDashboardPage({super.key});

  /// Navega al catálogo simple reutilizable para administrar Tipos de Organización.
  void _navToCatalog(
    BuildContext context,
    String title,
    String endpoint,
    String label,
  ) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SimpleCatalogPage(
          title: title,
          apiEndpoint: endpoint,
          itemLabel: label,
        ),
      ),
    );
  }

  /// Construye el menú administrativo organizado por secciones con botón de ayuda contextual "?".
  @override
  Widget build(BuildContext context) {
    return MasterLayout(
      title: 'Panel de Administración',
      helpModuleKey: 'admin_dashboard',
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const _SectionHeader(title: 'Seguridad y Accesos'),
          _DashboardListTile(
            title: 'Gestionar Usuarios',
            subtitle: 'Cuentas, filtros, suspensiones y contraseñas',
            icon: Icons.manage_accounts_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const UserListPage()),
            ),
          ),
          const SizedBox(height: 15),
          const _SectionHeader(title: 'Gestión Principal'),
          _DashboardListTile(
            title: 'Directorio de Miembros',
            subtitle:
                'Base de datos, filtros, carga masiva y exportación .xlsx',
            icon: Icons.people_alt_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MemberListPage()),
            ),
          ),
          _DashboardListTile(
            title: 'Gestionar Eventos',
            subtitle: 'Calendario, recurrencia y formularios asociados',
            icon: Icons.calendar_month_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const EventListPage()),
            ),
          ),
          _DashboardListTile(
            title: 'Diseñador de Formularios',
            subtitle: 'Estructura de campos enteros, fórmulas y targeting',
            icon: Icons.assignment_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const RecordTypeListPage()),
            ),
          ),
          const SizedBox(height: 15),
          const _SectionHeader(title: 'Estructura Organizacional'),
          _DashboardListTile(
            title: 'Estructuras (Sedes/Redes/Ministerios)',
            subtitle: 'Árbol jerárquico y clonado limpio de sedes',
            icon: Icons.account_tree_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const OrganizationStructureListPage(),
              ),
            ),
          ),
          _DashboardListTile(
            title: 'Cargos Eclesiásticos',
            subtitle: 'Cargos pastorales y niveles de autoridad (0-100)',
            icon: Icons.workspace_premium_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ChurchRoleListPage()),
            ),
          ),
          const SizedBox(height: 15),
          const _SectionHeader(title: 'Catálogos y Soporte'),
          _DashboardListTile(
            title: 'Tipos de Organización',
            subtitle: 'Clasificación (Iglesia, Bloque, Red, Grupo...)',
            icon: Icons.category_outlined,
            onTap: () => _navToCatalog(
              context,
              'Tipos de Organización',
              ApiConstants.organizationTypes,
              'Tipo',
            ),
          ),
          _DashboardListTile(
            title: 'Roles de Sistema',
            subtitle:
                'Catálogo oficial de solo lectura (SuperAdmin, Admin, Lider)',
            icon: Icons.admin_panel_settings_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SystemRoleListPage()),
            ),
          ),
          _DashboardListTile(
            title: 'Guías de Ayuda (?)',
            subtitle: 'Pasos rápidos, FAQ y videos cortos por pantalla',
            icon: Icons.help_outline,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ModuleHelpListPage()),
            ),
          ),
          const SizedBox(height: 15),
          const _SectionHeader(title: 'Inteligencia y Bitácora'),
          _DashboardListTile(
            title: 'Bitácora de Formularios',
            subtitle: 'Historial semanal, PDF individual y consolidado semanal',
            icon: Icons.history_edu_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const RegistryEventListPage()),
            ),
          ),
          _DashboardListTile(
            title: 'Faltantes por Reportar',
            subtitle: 'Seguimiento semanal de líderes y grupos pendientes',
            icon: Icons.pending_actions_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MissingReportsPage()),
            ),
          ),
          _DashboardListTile(
            title: 'Constructor de Reportes',
            subtitle: 'Matrices semanales .xlsx y gráficas de tendencias',
            icon: Icons.bar_chart,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ReportListPage()),
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}

/// Encabezado tipográfico de sección en el Panel de Administración.
class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, left: 5, top: 10),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: colors.text.withValues(alpha: 0.6),
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

/// Tarjeta navegable uniforme para cada módulo del Panel de Administración.
class _DashboardListTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const _DashboardListTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          decoration: BoxDecoration(
            color: colors.cardBackground,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.cardBorder, width: 1.5),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.iconBackground,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.iconBorder),
                ),
                child: Icon(icon, color: colors.iconColor, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colors.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.text.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: colors.text.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
