import 'package:flutter/material.dart';
import 'user_session.dart';

/// Catálogo oficial de roles técnicos del sistema y utilidades de normalización.
/// Mantiene únicamente los 3 roles aprobados (SuperAdmin, Admin y Lider) eliminando roles obsoletos.
class SystemRoles {
  static const String superAdmin = 'superadmin';
  static const String admin = 'admin';
  static const String lider = 'lider';

  /// Normaliza el nombre del rol eliminando espacios, mayúsculas y tildes para comparaciones seguras.
  static String normalize(String? rawRole) {
    if (rawRole == null || rawRole.trim().isEmpty) return '';
    return rawRole
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll(RegExp(r'[áàäâ]'), 'a')
        .replaceAll(RegExp(r'[éèëê]'), 'e')
        .replaceAll(RegExp(r'[íìïî]'), 'i')
        .replaceAll(RegExp(r'[óòöô]'), 'o')
        .replaceAll(RegExp(r'[úùüû]'), 'u');
  }

  /// Indica si el rol recibido corresponde exactamente a SuperAdmin.
  static bool isSuperAdmin(String? rawRole) => normalize(rawRole) == superAdmin;

  /// Indica si el rol recibido corresponde a SuperAdmin o Admin con permisos de gestión global.
  static bool isAdminOrSuper(String? rawRole) {
    final normalized = normalize(rawRole);
    return normalized == superAdmin || normalized == admin;
  }
}

/// Widget guardián que muestra, deshabilita u oculta elementos de interfaz según el rol activo en sesión.
/// Soporta además condiciones adicionales (como canAccessReports por AuthorityLevel) sin hardcodear cargos.
class SystemRoleManager extends StatelessWidget {
  final List<String> allowedRoles;
  final Widget child;
  final Widget? fallback;
  final bool absorbPointer;
  final bool extraCondition;

  /// Inicializa el gestor de acceso con los roles permitidos y una condición adicional opcional.
  const SystemRoleManager({
    super.key,
    required this.allowedRoles,
    required this.child,
    this.fallback,
    this.absorbPointer = false,
    this.extraCondition = false,
  });

  /// Evalúa la sesión actual contra los roles autorizados o la condición extra antes de pintar el hijo.
  @override
  Widget build(BuildContext context) {
    final rawUserRole = UserSession().role;
    if (rawUserRole == null) return _handleDenied();

    if (extraCondition) return child;

    final normalizedUserRole = SystemRoles.normalize(rawUserRole);
    final hasAccess = allowedRoles.any(
      (role) => SystemRoles.normalize(role) == normalizedUserRole,
    );

    return hasAccess ? child : _handleDenied();
  }

  /// Retorna el widget bloqueado visualmente o el fallback vacío cuando el usuario no tiene acceso.
  Widget _handleDenied() {
    if (absorbPointer) {
      return AbsorbPointer(child: Opacity(opacity: 0.5, child: child));
    }
    return fallback ?? const SizedBox.shrink();
  }
}
