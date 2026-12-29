import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/app_theme_colors.dart';
import '../../core/constants/api_constants.dart';
import '../../core/system_role_manager.dart';
import '../../core/ui_provider.dart';
import '../../data/services/api_service.dart';
import '../../data/services/auth_service.dart';
import '../widgets/ui_components/app_network_image.dart';
import 'RegistryEvents/registry_event_pending_list_page.dart';
import 'admin/admin_dashboard_page.dart';
import 'change_password_page.dart';

/// Pantalla de inicio de sesión con carga híbrida de Marca Blanca (logo y nombre desde SystemSettings).
/// Soporta redirección obligatoria a ChangePasswordPage y carga inmediata de preferencias visuales personales.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final AuthService _auth = AuthService();
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();

  bool _loading = false;
  bool _obscurePassword = true;
  String? _errorMessage;
  String? _logoUrl;
  String _appName = 'Vida Plena Internacional';

  /// Sincroniza la configuración pública de Marca Blanca (logo y nombre) en modo híbrido al abrir el Login.
  @override
  void initState() {
    super.initState();
    _syncGlobalSettings();
  }

  /// Libera los controladores de usuario y contraseña al cerrar la pantalla de login.
  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  /// Carga los valores cacheados en 0 ms y actualiza en segundo plano desde GET /api/settings/public.
  Future<void> _syncGlobalSettings() async {
    final prefs = await SharedPreferences.getInstance();

    if (mounted) {
      setState(() {
        _logoUrl = prefs.getString('sys_login_logo');
        _appName = prefs.getString('APP_NAME') ?? _appName;
      });
    }

    try {
      final api = ApiService();
      final response = await api.get(ApiConstants.settingsPublic);

      if (response is List) {
        String? updatedLogo = _logoUrl;
        String updatedName = _appName;

        for (final setting in response) {
          if (setting is Map) {
            final key = setting['key']?.toString();
            final value = setting['value']?.toString();
            if (key == null || value == null) continue;

            await prefs.setString(key, value);
            if (key == 'sys_login_logo') updatedLogo = value;
            if (key == 'APP_NAME' && value.trim().isNotEmpty) {
              updatedName = value.trim();
            }
          }
        }

        if (mounted && (updatedLogo != _logoUrl || updatedName != _appName)) {
          setState(() {
            _logoUrl = updatedLogo;
            _appName = updatedName;
          });
        }
      }
    } catch (e) {
      debugPrint('Sincronización pública de settings omitida: $e');
    }
  }

  /// Ejecuta la autenticación, sincroniza el tema personal del usuario y navega según rol o cambio obligatorio de clave.
  Future<void> _login() async {
    if (_userCtrl.text.trim().isEmpty || _passCtrl.text.isEmpty) {
      setState(() => _errorMessage = 'Por favor ingresa usuario y contraseña.');
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final user = await _auth.login(_userCtrl.text.trim(), _passCtrl.text);
      if (!mounted) return;

      Provider.of<UiProvider>(
        context,
        listen: false,
      ).loadFromUserSession(user.extraData);

      final Widget destination;
      if (user.mustChangePassword) {
        destination = const ChangePasswordPage(forceChange: true);
      } else if (SystemRoles.isAdminOrSuper(user.systemRole)) {
        destination = const AdminDashboardPage();
      } else {
        destination = const RegistryEventPendingListPage();
      }

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => destination),
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Construye la interfaz de autenticación con logo cacheado desde R2 y título parametrizado en BD.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppNetworkImage(
                  imageUrl: _logoUrl,
                  height: 120,
                  fit: BoxFit.contain,
                  fallback: Image.asset(
                    'assets/icons/logoLogin.png',
                    height: 120,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  _appName,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: colors.text,
                  ),
                ),
                const SizedBox(height: 40),
                TextField(
                  controller: _userCtrl,
                  textInputAction: TextInputAction.next,
                  style: TextStyle(color: colors.text),
                  cursorColor: colors.text,
                  decoration: InputDecoration(
                    labelText: 'Usuario',
                    labelStyle: TextStyle(color: colors.text),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: colors.iconBackground,
                          border: Border.all(
                            color: colors.iconBorder,
                            width: 1.5,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.person_outline,
                          color: colors.iconColor,
                          size: 20,
                        ),
                      ),
                    ),
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(
                        color: colors.text.withValues(alpha: 0.5),
                      ),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: colors.text),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _passCtrl,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    if (!_loading) _login();
                  },
                  style: TextStyle(color: colors.text),
                  cursorColor: colors.text,
                  decoration: InputDecoration(
                    labelText: 'Contraseña',
                    labelStyle: TextStyle(color: colors.text),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: colors.iconBackground,
                          border: Border.all(
                            color: colors.iconBorder,
                            width: 1.5,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.lock_outline,
                          color: colors.iconColor,
                          size: 20,
                        ),
                      ),
                    ),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility
                            : Icons.visibility_off,
                        color: colors.text.withValues(alpha: 0.6),
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(
                        color: colors.text.withValues(alpha: 0.5),
                      ),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: colors.text),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                if (_errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(
                        color: colors.errorColor,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _loading ? null : _login,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.buttonBackground,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: colors.cardBorder, width: 1.5),
                      ),
                    ),
                    child: _loading
                        ? SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              color: colors.buttonText,
                              strokeWidth: 2,
                            ),
                          )
                        : Text(
                            'INGRESAR',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: colors.buttonText,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
