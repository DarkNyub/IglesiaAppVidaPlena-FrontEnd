import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../data/models/user.dart';
import '../presentation/pages/login_page.dart';
import 'connection_manager.dart';

/// Singleton en memoria que mantiene el estado de la sesión autenticada del usuario actual.
/// Centraliza el cierre forzado ante tokens expirados (401) sin depender de un BuildContext local.
class UserSession {
  static final UserSession _instance = UserSession._internal();

  /// Retorna la instancia única compartida de sesión en toda la aplicación.
  factory UserSession() => _instance;

  UserSession._internal();

  User? _currentUser;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  User? get currentUser => _currentUser;
  String? get role => _currentUser?.systemRole;
  bool get isLogged => _currentUser != null;

  /// Registra el usuario autenticado en memoria al completar login o autologin válido.
  void setSession(User user) {
    _currentUser = user;
    if (kDebugMode) {
      debugPrint('Sesión activa: ${user.username} (Rol: ${user.systemRole})');
    }
  }

  /// Limpia únicamente el estado de sesión en memoria.
  void clearSession() {
    _currentUser = null;
    if (kDebugMode) {
      debugPrint('Sesión en memoria limpiada');
    }
  }

  /// Destruye credenciales persistidas y redirige al Login usando el NavigatorState global.
  Future<void> forceLogout() async {
    clearSession();
    await _storage.deleteAll();

    ConnectionManager().navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (route) => false,
    );
  }
}
