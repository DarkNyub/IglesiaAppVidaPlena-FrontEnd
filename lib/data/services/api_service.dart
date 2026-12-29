import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../config/environment.dart';
import '../../core/connection_manager.dart';
import '../../core/user_session.dart';

/// Excepción tipada para errores devueltos por la API HTTP (400, 401, 403, 404, 500).
/// Permite diferenciar mensajes de negocio del servidor frente a fallas reales de conectividad.
class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

/// Cliente HTTP centralizado para consumir los endpoints REST y el proxy autenticado de medios en Cloudflare R2.
/// Inyecta automáticamente el token JWT, maneja expiración real de sesión y diferencia errores de red vs. negocio.
class ApiService {
  static const Duration _requestTimeout = Duration(seconds: 30);
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  /// Retorna la URL base activa de la API (producción Azure o desarrollo según configuración).
  static String get baseUrl => Environment.baseUrl;

  /// Resuelve una ruta relativa de R2 (ej. "media/private/members/...") o URL absoluta a una URL completa descargable.
  static String? resolveMediaUrl(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return null;
    final clean = rawUrl.trim();
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return clean;
    }
    if (clean.startsWith('..') || clean.startsWith('assets/')) {
      return null;
    }
    final normalizedPath = clean.startsWith('/') ? clean.substring(1) : clean;
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return '$normalizedBase/$normalizedPath';
  }

  /// Indica si la URL de imagen apunta al proxy privado del backend que exige cabecera Authorization Bearer.
  static bool isPrivateMediaUrl(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return false;
    return rawUrl.contains('media/private/');
  }

  /// Construye las cabeceras con el token JWT actual para descargar imágenes privadas con caché en Flutter.
  static Future<Map<String, String>> getAuthHeaders() async {
    final token =
        UserSession().currentUser?.token ??
        await _storage.read(key: 'jwt_token');
    if (token == null || token.isEmpty) return {};
    return {'Authorization': 'Bearer $token'};
  }

  /// Registra trazas HTTP únicamente en modo debug sin exponer logs en builds de producción.
  void _log(String title, dynamic data) {
    if (kDebugMode) {
      debugPrint('--- $title ---');
      debugPrint(data.toString());
      debugPrint('----------------');
    }
  }

  /// Obtiene el token JWT almacenado en memoria o almacenamiento seguro del dispositivo.
  Future<String?> _getToken() async {
    return UserSession().currentUser?.token ??
        await _storage.read(key: 'jwt_token');
  }

  /// Detecta fallas reales de conectividad y dispara el gestor global de desconexión solo si hay sesión activa.
  void _handleNetworkError(Object error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException) {
      if (UserSession().isLogged) {
        ConnectionManager().handleConnectionError();
      }
      throw const ApiException(
        0,
        'No se pudo conectar con el servidor. Verifica tu conexión a internet.',
      );
    }
  }

  /// Ejecuta una petición HTTP GET autenticada contra el endpoint relativo indicado.
  Future<dynamic> get(String endpoint) async {
    final url = Uri.parse('$baseUrl/$endpoint');
    final token = await _getToken();
    _log('GET REQ', url);

    try {
      final response = await http
          .get(
            url,
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(_requestTimeout);

      _log('GET RES (${response.statusCode})', response.body);
      return _handleResponse(response, endpoint);
    } on ApiException {
      rethrow;
    } catch (e) {
      _log('GET ERR', e);
      _handleNetworkError(e);
      throw ApiException(0, 'Error inesperado al consultar datos: $e');
    }
  }

  /// Ejecuta una petición HTTP POST con payload JSON (Map o List) contra el endpoint relativo indicado.
  Future<dynamic> post(String endpoint, Object data) async {
    final url = Uri.parse('$baseUrl/$endpoint');
    final token = await _getToken();
    _log('POST REQ ($endpoint)', data);

    try {
      final response = await http
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode(data),
          )
          .timeout(_requestTimeout);

      _log('POST RES (${response.statusCode})', response.body);
      return _handleResponse(response, endpoint);
    } on ApiException {
      rethrow;
    } catch (e) {
      _log('POST ERR', e);
      _handleNetworkError(e);
      throw ApiException(0, 'Error inesperado al enviar datos: $e');
    }
  }

  /// Ejecuta una petición HTTP PUT con payload JSON (Map o List, ej. PUT /api/settings) contra el endpoint indicado.
  Future<dynamic> put(String endpoint, Object data) async {
    final url = Uri.parse('$baseUrl/$endpoint');
    final token = await _getToken();
    _log('PUT REQ ($endpoint)', data);

    try {
      final response = await http
          .put(
            url,
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode(data),
          )
          .timeout(_requestTimeout);

      _log('PUT RES (${response.statusCode})', response.body);
      return _handleResponse(response, endpoint);
    } on ApiException {
      rethrow;
    } catch (e) {
      _log('PUT ERR', e);
      _handleNetworkError(e);
      throw ApiException(0, 'Error inesperado al actualizar datos: $e');
    }
  }

  /// Ejecuta una petición HTTP DELETE autenticada contra el endpoint relativo indicado.
  Future<dynamic> delete(String endpoint) async {
    final url = Uri.parse('$baseUrl/$endpoint');
    final token = await _getToken();
    _log('DEL REQ', url);

    try {
      final response = await http
          .delete(
            url,
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(_requestTimeout);

      _log('DEL RES (${response.statusCode})', response.body);
      return _handleResponse(response, endpoint);
    } on ApiException {
      rethrow;
    } catch (e) {
      _log('DEL ERR', e);
      _handleNetworkError(e);
      throw ApiException(0, 'Error inesperado al eliminar: $e');
    }
  }

  /// Decodifica respuestas exitosas y traduce errores HTTP sin cerrar sesión en fallas de credenciales de login/clave.
  dynamic _handleResponse(http.Response response, String endpoint) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return true;
      return jsonDecode(utf8.decode(response.bodyBytes));
    }

    String msg = _extractErrorMessage(response);

    if (response.statusCode == 401) {
      final isCredentialCheck =
          endpoint.contains('auth/login') ||
          endpoint.contains('auth/change-password');

      if (!isCredentialCheck) {
        UserSession().forceLogout();
        throw const ApiException(
          401,
          'Sesión expirada. Por favor, inicie sesión nuevamente.',
        );
      }

      throw ApiException(401, msg.isNotEmpty ? msg : 'Credenciales inválidas.');
    }

    if (response.statusCode == 403) {
      throw ApiException(
        403,
        msg.isNotEmpty ? msg : 'No tienes permisos para realizar esta acción.',
      );
    }

    throw ApiException(
      response.statusCode,
      msg.isNotEmpty ? msg : 'Error ${response.statusCode}',
    );
  }

  /// Extrae un mensaje legible desde respuestas JSON estándar o ProblemDetails del backend .NET.
  String _extractErrorMessage(http.Response response) {
    if (response.body.isEmpty) return '';
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map<String, dynamic>) {
        if (body['message'] != null) return body['message'].toString();
        if (body['title'] != null) return body['title'].toString();
        if (body['errors'] is Map) {
          final errors = body['errors'] as Map;
          if (errors.isNotEmpty) {
            final firstVal = errors.values.first;
            if (firstVal is List && firstVal.isNotEmpty) {
              return firstVal.first.toString();
            }
          }
        }
      } else if (body is String) {
        return body;
      }
    } catch (_) {}
    return '';
  }
}
