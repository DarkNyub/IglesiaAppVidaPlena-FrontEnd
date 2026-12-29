import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/app_theme_colors.dart';
import 'core/connection_manager.dart';
import 'core/system_role_manager.dart';
import 'core/ui_provider.dart';
import 'core/user_session.dart';
import 'data/services/auth_service.dart';
import 'presentation/pages/RegistryEvents/registry_event_pending_list_page.dart';
import 'presentation/pages/admin/admin_dashboard_page.dart';
import 'presentation/pages/change_password_page.dart';
import 'presentation/pages/login_page.dart';

/// Punto de entrada principal de la aplicación móvil Vida Plena.
/// Inicializa formato de fechas en español, lee el nombre de instancia (Marca Blanca) y monta UiProvider.
void main() async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('es', null);

    final prefs = await SharedPreferences.getInstance();
    final appTitle = prefs.getString('APP_NAME') ?? 'Vida Plena';

    runApp(
      MultiProvider(
        providers: [ChangeNotifierProvider(create: (_) => UiProvider())],
        child: IglesiaApp(appTitle: appTitle),
      ),
    );
  } catch (e) {
    if (kDebugMode) {
      debugPrint('Error fatal en main: $e');
    }
  }
}

/// Widget raíz que construye el tema dinámico (claro, oscuro o personalizado) y la escala de texto del usuario.
class IglesiaApp extends StatelessWidget {
  final String appTitle;

  /// Inicializa la aplicación raíz con el título resuelto desde configuración global.
  const IglesiaApp({super.key, required this.appTitle});

  /// Traduce el modo guardado en UiProvider al enum ThemeMode nativo de MaterialApp.
  ThemeMode _getMaterialThemeMode(String mode) {
    if (mode == 'dark') return ThemeMode.dark;
    if (mode == 'light' || mode == 'custom') return ThemeMode.light;
    return ThemeMode.system;
  }

  /// Construye el ThemeData completo aplicando paleta personalizada, densidad visual y extensión AppThemeColors.
  ThemeData _buildDynamicTheme(UiProvider uiProvider, bool isSystemDark) {
    String themeMode = uiProvider.themeMode;
    if (themeMode == 'system') {
      themeMode = isSystemDark ? 'dark' : 'light';
    }

    final customColors = uiProvider.customColors;
    AppThemeColors appColors;
    if (themeMode == 'custom' && customColors != null) {
      appColors = AppThemeColors.custom(customColors);
    } else if (themeMode == 'dark') {
      appColors = AppThemeColors.dark();
    } else {
      appColors = AppThemeColors.light();
    }

    return ThemeData(
      useMaterial3: true,
      visualDensity: uiProvider.visualDensity,
      brightness: appColors.brightness,
      scaffoldBackgroundColor: appColors.background,
      extensions: [appColors],
      colorScheme: ColorScheme.fromSeed(
        seedColor: appColors.iconBackground,
        primary: appColors.iconBackground,
        secondary: appColors.buttonBackground,
        surface: appColors.background,
        onSurface: appColors.text,
        brightness: appColors.brightness,
      ),
      textTheme: TextTheme(
        bodyLarge: TextStyle(color: appColors.text),
        bodyMedium: TextStyle(color: appColors.text),
        bodySmall: TextStyle(color: appColors.text),
        titleLarge: TextStyle(
          color: appColors.text,
          fontWeight: FontWeight.bold,
        ),
        titleMedium: TextStyle(
          color: appColors.text,
          fontWeight: FontWeight.bold,
        ),
        titleSmall: TextStyle(
          color: appColors.text,
          fontWeight: FontWeight.bold,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: appColors.cardBackground,
        foregroundColor: appColors.text,
        centerTitle: true,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: appColors.inputBackground,
        labelStyle: TextStyle(color: appColors.text.withValues(alpha: 0.7)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: appColors.inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: appColors.iconBackground, width: 2),
        ),
      ),
      cardTheme: CardThemeData(
        color: appColors.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: appColors.cardBorder, width: 1.5),
        ),
        elevation: 2,
      ),
    );
  }

  /// Monta MaterialApp conectado a UiProvider, escalado de texto y SessionGuard como pantalla inicial.
  @override
  Widget build(BuildContext context) {
    return Consumer<UiProvider>(
      builder: (context, uiProvider, child) {
        return MaterialApp(
          navigatorKey: ConnectionManager().navigatorKey,
          title: appTitle,
          debugShowCheckedModeBanner: false,
          themeMode: _getMaterialThemeMode(uiProvider.themeMode),
          theme: _buildDynamicTheme(uiProvider, false),
          darkTheme: _buildDynamicTheme(uiProvider, true),
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(uiProvider.textScaleFactor),
              ),
              child: child!,
            );
          },
          home: const SessionGuard(),
        );
      },
    );
  }
}

/// Pantalla guardiana que valida vigencia real del JWT al arrancar y enruta según rol o cambio obligatorio de clave.
class SessionGuard extends StatefulWidget {
  const SessionGuard({super.key});

  @override
  State<SessionGuard> createState() => _SessionGuardState();
}

class _SessionGuardState extends State<SessionGuard> {
  final AuthService _authService = AuthService();
  bool _isLoading = true;
  bool _isLogged = false;

  /// Dispara la verificación de autologin al iniciar el árbol de widgets.
  @override
  void initState() {
    super.initState();
    _checkAutoLogin();
  }

  /// Intenta recuperar la sesión persistida validando expiración real del JWT y sincronizando preferencias UI.
  Future<void> _checkAutoLogin() async {
    final success = await _authService.tryAutoLogin();
    if (success && mounted) {
      Provider.of<UiProvider>(
        context,
        listen: false,
      ).loadFromUserSession(UserSession().currentUser?.extraData);
    }
    if (mounted) {
      setState(() {
        _isLogged = success;
        _isLoading = false;
      });
    }
  }

  /// Enruta al cambio obligatorio de contraseña, Dashboard administrativo, Inicio de Líder o Login.
  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        body: Center(
          child: CircularProgressIndicator(
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      );
    }

    final currentUser = UserSession().currentUser;
    if (_isLogged && currentUser != null) {
      if (currentUser.mustChangePassword) {
        return const ChangePasswordPage(forceChange: true);
      }

      if (SystemRoles.isAdminOrSuper(currentUser.systemRole)) {
        return const AdminDashboardPage();
      }
      return const RegistryEventPendingListPage();
    }

    return const LoginPage();
  }
}
