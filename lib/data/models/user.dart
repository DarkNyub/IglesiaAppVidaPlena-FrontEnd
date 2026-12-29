import 'dart:convert';
import '../../core/system_role_manager.dart';

/// Modelo de usuario autenticado en sesión con token JWT, preferencias visuales y nivel jerárquico.
/// Concentra la información devuelta por POST /api/auth/login para controlar navegación y acceso a reportes.
class User {
  final int id;
  final int memberId;
  final String username;
  final String systemRole;
  final String token;
  final DateTime expiresAt;
  Map<String, dynamic>? extraData;
  final String firstName;
  final String lastName;
  final String? photoUrl;
  final bool mustChangePassword;
  final int maxAuthorityLevel;
  final int minAuthorityLevelReports;
  final bool canAccessReports;

  /// Retorna el nombre completo limpio del usuario autenticado para encabezados y menús.
  String get fullName => '$firstName $lastName'.trim();

  /// Inicializa una instancia completa de usuario autenticado.
  User({
    required this.id,
    required this.memberId,
    required this.username,
    required this.systemRole,
    required this.token,
    required this.expiresAt,
    this.extraData,
    required this.firstName,
    required this.lastName,
    this.photoUrl,
    this.mustChangePassword = false,
    this.maxAuthorityLevel = 0,
    this.minAuthorityLevelReports = 80,
    this.canAccessReports = false,
  });

  /// Construye un User desde la respuesta JSON del backend soportando camelCase y PascalCase heredado.
  factory User.fromJson(Map<String, dynamic> json) {
    final role = (json['systemRole'] ?? 'Lider').toString();
    final rawPhoto = json['photoUrl']?.toString().trim();
    final cleanPhoto =
        (rawPhoto == null || rawPhoto.isEmpty || rawPhoto.startsWith('..'))
        ? null
        : rawPhoto;

    Map<String, dynamic>? parsedExtra;
    final rawExtra = json['extraData'];
    if (rawExtra is Map) {
      parsedExtra = Map<String, dynamic>.from(rawExtra);
    } else if (rawExtra is String && rawExtra.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawExtra);
        if (decoded is Map) {
          parsedExtra = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    final maxAuth = _parseInt(json['maxAuthorityLevel'], 0);
    final minReports = _parseInt(json['minAuthorityLevelReports'], 80);
    final canReports = json['canAccessReports'] is bool
        ? json['canAccessReports'] as bool
        : (SystemRoles.isAdminOrSuper(role) || maxAuth >= minReports);

    return User(
      id: _parseInt(json['userId'] ?? json['id'], 0),
      memberId: _parseInt(json['memberId'], 0),
      username: (json['username'] ?? '').toString(),
      systemRole: role,
      token: (json['token'] ?? '').toString(),
      expiresAt: json['expiresAt'] != null
          ? (DateTime.tryParse(json['expiresAt'].toString()) ??
                DateTime.now().add(const Duration(hours: 12)))
          : DateTime.now().add(const Duration(hours: 12)),
      extraData: parsedExtra,
      firstName: (json['firstName'] ?? json['FirstName'] ?? '').toString(),
      lastName: (json['lastName'] ?? json['LastName'] ?? '').toString(),
      photoUrl: cleanPhoto,
      mustChangePassword: json['mustChangePassword'] == true,
      maxAuthorityLevel: maxAuth,
      minAuthorityLevelReports: minReports,
      canAccessReports: canReports,
    );
  }

  /// Crea una copia inmutable actualizando campos puntuales de la sesión (ej. al completar cambio de clave).
  User copyWith({
    Map<String, dynamic>? extraData,
    String? photoUrl,
    bool? mustChangePassword,
    bool? canAccessReports,
  }) {
    return User(
      id: id,
      memberId: memberId,
      username: username,
      systemRole: systemRole,
      token: token,
      expiresAt: expiresAt,
      extraData: extraData ?? this.extraData,
      firstName: firstName,
      lastName: lastName,
      photoUrl: photoUrl ?? this.photoUrl,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      maxAuthorityLevel: maxAuthorityLevel,
      minAuthorityLevelReports: minAuthorityLevelReports,
      canAccessReports: canAccessReports ?? this.canAccessReports,
    );
  }

  /// Serializa la sesión actual a un mapa JSON estándar para persistencia o diagnóstico.
  Map<String, dynamic> toJson() {
    return {
      'userId': id,
      'memberId': memberId,
      'username': username,
      'systemRole': systemRole,
      'token': token,
      'expiresAt': expiresAt.toIso8601String(),
      'extraData': extraData,
      'firstName': firstName,
      'lastName': lastName,
      'photoUrl': photoUrl,
      'mustChangePassword': mustChangePassword,
      'maxAuthorityLevel': maxAuthorityLevel,
      'minAuthorityLevelReports': minAuthorityLevelReports,
      'canAccessReports': canAccessReports,
    };
  }

  /// Convierte de forma segura valores dinámicos numéricos o de texto a entero con respaldo por defecto.
  static int _parseInt(dynamic value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }
}
