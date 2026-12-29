import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../core/constants/api_constants.dart';
import '../../core/system_role_manager.dart';
import '../../core/user_session.dart';
import '../models/user.dart';
import 'api_service.dart';

/// Servicio de autenticación, persistencia segura de sesión, validación de expiración JWT y cambio de contraseña.
/// Evita sesiones caducadas al decodificar el claim exp real del token en tryAutoLogin.
class AuthService {
  final ApiService _api = ApiService();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  /// Autentica al usuario contra la API, persiste la sesión segura y actualiza UserSession en memoria.
  Future<User> login(String username, String password) async {
    try {
      final response = await _api.post(ApiConstants.login, {
        'username': username.trim(),
        'password': password,
      });

      final user = User.fromJson(Map<String, dynamic>.from(response));
      await _persistUser(user);
      UserSession().setSession(user);
      return user;
    } catch (e) {
      throw Exception(e.toString().replaceAll('Exception: ', '').trim());
    }
  }

  /// Cambia la contraseña del usuario autenticado y desactiva la bandera mustChangePassword en disco y memoria.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      await _api.post(ApiConstants.changePassword, {
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      });

      await _storage.write(key: 'mustChangePassword', value: 'false');
      final current = UserSession().currentUser;
      if (current != null) {
        UserSession().setSession(current.copyWith(mustChangePassword: false));
      }
    } catch (e) {
      throw Exception(e.toString().replaceAll('Exception: ', '').trim());
    }
  }

  /// Cierra la sesión limpiando tanto la memoria activa como las credenciales guardadas en almacenamiento seguro.
  Future<void> logout() async {
    UserSession().clearSession();
    await _storage.deleteAll();
  }

  /// Recupera la sesión guardada verificando que el token JWT no haya expirado según su claim exp real.
  Future<bool> tryAutoLogin() async {
    final token = await _storage.read(key: 'jwt_token');
    if (token == null || token.trim().isEmpty) return false;

    final storedExpiresRaw = await _storage.read(key: 'expiresAt');
    final realExpiresAt =
        parseJwtExpiration(token) ??
        (storedExpiresRaw != null ? DateTime.tryParse(storedExpiresRaw) : null);

    if (realExpiresAt == null ||
        !realExpiresAt.isAfter(DateTime.now().toUtc())) {
      await logout();
      return false;
    }

    final role = await _storage.read(key: 'systemRole');
    final username = await _storage.read(key: 'username');
    final userIdRaw = await _storage.read(key: 'userId');
    final memberIdRaw = await _storage.read(key: 'memberId');
    final firstName =
        await _storage.read(key: 'firstName') ??
        await _storage.read(key: 'FirstName') ??
        '';
    final lastName =
        await _storage.read(key: 'lastName') ??
        await _storage.read(key: 'LastName') ??
        '';
    final rawPhoto = await _storage.read(key: 'photoUrl');
    final cleanPhoto =
        (rawPhoto == null ||
            rawPhoto.trim().isEmpty ||
            rawPhoto.startsWith('..'))
        ? null
        : rawPhoto.trim();

    final userId = int.tryParse(userIdRaw ?? '');
    final memberId = int.tryParse(memberIdRaw ?? '');
    if (role == null ||
        username == null ||
        userId == null ||
        memberId == null) {
      await logout();
      return false;
    }

    Map<String, dynamic>? extraData;
    final extraRaw = await _storage.read(key: 'extraData');
    if (extraRaw != null && extraRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(extraRaw);
        if (decoded is Map) extraData = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }

    final mustChangePassword =
        (await _storage.read(key: 'mustChangePassword')) == 'true';
    final maxAuthorityLevel =
        int.tryParse(await _storage.read(key: 'maxAuthorityLevel') ?? '') ?? 0;
    final minAuthorityLevelReports =
        int.tryParse(
          await _storage.read(key: 'minAuthorityLevelReports') ?? '',
        ) ??
        80;
    final storedCanReports = await _storage.read(key: 'canAccessReports');
    final canAccessReports = storedCanReports != null
        ? storedCanReports == 'true'
        : (SystemRoles.isAdminOrSuper(role) ||
              maxAuthorityLevel >= minAuthorityLevelReports);

    final user = User(
      id: userId,
      memberId: memberId,
      username: username,
      systemRole: role,
      token: token,
      expiresAt: realExpiresAt,
      extraData: extraData,
      firstName: firstName,
      lastName: lastName,
      photoUrl: cleanPhoto,
      mustChangePassword: mustChangePassword,
      maxAuthorityLevel: maxAuthorityLevel,
      minAuthorityLevelReports: minAuthorityLevelReports,
      canAccessReports: canAccessReports,
    );

    UserSession().setSession(user);
    return true;
  }

  /// Decodifica el payload Base64Url de un JWT y extrae su fecha UTC exacta de expiración (claim exp).
  static DateTime? parseJwtExpiration(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final normalizedPayload = base64Url.normalize(parts[1]);
      final payloadJson = utf8.decode(base64Url.decode(normalizedPayload));
      final payloadMap = jsonDecode(payloadJson);
      if (payloadMap is! Map || payloadMap['exp'] == null) return null;

      final expSeconds = payloadMap['exp'] is num
          ? (payloadMap['exp'] as num).toInt()
          : int.tryParse(payloadMap['exp'].toString());
      if (expSeconds == null) return null;

      return DateTime.fromMillisecondsSinceEpoch(
        expSeconds * 1000,
        isUtc: true,
      );
    } catch (_) {
      return null;
    }
  }

  /// Guarda los metadatos de sesión y preferencias de forma cifrada en FlutterSecureStorage.
  Future<void> _persistUser(User user) async {
    await _storage.write(key: 'jwt_token', value: user.token);
    await _storage.write(
      key: 'expiresAt',
      value: user.expiresAt.toUtc().toIso8601String(),
    );
    await _storage.write(key: 'memberId', value: user.memberId.toString());
    await _storage.write(key: 'systemRole', value: user.systemRole);
    await _storage.write(key: 'username', value: user.username);
    await _storage.write(key: 'userId', value: user.id.toString());
    await _storage.write(key: 'firstName', value: user.firstName);
    await _storage.write(key: 'lastName', value: user.lastName);
    await _storage.write(
      key: 'mustChangePassword',
      value: user.mustChangePassword.toString(),
    );
    await _storage.write(
      key: 'maxAuthorityLevel',
      value: user.maxAuthorityLevel.toString(),
    );
    await _storage.write(
      key: 'minAuthorityLevelReports',
      value: user.minAuthorityLevelReports.toString(),
    );
    await _storage.write(
      key: 'canAccessReports',
      value: user.canAccessReports.toString(),
    );

    if (user.photoUrl != null && user.photoUrl!.isNotEmpty) {
      await _storage.write(key: 'photoUrl', value: user.photoUrl);
    } else {
      await _storage.delete(key: 'photoUrl');
    }

    if (user.extraData != null) {
      await _storage.write(key: 'extraData', value: jsonEncode(user.extraData));
    } else {
      await _storage.delete(key: 'extraData');
    }
  }
}
