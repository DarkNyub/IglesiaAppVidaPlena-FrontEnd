import 'package:flutter/material.dart';
import '../../core/app_theme_colors.dart';
import '../../core/system_role_manager.dart';
import '../../core/user_session.dart';
import '../../data/services/auth_service.dart';
import 'RegistryEvents/registry_event_pending_list_page.dart';
import 'admin/admin_dashboard_page.dart';
import 'login_page.dart';

/// Pantalla de cambio de contraseña del usuario autenticado contra POST /api/auth/change-password.
/// Soporta modo obligatorio (mustChangePassword) bloqueando el retroceso hasta definir una clave segura.
class ChangePasswordPage extends StatefulWidget {
  final bool forceChange;

  /// Inicializa la pantalla indicando si el cambio de contraseña es obligatorio al iniciar sesión.
  const ChangePasswordPage({super.key, this.forceChange = false});

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _authService = AuthService();

  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _isSaving = false;
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;

  /// Libera los controladores de texto al destruir el estado de la pantalla.
  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  /// Valida el formulario, envía el cambio de contraseña al backend y redirige según el modo de entrada.
  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    setState(() => _isSaving = true);
    try {
      await _authService.changePassword(
        currentPassword: _currentCtrl.text,
        newPassword: _newCtrl.text,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Contraseña actualizada exitosamente.',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          backgroundColor: colors.successColor,
        ),
      );

      if (widget.forceChange) {
        final destination = SystemRoles.isAdminOrSuper(UserSession().role)
            ? const AdminDashboardPage()
            : const RegistryEventPendingListPage();
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => destination),
          (_) => false,
        );
      } else {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceAll('Exception: ', ''),
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Permite cerrar sesión si el usuario no desea completar el cambio obligatorio en este momento.
  Future<void> _logout() async {
    await _authService.logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (_) => false,
    );
  }

  /// Construye el formulario de cambio de contraseña adaptado al tema dinámico y al modo obligatorio.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    return PopScope(
      canPop: !widget.forceChange,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.cardBackground,
          foregroundColor: colors.text,
          automaticallyImplyLeading: !widget.forceChange,
          title: Text(
            widget.forceChange
                ? 'Actualiza tu Contraseña'
                : 'Cambiar Contraseña',
            style: TextStyle(color: colors.text, fontWeight: FontWeight.bold),
          ),
          actions: [
            if (widget.forceChange)
              IconButton(
                tooltip: 'Cerrar Sesión',
                icon: Icon(Icons.logout, color: colors.errorColor),
                onPressed: _logout,
              ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.forceChange)
                  Container(
                    padding: const EdgeInsets.all(14),
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: colors.warningColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colors.warningColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.lock_reset, color: colors.warningColor),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Por seguridad, debes definir una contraseña personal nueva antes de continuar.',
                            style: TextStyle(
                              color: colors.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                _buildPasswordField(
                  controller: _currentCtrl,
                  label: 'Contraseña Actual',
                  obscure: _obscureCurrent,
                  onToggle: () =>
                      setState(() => _obscureCurrent = !_obscureCurrent),
                  colors: colors,
                  validator: (val) => (val == null || val.isEmpty)
                      ? 'Ingresa tu contraseña actual.'
                      : null,
                ),
                const SizedBox(height: 16),
                _buildPasswordField(
                  controller: _newCtrl,
                  label: 'Nueva Contraseña (mínimo 8 caracteres)',
                  obscure: _obscureNew,
                  onToggle: () => setState(() => _obscureNew = !_obscureNew),
                  colors: colors,
                  validator: (val) {
                    if (val == null || val.length < 8) {
                      return 'Debe tener al menos 8 caracteres.';
                    }
                    if (val == _currentCtrl.text) {
                      return 'La nueva contraseña debe ser diferente a la actual.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                _buildPasswordField(
                  controller: _confirmCtrl,
                  label: 'Confirmar Nueva Contraseña',
                  obscure: _obscureConfirm,
                  onToggle: () =>
                      setState(() => _obscureConfirm = !_obscureConfirm),
                  colors: colors,
                  validator: (val) {
                    if (val != _newCtrl.text) {
                      return 'Las contraseñas no coinciden.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 28),
                SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.buttonBackground,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _isSaving
                        ? const SizedBox.shrink()
                        : Icon(Icons.check_circle, color: colors.buttonText),
                    label: _isSaving
                        ? SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.buttonText,
                            ),
                          )
                        : Text(
                            'GUARDAR NUEVA CONTRASEÑA',
                            style: TextStyle(
                              color: colors.buttonText,
                              fontWeight: FontWeight.bold,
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

  /// Construye un campo de contraseña con botón para mostrar u ocultar texto y estilo del tema activo.
  Widget _buildPasswordField({
    required TextEditingController controller,
    required String label,
    required bool obscure,
    required VoidCallback onToggle,
    required AppThemeColors colors,
    required String? Function(String?) validator,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      style: TextStyle(color: colors.text),
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(Icons.lock_outline, color: colors.iconBackground),
        suffixIcon: IconButton(
          icon: Icon(
            obscure ? Icons.visibility : Icons.visibility_off,
            color: colors.text.withValues(alpha: 0.6),
          ),
          onPressed: onToggle,
        ),
      ),
    );
  }
}
