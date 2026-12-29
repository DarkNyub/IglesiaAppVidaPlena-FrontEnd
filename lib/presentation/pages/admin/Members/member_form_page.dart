import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/repositories/generic_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_inputs.dart';
import '../../../widgets/ui_components/app_network_image.dart';
import '../../../widgets/ui_components/organization_structure_selector.dart';
import '../Users/user_form_page.dart';

/// Formulario de creación y edición de miembros con foto privada R2 comprimida y autocompletado en ExtraData.
/// Preserva ui_config y System Log dentro de ExtraData y normaliza atributos bajo la clave canónica "attributes".
class MemberFormPage extends StatefulWidget {
  final Map<String, dynamic>? existingMember;

  /// Inicializa el formulario en modo creación o edición cargando el detalle actualizado del miembro.
  const MemberFormPage({super.key, this.existingMember});

  @override
  State<MemberFormPage> createState() => _MemberFormPageState();
}

class _MemberFormPageState extends State<MemberFormPage> {
  final ApiService _api = ApiService();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final ScrollController _scrollCtrl = ScrollController();

  final TextEditingController _fnameCtrl = TextEditingController();
  final TextEditingController _lnameCtrl = TextEditingController();
  final TextEditingController _docCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _addressCtrl = TextEditingController();
  final TextEditingController _birthDateCtrl = TextEditingController();

  DateTime? _selectedBirthDate;
  bool _isLoadingInitial = true;
  bool _isSaving = false;

  List<dynamic> _structures = [];
  List<dynamic> _churchRoles = [];
  List<String> _extraDataCategories = [];

  final List<Map<String, dynamic>> _assignedRoles = [];
  final List<Map<String, dynamic>> _extraDataList = [];
  final List<Map<String, dynamic>> _preservedSystemLogs = [];
  Map<String, dynamic>? _preservedUiConfig;

  Map<String, dynamic>? _linkedUserObj;
  String? _createdBy;
  String? _createdDate;
  String? _lastModifiedBy;
  String? _lastModifiedDate;
  bool _isDeleted = false;

  File? _imageFile;
  String? _photoBase64;
  String? _currentPhotoUrl;
  String? _defaultMemberAvatarUrl;

  /// Carga catálogos, categorías de autocompletado y datos frescos del miembro en edición.
  @override
  void initState() {
    super.initState();
    _loadCatalogsAndData();
  }

  /// Libera todos los controladores de texto y de scroll al cerrar la pantalla.
  @override
  void dispose() {
    _scrollCtrl.dispose();
    _fnameCtrl.dispose();
    _lnameCtrl.dispose();
    _docCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _birthDateCtrl.dispose();
    super.dispose();
  }

  /// Consulta estructuras, cargos, categorías de ExtraData y el registro fresco del miembro.
  Future<void> _loadCatalogsAndData() async {
    final prefs = await SharedPreferences.getInstance();
    _defaultMemberAvatarUrl = prefs.getString('sys_default_member');

    try {
      final responses = await Future.wait([
        _api.get(ApiConstants.organizationStructures),
        _api.get(ApiConstants.churchRoles),
        _api.get(ApiConstants.membersExtraDataCategories),
      ]);

      if (!mounted) return;
      _structures = responses[0] is List
          ? (responses[0] as List)
                .where((e) => e is Map && e['isDeleted'] != true)
                .toList()
          : [];
      _churchRoles = responses[1] is List
          ? (responses[1] as List)
                .where((e) => e is Map && e['isDeleted'] != true)
                .toList()
          : [];
      _extraDataCategories = responses[2] is List
          ? (responses[2] as List).map((c) => c.toString()).toList()
          : [];

      if (widget.existingMember != null) {
        final id = widget.existingMember!['id'];
        final freshData = await _api.get('${ApiConstants.members}/$id');
        if (freshData is Map<String, dynamic>) {
          _populateData(freshData);
        }
      }

      if (mounted) setState(() => _isLoadingInitial = false);
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingInitial = false);
        _showSnackbar(
          'Error cargando datos: ${e.toString().replaceAll('Exception: ', '')}',
          isError: true,
        );
      }
    }
  }

  /// Hidrata campos personales, cargos, auditoría y ExtraData preservando ui_config y System Log.
  void _populateData(Map<String, dynamic> e) {
    _fnameCtrl.text = (e['firstName'] ?? '').toString();
    _lnameCtrl.text = (e['lastName'] ?? '').toString();
    _docCtrl.text = (e['document'] ?? '').toString();
    _emailCtrl.text = (e['email'] ?? '').toString();
    _phoneCtrl.text = (e['phone'] ?? '').toString();
    _addressCtrl.text = (e['address'] ?? '').toString();
    _isDeleted = e['isDeleted'] == true;
    _currentPhotoUrl = e['photoUrl']?.toString();

    if (e['birthDate'] != null &&
        !e['birthDate'].toString().startsWith('0001')) {
      final parsed = DateTime.tryParse(e['birthDate'].toString());
      if (parsed != null) {
        _selectedBirthDate = parsed;
        _birthDateCtrl.text = DateFormat('yyyy-MM-dd').format(parsed);
      }
    }

    if (e['linkedUser'] is Map) {
      _linkedUserObj = Map<String, dynamic>.from(e['linkedUser'] as Map);
    }
    _createdBy = e['createdBy']?.toString();
    _createdDate = e['createdDate']?.toString();
    _lastModifiedBy = e['lastModifiedBy']?.toString();
    _lastModifiedDate = e['lastModifiedDate']?.toString();

    if (e['extraData'] is Map) {
      final extra = Map<String, dynamic>.from(e['extraData'] as Map);
      if (extra['ui_config'] is Map) {
        _preservedUiConfig = Map<String, dynamic>.from(
          extra['ui_config'] as Map,
        );
      }

      final dynamic rawAttrs = extra['attributes'] ?? extra['items'];
      if (rawAttrs is List) {
        for (final item in rawAttrs) {
          if (item is! Map) continue;
          final category = (item['category'] ?? '').toString().trim();
          final key = (item['key'] ?? '').toString().trim();
          final value = (item['value'] ?? '').toString().trim();

          if (category.toLowerCase() == 'system log') {
            _preservedSystemLogs.add({
              'category': category,
              'key': key,
              'value': value,
            });
          } else {
            _extraDataList.add({
              'category': category,
              'key': key,
              'value': value,
            });
          }
        }
      }
    }

    final rawRoles = e['roles'];
    if (rawRoles is List) {
      for (final r in rawRoles) {
        if (r is! Map) continue;
        _assignedRoles.add({
          'structureId': r['organizationStructureId'],
          'roleId': r['churchFunctionRoleId'],
          'structureName':
              r['organizationName'] ??
              'Estructura ID ${r['organizationStructureId']}',
          'roleName': r['roleName'] ?? 'Cargo ID ${r['churchFunctionRoleId']}',
        });
      }
    }
  }

  /// Selecciona, recorta en relación cuadrada y comprime la foto del miembro a 400x400 px antes de enviarla a R2.
  Future<void> _pickAndCropImage() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final picker = ImagePicker();

    try {
      final XFile? picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;

      final CroppedFile? cropped = await ImageCropper().cropImage(
        sourcePath: picked.path,
        compressQuality: 85,
        compressFormat: ImageCompressFormat.jpg,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Foto de Perfil',
            toolbarColor: colors.cardBackground,
            toolbarWidgetColor: colors.text,
            initAspectRatio: CropAspectRatioPreset.square,
            lockAspectRatio: true,
          ),
          IOSUiSettings(title: 'Foto de Perfil', aspectRatioLockEnabled: true),
        ],
      );

      if (cropped == null) return;

      final file = File(cropped.path);
      final compressedBase64 = await ImageCompressionHelper.compressToBase64(
        file,
        maxWidth: 400,
        maxHeight: 400,
        quality: 75,
      );

      if (!mounted) return;
      setState(() {
        _imageFile = file;
        _photoBase64 = compressedBase64;
      });
    } catch (e) {
      if (mounted) {
        _showSnackbar('Error procesando imagen: $e', isError: true);
      }
    }
  }

  /// Abre el selector de fecha de nacimiento adaptado al tema dinámico.
  Future<void> _pickDate() async {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedBirthDate ?? DateTime(1995, 1, 1),
      firstDate: DateTime(1920),
      lastDate: DateTime.now(),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: ColorScheme.fromSeed(
            seedColor: colors.iconBackground,
            primary: colors.iconBackground,
            onPrimary: colors.iconColor,
            surface: colors.cardBackground,
            onSurface: colors.text,
            brightness: colors.brightness,
          ),
        ),
        child: child!,
      ),
    );

    if (picked != null && mounted) {
      setState(() {
        _selectedBirthDate = picked;
        _birthDateCtrl.text = DateFormat('yyyy-MM-dd').format(picked);
      });
    }
  }

  /// Abre el diálogo para asignar una nueva combinación Estructura + Cargo eclesiástico.
  void _showAddRoleDialog() {
    int? selectedStruct;
    int? selectedRole;
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          backgroundColor: colors.cardBackground,
          title: Text('Asignar Cargo', style: TextStyle(color: colors.text)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OrganizationStructureSelector(
                value: selectedStruct,
                structures: _structures,
                label: 'Estructura Organizacional',
                onChanged: (v) => setModalState(() => selectedStruct = v),
              ),
              AppDropdown<int>(
                value: selectedRole,
                label: 'Cargo Eclesiástico',
                items: _churchRoles
                    .map(
                      (r) => DropdownMenuItem<int>(
                        value: r['id'] as int,
                        child: Text((r['name'] ?? '').toString()),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setModalState(() => selectedRole = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancelar', style: TextStyle(color: colors.text)),
            ),
            ElevatedButton(
              onPressed: () {
                if (selectedStruct != null && selectedRole != null) {
                  final exists = _assignedRoles.any(
                    (x) =>
                        x['structureId'] == selectedStruct &&
                        x['roleId'] == selectedRole,
                  );
                  if (exists) {
                    Navigator.pop(ctx);
                    return;
                  }

                  final structObj = _structures.firstWhere(
                    (s) => s['id'] == selectedStruct,
                  );
                  final roleObj = _churchRoles.firstWhere(
                    (r) => r['id'] == selectedRole,
                  );

                  setState(() {
                    _assignedRoles.add({
                      'structureId': selectedStruct,
                      'roleId': selectedRole,
                      'structureName': structObj['name'],
                      'roleName': roleObj['name'],
                    });
                  });
                  Navigator.pop(ctx);
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.buttonBackground,
              ),
              child: Text(
                'Agregar',
                style: TextStyle(color: colors.buttonText),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Quita un cargo asignado de la lista local antes de guardar.
  void _removeRole(int index) => setState(() => _assignedRoles.removeAt(index));

  /// Agrega una fila nueva vacía a la sección Datos Extra.
  void _addExtraDataField() => setState(
    () => _extraDataList.add({'category': '', 'key': '', 'value': ''}),
  );

  /// Quita una fila de Datos Extra por índice.
  void _removeExtraDataField(int index) =>
      setState(() => _extraDataList.removeAt(index));

  /// Navega a la ficha de la cuenta de usuario vinculada a este miembro.
  Future<void> _navigateToUser(Map<String, dynamic> userSimple) async {
    try {
      final userFull = await GenericRepository(
        endpoint: ApiConstants.users,
      ).getById(userSimple['id'] as int);
      if (!mounted) return;
      if (userFull is Map<String, dynamic>) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UserFormPage(existingUser: userFull),
          ),
        );
      }
    } catch (e) {
      if (mounted) _showSnackbar('Error cargando usuario: $e', isError: true);
    }
  }

  /// Valida el formulario con aviso visual + auto-scroll y guarda el miembro bajo extra_data["attributes"].
  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      _scrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
      _showSnackbar(
        'Revisa los campos obligatorios marcados antes de guardar.',
        isError: true,
      );
      return;
    }

    setState(() => _isSaving = true);

    final List<Map<String, dynamic>> mergedAttributes = [
      ..._preservedSystemLogs,
      ..._extraDataList
          .where(
            (e) =>
                (e['category'] ?? '').trim().isNotEmpty ||
                (e['key'] ?? '').trim().isNotEmpty ||
                (e['value'] ?? '').trim().isNotEmpty,
          )
          .map(
            (e) => {
              'category': (e['category'] ?? '').trim(),
              'key': (e['key'] ?? '').trim(),
              'value': (e['value'] ?? '').trim(),
            },
          ),
    ];

    final Map<String, dynamic> extraDataPayload = {
      'attributes': mergedAttributes,
      'ui_config': _preservedUiConfig,
    };

    final Map<String, dynamic> payload = {
      'firstName': _fnameCtrl.text.trim(),
      'lastName': _lnameCtrl.text.trim(),
      'document': _docCtrl.text.trim().isEmpty ? null : _docCtrl.text.trim(),
      'email': _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
      'phone': _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
      'address': _addressCtrl.text.trim().isEmpty
          ? null
          : _addressCtrl.text.trim(),
      'birthDate': _selectedBirthDate?.toIso8601String(),
      'extraData': extraDataPayload,
      'roles': _assignedRoles
          .map((r) => {'structureId': r['structureId'], 'roleId': r['roleId']})
          .toList(),
      'photoBase64': ?_photoBase64,
    };

    try {
      if (widget.existingMember == null) {
        await _api.post(ApiConstants.members, payload);
      } else {
        await _api.put(
          '${ApiConstants.members}/${widget.existingMember!['id']}',
          payload,
        );
      }
      if (!mounted) return;
      _showSnackbar('Miembro guardado correctamente.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      _showSnackbar(e.toString().replaceAll('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Muestra SnackBar flotante de confirmación o error con contraste legible.
  void _showSnackbar(String msg, {bool isError = false}) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: isError ? colors.errorColor : colors.successColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Construye el formulario completo de miembro con foto R2, cargos, ExtraData con autocompletado y auditoría.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final sectionTitleStyle = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.bold,
      color: colors.text.withValues(alpha: 0.8),
    );
    final effectiveAvatarUrl =
        (_currentPhotoUrl != null && _currentPhotoUrl!.isNotEmpty)
        ? _currentPhotoUrl
        : _defaultMemberAvatarUrl;

    return MasterLayout(
      title: widget.existingMember != null ? 'Editar Miembro' : 'Nuevo Miembro',
      mode: PageMode.form,
      onSave: _save,
      isSaving: _isSaving,
      helpModuleKey: 'member_form',
      child: _isLoadingInitial
          ? Center(child: CircularProgressIndicator(color: colors.iconColor))
          : SingleChildScrollView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Stack(
                        children: [
                          GestureDetector(
                            onTap: _pickAndCropImage,
                            child: Container(
                              width: 120,
                              height: 120,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colors.iconBackground.withValues(
                                  alpha: 0.1,
                                ),
                                border: Border.all(
                                  color: colors.iconBorder,
                                  width: 2,
                                ),
                              ),
                              child: ClipOval(
                                child: _imageFile != null
                                    ? Image.file(
                                        _imageFile!,
                                        width: 120,
                                        height: 120,
                                        fit: BoxFit.cover,
                                      )
                                    : AppNetworkImage(
                                        imageUrl: effectiveAvatarUrl,
                                        width: 120,
                                        height: 120,
                                        fallback: Icon(
                                          Icons.person,
                                          size: 60,
                                          color: colors.iconBackground
                                              .withValues(alpha: 0.5),
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: GestureDetector(
                              onTap: _pickAndCropImage,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: colors.iconBackground,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colors.cardBackground,
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  Icons.camera_alt,
                                  size: 18,
                                  color: colors.iconColor,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),
                    if (_linkedUserObj != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 20),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.cardBackground,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: colors.cardBorder),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: colors.iconBackground,
                                shape: BoxShape.circle,
                                border: Border.all(color: colors.iconBorder),
                              ),
                              child: Icon(
                                Icons.account_circle,
                                color: colors.iconColor,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Usuario Vinculado:',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.text.withValues(alpha: 0.6),
                                    ),
                                  ),
                                  Text(
                                    (_linkedUserObj!['username'] ?? 'Usuario')
                                        .toString(),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: colors.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton(
                              onPressed: () => _navigateToUser(_linkedUserObj!),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: colors.buttonBackground,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              child: Text(
                                'Ver Usuario',
                                style: TextStyle(
                                  color: colors.buttonText,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Text('Datos Personales', style: sectionTitleStyle),
                    const SizedBox(height: 15),
                    Row(
                      children: [
                        Expanded(
                          child: AppTextField(
                            controller: _fnameCtrl,
                            label: 'Nombres *',
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Obligatorio'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppTextField(
                            controller: _lnameCtrl,
                            label: 'Apellidos *',
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Obligatorio'
                                : null,
                          ),
                        ),
                      ],
                    ),
                    AppTextField(
                      controller: _docCtrl,
                      label: 'Documento de Identidad / Cédula',
                      prefixIcon: Icons.badge_outlined,
                    ),
                    AppTextField(
                      controller: _phoneCtrl,
                      label: 'Teléfono',
                      keyboardType: TextInputType.phone,
                      prefixIcon: Icons.phone,
                    ),
                    AppTextField(
                      controller: _emailCtrl,
                      label: 'Email',
                      keyboardType: TextInputType.emailAddress,
                      prefixIcon: Icons.email,
                    ),
                    AppTextField(
                      controller: _birthDateCtrl,
                      label: 'Fecha Nacimiento',
                      prefixIcon: Icons.cake,
                      readOnly: true,
                      onTap: _pickDate,
                    ),
                    AppTextField(
                      controller: _addressCtrl,
                      label: 'Dirección',
                      prefixIcon: Icons.home,
                    ),
                    const Divider(height: 36),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Cargos y Estructuras', style: sectionTitleStyle),
                        InkWell(
                          onTap: _showAddRoleDialog,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: colors.iconBackground,
                              shape: BoxShape.circle,
                              border: Border.all(color: colors.iconBorder),
                            ),
                            child: Icon(
                              Icons.add,
                              color: colors.iconColor,
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_assignedRoles.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Text(
                          'Sin cargos asignados (se asignará automáticamente a tu Sede raíz al crear).',
                          style: TextStyle(
                            color: colors.text.withValues(alpha: 0.55),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ..._assignedRoles.asMap().entries.map(
                      (entry) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        elevation: 0,
                        color: colors.cardBackground,
                        shape: RoundedRectangleBorder(
                          side: BorderSide(color: colors.cardBorder),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: colors.iconBackground,
                              shape: BoxShape.circle,
                              border: Border.all(color: colors.iconBorder),
                            ),
                            child: Icon(
                              Icons.verified_user,
                              color: colors.iconColor,
                              size: 16,
                            ),
                          ),
                          title: Text(
                            entry.value['roleName'].toString(),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: colors.text,
                            ),
                          ),
                          subtitle: Text(
                            'En: ${entry.value['structureName']}',
                            style: TextStyle(
                              color: colors.text.withValues(alpha: 0.7),
                            ),
                          ),
                          trailing: IconButton(
                            tooltip: 'Quitar cargo',
                            icon: Icon(
                              Icons.close,
                              size: 18,
                              color: colors.errorColor,
                            ),
                            onPressed: () => _removeRole(entry.key),
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 36),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Datos Extra', style: sectionTitleStyle),
                        InkWell(
                          onTap: _addExtraDataField,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: colors.iconBackground,
                              shape: BoxShape.circle,
                              border: Border.all(color: colors.iconBorder),
                            ),
                            child: Icon(
                              Icons.add,
                              color: colors.iconColor,
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_extraDataList.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Text(
                          'Sin datos adicionales (ej. Academia, Bautismo, Salud).',
                          style: TextStyle(
                            color: colors.text.withValues(alpha: 0.55),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ..._extraDataList.asMap().entries.map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 10.0),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Autocomplete<String>(
                                initialValue: TextEditingValue(
                                  text: entry.value['category'] ?? '',
                                ),
                                optionsBuilder: (textEditingValue) {
                                  final q = textEditingValue.text
                                      .trim()
                                      .toLowerCase();
                                  if (q.isEmpty) return _extraDataCategories;
                                  return _extraDataCategories.where(
                                    (c) => c.toLowerCase().contains(q),
                                  );
                                },
                                onSelected: (selection) =>
                                    entry.value['category'] = selection,
                                fieldViewBuilder:
                                    (
                                      ctx,
                                      controller,
                                      focusNode,
                                      onFieldSubmitted,
                                    ) {
                                      return TextFormField(
                                        controller: controller,
                                        focusNode: focusNode,
                                        style: TextStyle(
                                          color: colors.text,
                                          fontSize: 13,
                                        ),
                                        decoration: InputDecoration(
                                          labelText: 'Categoría',
                                          labelStyle: TextStyle(
                                            color: colors.text.withValues(
                                              alpha: 0.6,
                                            ),
                                          ),
                                          isDense: true,
                                        ),
                                        onChanged: (v) =>
                                            entry.value['category'] = v,
                                      );
                                    },
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextFormField(
                                initialValue: entry.value['key'],
                                style: TextStyle(
                                  color: colors.text,
                                  fontSize: 13,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Clave',
                                  labelStyle: TextStyle(
                                    color: colors.text.withValues(alpha: 0.6),
                                  ),
                                  isDense: true,
                                ),
                                onChanged: (v) => entry.value['key'] = v,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextFormField(
                                initialValue: entry.value['value'],
                                style: TextStyle(
                                  color: colors.text,
                                  fontSize: 13,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Valor',
                                  labelStyle: TextStyle(
                                    color: colors.text.withValues(alpha: 0.6),
                                  ),
                                  isDense: true,
                                ),
                                onChanged: (v) => entry.value['value'] = v,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Quitar atributo',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.close,
                                size: 18,
                                color: colors.errorColor,
                              ),
                              onPressed: () => _removeExtraDataField(entry.key),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                    if (widget.existingMember != null)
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
                                'ESTE REGISTRO ESTÁ DADO DE BAJA',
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
                    const SizedBox(height: 50),
                  ],
                ),
              ),
            ),
    );
  }
}
