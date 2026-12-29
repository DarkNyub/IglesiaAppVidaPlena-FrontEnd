import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/system_role_manager.dart';
import '../../../../core/user_session.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_inputs.dart';

/// Formulario de creación y edición de cuentas de usuario con buscador en servidor de mínimo N letras.
/// Evita descargar el directorio completo, asigna 'Lider' por defecto y protege el rol SuperAdmin frente a Admin.
class UserFormPage extends StatefulWidget {
  final Map<String, dynamic>? existingUser;
  final Map<String, dynamic>? memberToLink;

  /// Inicializa el formulario en modo creación, creación desde ficha de miembro o edición de cuenta existente.
  const UserFormPage({super.key, this.existingUser, this.memberToLink});

  @override
  State<UserFormPage> createState() => _UserFormPageState();
}

class _UserFormPageState extends State<UserFormPage> {
  final ApiService _api = ApiService();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();

  int? _selectedRoleId;
  int? _selectedMemberId;
  String _selectedMemberLabel = '';
  bool _lockMemberSelection = false;
  int _minSearchChars = 3;

  List<dynamic> _availableSystemRoles = [];
  bool _isSaving = false;
  bool _isLoadingInitial = true;
  bool _isActive = true;
  bool _isDeleted = false;
  bool _mustChangePassword = false;

  String? _createdBy;
  String? _createdDate;
  String? _lastModifiedBy;
  String? _lastModifiedDate;

  /// Carga únicamente roles técnicos activos y el parámetro SEARCH_MIN_CHARS sin descargar todos los miembros.
  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Libera los controladores de usuario y contraseña al cerrar el formulario.
  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  /// Obtiene el catálogo de roles técnicos y pre-llena el formulario si corresponde a edición o vínculo directo.
  Future<void> _loadData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final minChars =
          int.tryParse(prefs.getString('SEARCH_MIN_CHARS') ?? '3') ?? 3;
      final rolesResponse = await _api.get(ApiConstants.systemRoles);
      final actorIsSuperAdmin = SystemRoles.isSuperAdmin(UserSession().role);

      if (!mounted) return;
      setState(() {
        _minSearchChars = minChars;
        if (rolesResponse is List) {
          _availableSystemRoles = rolesResponse.where((role) {
            if (role is! Map || role['isDeleted'] == true) return false;
            final isSuperRole = SystemRoles.isSuperAdmin(
              role['name']?.toString(),
            );
            return actorIsSuperAdmin || !isSuperRole;
          }).toList();
        } else {
          _availableSystemRoles = [];
        }

        if (widget.existingUser != null) {
          _populateExistingUser(widget.existingUser!);
        } else if (widget.memberToLink != null) {
          _populateFromMember(widget.memberToLink!);
        } else {
          _setDefaultRole();
        }

        _isLoadingInitial = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingInitial = false);
      _showSnackbar(e.toString().replaceAll('Exception: ', ''), isError: true);
    }
  }

  /// Hidrata campos y metadatos de auditoría cuando se edita una cuenta existente.
  void _populateExistingUser(Map<String, dynamic> user) {
    _usernameCtrl.text = (user['username'] ?? '').toString();
    _selectedMemberId = user['memberId'] as int?;
    _selectedMemberLabel =
        (user['memberFullName'] ?? 'Miembro #${user['memberId'] ?? ''}')
            .toString();
    _isActive = user['isActive'] ?? true;
    _isDeleted = user['isDeleted'] == true;
    _mustChangePassword = user['mustChangePassword'] == true;

    _createdBy = user['createdBy']?.toString();
    _createdDate = user['createdDate']?.toString();
    _lastModifiedBy = user['lastModifiedBy']?.toString();
    _lastModifiedDate = user['lastModifiedDate']?.toString();

    final currentRoles = user['systemRoles'];
    if (currentRoles is List && currentRoles.isNotEmpty) {
      final firstRole = currentRoles.first;
      if (firstRole is Map) {
        final roleId = firstRole['id'] as int?;
        if (roleId != null &&
            _availableSystemRoles.any((r) => r['id'] == roleId)) {
          _selectedRoleId = roleId;
        }
      }
    }
  }

  /// Pre-llena el formulario cuando se invoca desde la ficha de un miembro sin cuenta.
  void _populateFromMember(Map<String, dynamic> member) {
    _usernameCtrl.text = (member['email'] ?? '').toString();
    _selectedMemberId = member['id'] as int?;
    _selectedMemberLabel =
        '${member['firstName'] ?? ''} ${member['lastName'] ?? ''}'.trim();
    _lockMemberSelection = true;
    _setDefaultRole();
  }

  /// Selecciona por defecto el rol oficial 'Lider' (reemplazando el rol obsoleto 'User').
  void _setDefaultRole() {
    if (_availableSystemRoles.isEmpty) return;
    final defaultRole = _availableSystemRoles.firstWhere(
      (r) => SystemRoles.normalize(r['name']?.toString()) == SystemRoles.lider,
      orElse: () => _availableSystemRoles.first,
    );
    _selectedRoleId = defaultRole['id'] as int?;
  }

  /// Abre el modal buscador en servidor exigiendo mínimo SEARCH_MIN_CHARS letras antes de consultar.
  Future<void> _openMemberSearchDialog(AppThemeColors colors) async {
    final searchCtrl = TextEditingController();
    Timer? debounce;
    List<dynamic> results = [];
    bool searching = false;
    String? infoMessage =
        'Escribe al menos $_minSearchChars letras (nombre, cédula o email)...';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          void triggerSearch(String raw) {
            final term = raw.trim();
            debounce?.cancel();

            if (term.length < _minSearchChars) {
              setModalState(() {
                searching = false;
                results = [];
                infoMessage =
                    'Escribe al menos $_minSearchChars letras para buscar...';
              });
              return;
            }

            debounce = Timer(const Duration(milliseconds: 350), () async {
              setModalState(() {
                searching = true;
                infoMessage = null;
              });
              try {
                final query = Uri(queryParameters: {'q': term}).query;
                final data = await _api.get(
                  '${ApiConstants.membersSearchAvailable}?$query',
                );
                if (!ctx.mounted) return;
                setModalState(() {
                  results = data is List ? data : [];
                  searching = false;
                  if (results.isEmpty) {
                    infoMessage =
                        'No se encontraron miembros disponibles sin cuenta.';
                  }
                });
              } catch (e) {
                if (!ctx.mounted) return;
                setModalState(() {
                  searching = false;
                  results = [];
                  infoMessage = e.toString().replaceAll('Exception: ', '');
                });
              }
            });
          }

          return DraggableScrollableSheet(
            initialChildSize: 0.72,
            minChildSize: 0.45,
            maxChildSize: 0.92,
            expand: false,
            builder: (_, scrollController) => Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Buscar Miembro Disponible',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: colors.text,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    style: TextStyle(color: colors.text),
                    decoration: InputDecoration(
                      labelText: 'Nombre, apellido, cédula o email',
                      prefixIcon: Icon(
                        Icons.search,
                        color: colors.iconBackground,
                      ),
                    ),
                    onChanged: triggerSearch,
                  ),
                  const SizedBox(height: 12),
                  if (searching)
                    const Expanded(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (infoMessage != null)
                    Expanded(
                      child: Center(
                        child: Text(
                          infoMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.text.withValues(alpha: 0.65),
                          ),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        controller: scrollController,
                        itemCount: results.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: colors.cardBorder),
                        itemBuilder: (_, idx) {
                          final m = results[idx] as Map;
                          final fullName =
                              (m['fullName'] ??
                                      '${m['firstName'] ?? ''} ${m['lastName'] ?? ''}')
                                  .toString()
                                  .trim();
                          final doc = (m['document'] ?? '').toString();
                          final email = (m['email'] ?? '').toString();

                          return ListTile(
                            leading: Icon(
                              Icons.person_outline,
                              color: colors.iconBackground,
                            ),
                            title: Text(
                              fullName,
                              style: TextStyle(
                                color: colors.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              [
                                if (doc.isNotEmpty) 'Doc: $doc',
                                if (email.isNotEmpty) email,
                              ].join(' | '),
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.text.withValues(alpha: 0.65),
                              ),
                            ),
                            onTap: () {
                              setState(() {
                                _selectedMemberId = m['id'] as int;
                                _selectedMemberLabel = fullName;
                                if (_usernameCtrl.text.trim().isEmpty &&
                                    email.isNotEmpty) {
                                  _usernameCtrl.text = email;
                                }
                              });
                              Navigator.pop(ctx);
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );

    debounce?.cancel();
    searchCtrl.dispose();
  }

  /// Valida el formulario y envía POST o PUT contra /api/users.
  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedMemberId == null) {
      _showSnackbar('Debes vincular un miembro disponible.', isError: true);
      return;
    }

    setState(() => _isSaving = true);

    final payload = <String, dynamic>{
      'username': _usernameCtrl.text.trim(),
      'memberId': _selectedMemberId,
      'isActive': _isActive,
      'mustChangePassword': _mustChangePassword,
      'systemRoleIds': _selectedRoleId != null ? [_selectedRoleId] : [],
      if (_passwordCtrl.text.isNotEmpty) 'password': _passwordCtrl.text,
    };

    try {
      if (widget.existingUser == null) {
        await _api.post(ApiConstants.users, payload);
      } else {
        await _api.put(
          '${ApiConstants.users}/${widget.existingUser!['id']}',
          payload,
        );
      }

      if (!mounted) return;
      _showSnackbar('Usuario guardado exitosamente.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      _showSnackbar(e.toString().replaceAll('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Muestra SnackBar flotante de confirmación o error con texto contrastado.
  void _showSnackbar(String msg, {bool isError = false}) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: isError ? colors.errorColor : colors.successColor,
      ),
    );
  }

  /// Construye el formulario de cuenta de acceso con selector buscable de miembro, rol y auditoría.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final isEditing = widget.existingUser != null;
    final sectionTitleStyle = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.bold,
      color: colors.text.withValues(alpha: 0.8),
    );

    return MasterLayout(
      title: isEditing ? 'Editar Usuario' : 'Nuevo Usuario',
      mode: PageMode.form,
      onSave: _save,
      isSaving: _isSaving,
      child: _isLoadingInitial
          ? Center(child: CircularProgressIndicator(color: colors.iconColor))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Configuración de Acceso', style: sectionTitleStyle),
                    const SizedBox(height: 15),
                    if (isEditing || _lockMemberSelection)
                      AppTextField(
                        controller: TextEditingController(
                          text: _selectedMemberLabel,
                        ),
                        label: 'Miembro Asociado',
                        prefixIcon: Icons.lock_person,
                        readOnly: true,
                      )
                    else ...[
                      InkWell(
                        onTap: () => _openMemberSearchDialog(colors),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: colors.cardBackground,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _selectedMemberId == null
                                  ? colors.cardBorder
                                  : colors.iconBackground,
                              width: _selectedMemberId == null ? 1 : 1.5,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.person_search,
                                color: colors.iconBackground,
                                size: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Vincular a Miembro (Buscar mínimo $_minSearchChars letras)',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.text.withValues(
                                          alpha: 0.6,
                                        ),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _selectedMemberId != null
                                          ? _selectedMemberLabel
                                          : 'Toca para buscar en el directorio...',
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: _selectedMemberId != null
                                            ? colors.text
                                            : colors.text.withValues(
                                                alpha: 0.5,
                                              ),
                                        fontWeight: _selectedMemberId != null
                                            ? FontWeight.w600
                                            : FontWeight.normal,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.arrow_drop_down,
                                color: colors.text.withValues(alpha: 0.7),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 15),
                    ],
                    AppTextField(
                      controller: _usernameCtrl,
                      label: 'Nombre de Usuario (Login)',
                      prefixIcon: Icons.account_circle,
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Requerido' : null,
                    ),
                    AppTextField(
                      controller: _passwordCtrl,
                      isPassword: true,
                      label: isEditing
                          ? 'Nueva Contraseña (Opcional)'
                          : 'Contraseña',
                      prefixIcon: Icons.lock,
                      validator: (v) {
                        if (!isEditing && (v == null || v.isEmpty)) {
                          return 'Requerido';
                        }
                        if (v != null && v.isNotEmpty && v.length < 6) {
                          return 'Mínimo 6 caracteres';
                        }
                        return null;
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Exigir cambio de contraseña al ingresar',
                        style: TextStyle(color: colors.text, fontSize: 14),
                      ),
                      subtitle: Text(
                        'Útil cuando entregas una clave temporal al usuario.',
                        style: TextStyle(
                          color: colors.text.withValues(alpha: 0.6),
                          fontSize: 12,
                        ),
                      ),
                      value: _mustChangePassword,
                      activeThumbColor: colors.iconBackground,
                      onChanged: (val) =>
                          setState(() => _mustChangePassword = val),
                    ),
                    const Divider(height: 20),
                    Text('Nivel de Permisos', style: sectionTitleStyle),
                    const SizedBox(height: 15),
                    AppDropdown<int>(
                      value: _selectedRoleId,
                      label: 'Rol del Sistema',
                      items: _availableSystemRoles.map<DropdownMenuItem<int>>((
                        roleItem,
                      ) {
                        return DropdownMenuItem<int>(
                          value: roleItem['id'] as int,
                          child: Text((roleItem['name'] ?? '').toString()),
                        );
                      }).toList(),
                      onChanged: (val) => setState(() => _selectedRoleId = val),
                      validator: (v) => v == null ? 'Requerido' : null,
                    ),
                    if (isEditing) ...[
                      const Divider(height: 20),
                      Text('Estado de la Cuenta', style: sectionTitleStyle),
                      const SizedBox(height: 15),
                      Card(
                        color: colors.cardBackground,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: BorderSide(color: colors.cardBorder),
                        ),
                        elevation: 0,
                        child: SwitchListTile(
                          title: Text(
                            _isActive ? 'Usuario Activo' : 'Usuario Suspendido',
                            style: TextStyle(
                              color: colors.text,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            _isActive
                                ? 'Puede iniciar sesión en el sistema'
                                : 'El acceso se encuentra bloqueado',
                            style: TextStyle(
                              color: colors.text.withValues(alpha: 0.7),
                            ),
                          ),
                          value: _isActive,
                          activeThumbColor: colors.iconBackground,
                          onChanged: (val) => setState(() => _isActive = val),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.cardBackground,
                          border: Border.all(color: colors.cardBorder),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Información de Auditoría',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: colors.text.withValues(alpha: 0.6),
                              ),
                            ),
                            const SizedBox(height: 5),
                            if (_isDeleted)
                              Text(
                                'ESTA CUENTA ESTÁ MARCADA COMO ELIMINADA',
                                style: TextStyle(
                                  color: colors.errorColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            const SizedBox(height: 5),
                            Text(
                              'Creado por: ${_createdBy ?? '-'} el ${_createdDate ?? '-'}',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.text.withValues(alpha: 0.8),
                              ),
                            ),
                            Text(
                              'Modificado por: ${_lastModifiedBy ?? '-'} el ${_lastModifiedDate ?? '-'}',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.text.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 50),
                  ],
                ),
              ),
            ),
    );
  }
}
