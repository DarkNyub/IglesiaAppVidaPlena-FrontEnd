import 'dart:async';
import 'package:flutter/material.dart';
import '../data/services/auth_service.dart';
import '../presentation/pages/login_page.dart';

/// Singleton encargado de interceptar desconexiones de red y ejecutar un cierre seguro de sesión.
/// Expone un navigatorKey global para mostrar diálogos bloqueantes desde la capa de servicios HTTP.
class ConnectionManager {
  static final ConnectionManager _instance = ConnectionManager._internal();

  /// Retorna la instancia única compartida de ConnectionManager.
  factory ConnectionManager() => _instance;

  ConnectionManager._internal();

  /// Clave global de navegación utilizada por MaterialApp para alertas y cierres forzados.
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  bool _isShowingDialog = false;

  /// Muestra un diálogo de cuenta regresiva ante pérdida de conectividad sin duplicar modales activos.
  void handleConnectionError() {
    if (_isShowingDialog) return;
    final context = navigatorKey.currentContext;
    if (context == null) return;

    _isShowingDialog = true;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _CountdownDialog(
        onTimeout: () async {
          _isShowingDialog = false;
          if (Navigator.of(ctx).canPop()) {
            Navigator.of(ctx).pop();
          }

          final auth = AuthService();
          await auth.logout();

          navigatorKey.currentState?.pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const LoginPage()),
            (route) => false,
          );
        },
      ),
    );
  }
}

/// Diálogo modal no descartable que cuenta 10 segundos antes de cerrar la sesión por falta de red.
class _CountdownDialog extends StatefulWidget {
  final VoidCallback onTimeout;

  /// Inicializa el modal recibiendo el callback que ejecuta el cierre seguro de sesión.
  const _CountdownDialog({required this.onTimeout});

  @override
  State<_CountdownDialog> createState() => _CountdownDialogState();
}

class _CountdownDialogState extends State<_CountdownDialog> {
  int _seconds = 10;
  Timer? _timer;

  /// Inicia el contador regresivo apenas se construye el diálogo.
  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  /// Decrementa el contador cada segundo y dispara onTimeout al llegar a cero.
  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_seconds > 1) {
        setState(() => _seconds--);
      } else {
        timer.cancel();
        widget.onTimeout();
      }
    });
  }

  /// Cancela el temporizador al cerrar o desmontar el modal.
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Construye el AlertDialog protegido con PopScope contra el botón físico atrás de Android.
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.wifi_off, color: Colors.red),
            SizedBox(width: 10),
            Expanded(child: Text('Conexión Perdida')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'No se puede conectar con el servidor.\nPor seguridad, se cerrará la sesión en:',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Text(
              '$_seconds',
              style: const TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.bold,
                color: Colors.red,
              ),
            ),
            const Text('segundos', style: TextStyle(color: Colors.grey)),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              _timer?.cancel();
              widget.onTimeout();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text(
              'Salir Ahora',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
