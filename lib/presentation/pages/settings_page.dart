import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/app_theme_colors.dart';
import '../../core/constants/api_constants.dart';
import '../../core/system_role_manager.dart';
import '../../core/ui_provider.dart';
import '../../core/user_session.dart';
import '../../data/services/api_service.dart';
import '../widgets/master_layout.dart';
import '../widgets/ui_components/app_network_image.dart';

/// Pantalla de Configuración Visual que separa activos/reglas globales (solo SuperAdmin) de preferencias personales.
/// Guarda preferencias personales vía PUT /api/members/me/ui-config y configuración global vía PUT /api/settings.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const List<Color> _colorPalette = [
    Color(0xFF121212),
    Color(0xFF1E1E1E),
    Color(0xFF2C2C2C),
    Color(0xFF424242),
    Color(0xFFF9F6EE),
    Colors.white,
    Colors.black,
    Color(0xFF1565C0),
    Colors.blueAccent,
    Colors.indigo,
    Colors.teal,
    Colors.green,
    Color(0xFF2E7D32),
    Colors.orange,
    Colors.amber,
    Colors.deepOrange,
    Colors.red,
    Colors.redAccent,
    Colors.purple,
    Colors.pink,
    Colors.brown,
    Colors.blueGrey,
  ];

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  bool _isLoading = false;
  bool _isSuperAdmin = false;

  String _selectedThemeMode = 'dark';
  double _sizeLevel = 3.0;
  int _firstDayOfWeek = 1;

  String? _loginLogoUrl;
  String? _defaultMemberAvatarUrl;
  String? _defaultOrgAvatarUrl;

  File? _loginLogoFile;
  File? _defaultMemberFile;
  File? _defaultOrgFile;

  String? _loginLogoBase64;
  String? _defaultMemberBase64;
  String? _defaultOrgBase64;

  Color _customBg = const Color(0xFF2C2C2C);
  Color _customText = Colors.white;
  Color _customCardBg = const Color(0xFF1E1E1E);
  Color _customCardBorder = Colors.white;
  Color _customIcon = Colors.orange;
  Color _customIconBg = Colors.white;
  Color _customIconBorder = Colors.white;
  Color _customInputColor = Colors.blueAccent;
  Color _customBtnBg = const Color(0xFF1565C0);
  Color _customSuccess = Colors.green;
  Color _customError = Colors.red;
  Color _customWarning = Colors.orange;
  Color _customInfo = Colors.blue;

  /// Carga la configuración global (si es SuperAdmin) y las preferencias personales al abrir la pantalla.
  @override
  void initState() {
    super.initState();
    _isSuperAdmin = SystemRoles.isSuperAdmin(UserSession().role);
    _loadInitialValues();
  }

  /// Sincroniza settings públicos desde el backend y carga tema, densidad y paleta del usuario activo.
  Future<void> _loadInitialValues() async {
    final uiProvider = Provider.of<UiProvider>(context, listen: false);
    final prefs = await SharedPreferences.getInstance();
    final user = UserSession().currentUser;
    final api = ApiService();

    try {
      final response = await api.get(ApiConstants.settingsPublic);
      if (response is List) {
        for (final setting in response) {
          if (setting is Map &&
              setting['key'] != null &&
              setting['value'] != null) {
            await prefs.setString(
              setting['key'].toString(),
              setting['value'].toString(),
            );
          }
        }
      }
    } catch (e) {
      debugPrint('No se pudieron refrescar los settings globales: $e');
    }

    if (!mounted) return;

    setState(() {
      _loginLogoUrl = prefs.getString('sys_login_logo');
      _defaultMemberAvatarUrl = prefs.getString('sys_default_member');
      _defaultOrgAvatarUrl = prefs.getString('sys_default_org');
      _firstDayOfWeek =
          int.tryParse(prefs.getString('FIRST_DAY_OF_WEEK') ?? '1') ?? 1;

      if (user != null &&
          user.extraData != null &&
          user.extraData!['ui_config'] is Map) {
        final config = Map<String, dynamic>.from(user.extraData!['ui_config']);
        _selectedThemeMode = (config['theme_mode'] ?? 'dark').toString();
        _sizeLevel =
            ((config['size_level'] is num ? config['size_level'] : 3.0) as num)
                .toDouble()
                .clamp(1.0, 5.0);

        if (config['colors'] is Map) {
          _applyCustomColorsMap(Map<String, dynamic>.from(config['colors']));
        }
      } else {
        _selectedThemeMode = uiProvider.themeMode == 'system'
            ? 'dark'
            : uiProvider.themeMode;
        _sizeLevel = ((uiProvider.textScaleFactor - 0.7) / 0.15)
            .clamp(1.0, 5.0)
            .toDouble();

        if (uiProvider.customColors != null) {
          _applyCustomColorsMap(uiProvider.customColors!);
        }
      }
    });
  }

  /// Hidrata los 13 colores personalizables desde un mapa JSON de ui_config o almacenamiento local.
  void _applyCustomColorsMap(Map<String, dynamic> c) {
    _customBg = Color(c['bg'] ?? _customBg.toARGB32());
    _customText = Color(c['text'] ?? _customText.toARGB32());
    _customCardBg = Color(c['cardBg'] ?? _customCardBg.toARGB32());
    _customCardBorder = Color(c['cardBorder'] ?? _customCardBorder.toARGB32());
    _customIcon = Color(c['icon'] ?? _customIcon.toARGB32());
    _customIconBg = Color(c['iconBg'] ?? _customIconBg.toARGB32());
    _customIconBorder = Color(c['iconBorder'] ?? _customIconBorder.toARGB32());
    _customInputColor = Color(c['input'] ?? _customInputColor.toARGB32());
    _customBtnBg = Color(c['btnBg'] ?? _customBtnBg.toARGB32());
    _customSuccess = Color(c['success'] ?? _customSuccess.toARGB32());
    _customError = Color(c['error'] ?? _customError.toARGB32());
    _customWarning = Color(c['warning'] ?? _customWarning.toARGB32());
    _customInfo = Color(c['info'] ?? _customInfo.toARGB32());
  }

  /// Selecciona, recorta y comprime localmente una imagen global de Marca Blanca (solo SuperAdmin).
  Future<void> _pickImageLocally(
    String typeKey,
    String title,
    AppThemeColors colors,
  ) async {
    if (!_isSuperAdmin) return;
    final picker = ImagePicker();

    try {
      final XFile? pickedFile = await picker.pickImage(
        source: ImageSource.gallery,
      );
      if (pickedFile == null) return;

      final bool isLogo = typeKey == 'sys_login_logo';
      final CroppedFile? croppedFile = await ImageCropper().cropImage(
        sourcePath: pickedFile.path,
        compressQuality: 85,
        compressFormat: isLogo
            ? ImageCompressFormat.png
            : ImageCompressFormat.jpg,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: title,
            toolbarColor: colors.cardBackground,
            toolbarWidgetColor: colors.text,
            initAspectRatio: isLogo
                ? CropAspectRatioPreset.original
                : CropAspectRatioPreset.square,
            lockAspectRatio: !isLogo,
            hideBottomControls: false,
          ),
          IOSUiSettings(
            title: title,
            aspectRatioLockEnabled: !isLogo,
            resetAspectRatioEnabled: true,
          ),
        ],
      );

      if (croppedFile == null) return;

      final file = File(croppedFile.path);
      final base64String = await ImageCompressionHelper.compressToBase64(
        file,
        maxWidth: isLogo ? 600 : 400,
        maxHeight: isLogo ? 600 : 400,
        quality: 80,
        preservePngTransparency: isLogo,
      );

      if (!mounted) return;
      setState(() {
        if (typeKey == 'sys_login_logo') {
          _loginLogoFile = file;
          _loginLogoBase64 = base64String;
        } else if (typeKey == 'sys_default_member') {
          _defaultMemberFile = file;
          _defaultMemberBase64 = base64String;
        } else if (typeKey == 'sys_default_org') {
          _defaultOrgFile = file;
          _defaultOrgBase64 = base64String;
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Error al procesar la imagen: $e',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: colors.errorColor,
        ),
      );
    }
  }

  /// Calcula la paleta de vista previa en vivo según el modo y colores seleccionados en pantalla.
  AppThemeColors get _previewColors {
    if (_selectedThemeMode == 'light') return AppThemeColors.light();
    if (_selectedThemeMode == 'dark') return AppThemeColors.dark();

    return AppThemeColors.custom({
      'bg': _customBg.toARGB32(),
      'text': _customText.toARGB32(),
      'cardBg': _customCardBg.toARGB32(),
      'cardBorder': _customCardBorder.toARGB32(),
      'icon': _customIcon.toARGB32(),
      'iconBg': _customIconBg.toARGB32(),
      'iconBorder': _customIconBorder.toARGB32(),
      'input': _customInputColor.toARGB32(),
      'btnBg': _customBtnBg.toARGB32(),
      'success': _customSuccess.toARGB32(),
      'error': _customError.toARGB32(),
      'warning': _customWarning.toARGB32(),
      'info': _customInfo.toARGB32(),
    });
  }

  /// Guarda los activos y parámetros globales (si es SuperAdmin) y persiste ui_config vía PUT /api/members/me/ui-config.
  Future<void> _saveSettings() async {
    final user = UserSession().currentUser;
    if (user == null) return;

    final uiProvider = Provider.of<UiProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final preview = _previewColors;

    setState(() => _isLoading = true);
    try {
      final api = ApiService();
      final prefs = await SharedPreferences.getInstance();

      // 1. Configuración global (exclusiva de SuperAdmin)
      if (_isSuperAdmin) {
        Future<void> uploadIfPending(String? base64, String typeKey) async {
          if (base64 == null) return;
          final response = await api.post(ApiConstants.uploadSystemImage, {
            'base64Image': base64,
            'type': typeKey,
          });
          if (response is Map && response['url'] != null) {
            final newUrl = response['url'].toString();
            await prefs.setString(typeKey, newUrl);

            if (typeKey == 'sys_login_logo') {
              _loginLogoUrl = newUrl;
              _loginLogoFile = null;
              _loginLogoBase64 = null;
            } else if (typeKey == 'sys_default_member') {
              _defaultMemberAvatarUrl = newUrl;
              _defaultMemberFile = null;
              _defaultMemberBase64 = null;
            } else if (typeKey == 'sys_default_org') {
              _defaultOrgAvatarUrl = newUrl;
              _defaultOrgFile = null;
              _defaultOrgBase64 = null;
            }
          }
        }

        await uploadIfPending(_loginLogoBase64, 'sys_login_logo');
        await uploadIfPending(_defaultMemberBase64, 'sys_default_member');
        await uploadIfPending(_defaultOrgBase64, 'sys_default_org');

        await api.put(ApiConstants.settings, [
          {'key': 'FIRST_DAY_OF_WEEK', 'value': _firstDayOfWeek.toString()},
        ]);
        await prefs.setString('FIRST_DAY_OF_WEEK', _firstDayOfWeek.toString());
      }

      // 2. Preferencias personales (endpoint dedicado compatible con todos los roles)
      final Map<String, dynamic> uiConfig = {
        'theme_mode': _selectedThemeMode,
        'size_level': _sizeLevel,
      };

      Map<String, dynamic>? customColorsPayload;
      if (_selectedThemeMode == 'custom') {
        customColorsPayload = {
          'bg': _customBg.toARGB32(),
          'text': _customText.toARGB32(),
          'cardBg': _customCardBg.toARGB32(),
          'cardBorder': _customCardBorder.toARGB32(),
          'icon': _customIcon.toARGB32(),
          'iconBg': _customIconBg.toARGB32(),
          'iconBorder': _customIconBorder.toARGB32(),
          'input': _customInputColor.toARGB32(),
          'btnBg': _customBtnBg.toARGB32(),
          'success': _customSuccess.toARGB32(),
          'error': _customError.toARGB32(),
          'warning': _customWarning.toARGB32(),
          'info': _customInfo.toARGB32(),
        };
        uiConfig['colors'] = customColorsPayload;
      }

      await api.put(ApiConstants.myUiConfig, {'uiConfig': uiConfig});

      final updatedExtra = Map<String, dynamic>.from(user.extraData ?? {});
      updatedExtra['ui_config'] = uiConfig;
      user.extraData = updatedExtra;
      await _secureStorage.write(
        key: 'extraData',
        value: jsonEncode(updatedExtra),
      );

      uiProvider.setSizeFromLevel(_sizeLevel);
      await uiProvider.updateThemeSettings(
        themeMode: _selectedThemeMode,
        customColors: customColorsPayload,
      );

      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: const Text(
            '¡Configuración guardada exitosamente!',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          backgroundColor: preview.successColor,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Error al guardar: ${e.toString().replaceAll('Exception: ', '')}',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          backgroundColor: preview.errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Abre un diálogo compacto de selección de color desde la paleta predefinida.
  Future<void> _pickColor(
    String label,
    Color currentColor,
    ValueChanged<Color> onSelected,
    AppThemeColors colors,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.cardBackground,
        title: Text(
          label,
          style: TextStyle(color: colors.text, fontWeight: FontWeight.bold),
        ),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: _colorPalette.map((color) {
            final isSelected = color.toARGB32() == currentColor.toARGB32();
            return GestureDetector(
              onTap: () {
                onSelected(color);
                Navigator.pop(ctx);
              },
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected ? colors.infoColor : colors.cardBorder,
                    width: isSelected ? 3 : 1.5,
                  ),
                ),
                child: isSelected
                    ? Icon(
                        Icons.check,
                        size: 18,
                        color: color.computeLuminance() > 0.5
                            ? Colors.black
                            : Colors.white,
                      )
                    : null,
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  /// Construye la vista de configuración ocultando controles globales a roles distintos de SuperAdmin.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final previewScale = 0.7 + (_sizeLevel * 0.15);
    final preview = _previewColors;

    return MasterLayout(
      title: 'Configuración Visual',
      mode: PageMode.form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_isSuperAdmin) ...[
            Text(
              'Marca Blanca y Activos Globales (Solo SuperAdmin)',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: colors.text,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Los cambios aquí aplican a todos los usuarios de la iglesia en su siguiente sincronización.',
              style: TextStyle(
                fontSize: 12,
                color: colors.text.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 15),
            _buildImageUploaderCard(
              'Logotipo del Sistema (Login)',
              'sys_login_logo',
              _loginLogoUrl,
              _loginLogoFile,
              Icons.storefront,
              colors,
            ),
            _buildImageUploaderCard(
              'Avatar por defecto (Miembros)',
              'sys_default_member',
              _defaultMemberAvatarUrl,
              _defaultMemberFile,
              Icons.person,
              colors,
            ),
            _buildImageUploaderCard(
              'Avatar por defecto (Estructuras)',
              'sys_default_org',
              _defaultOrgAvatarUrl,
              _defaultOrgFile,
              Icons.business,
              colors,
            ),
            const SizedBox(height: 16),
            Text(
              'Inicio de Semana para Reportes (Global)',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.text,
              ),
            ),
            const SizedBox(height: 10),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('Lunes a Domingo')),
                ButtonSegment(value: 7, label: Text('Domingo a Sábado')),
              ],
              selected: {_firstDayOfWeek},
              onSelectionChanged: (set) =>
                  setState(() => _firstDayOfWeek = set.first),
            ),
            Divider(height: 40, color: colors.cardBorder),
          ],
          Text(
            'Apariencia Personal',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: colors.text,
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith<Color>((states) {
                if (states.contains(WidgetState.selected)) {
                  return colors.iconBackground.withValues(alpha: 0.2);
                }
                return colors.cardBackground;
              }),
              foregroundColor: WidgetStateProperty.resolveWith<Color>((states) {
                if (states.contains(WidgetState.selected)) {
                  return colors.iconBackground;
                }
                return colors.text.withValues(alpha: 0.7);
              }),
              side: WidgetStateProperty.all(
                BorderSide(color: colors.cardBorder),
              ),
            ),
            segments: const [
              ButtonSegment(
                value: 'light',
                label: Text('Claro'),
                icon: Icon(Icons.light_mode),
              ),
              ButtonSegment(
                value: 'dark',
                label: Text('Oscuro'),
                icon: Icon(Icons.dark_mode),
              ),
              ButtonSegment(
                value: 'custom',
                label: Text('Custom'),
                icon: Icon(Icons.palette),
              ),
            ],
            selected: {_selectedThemeMode},
            onSelectionChanged: (set) =>
                setState(() => _selectedThemeMode = set.first),
          ),
          if (_selectedThemeMode == 'custom') ...[
            const SizedBox(height: 25),
            Text(
              'Personalización Avanzada',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.text,
              ),
            ),
            const SizedBox(height: 15),
            Text(
              'Estructura y Textos',
              style: TextStyle(
                color: colors.text.withValues(alpha: 0.7),
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            _buildColorRow(
              'Fondo General',
              _customBg,
              (c) => setState(() => _customBg = c),
              colors,
            ),
            _buildColorRow(
              'Textos Principales',
              _customText,
              (c) => setState(() => _customText = c),
              colors,
            ),
            _buildColorRow(
              'Fondo de Tarjetas',
              _customCardBg,
              (c) => setState(() => _customCardBg = c),
              colors,
            ),
            _buildColorRow(
              'Borde de Tarjetas',
              _customCardBorder,
              (c) => setState(() => _customCardBorder = c),
              colors,
            ),
            Divider(height: 30, color: colors.cardBorder),
            Text(
              'Íconos',
              style: TextStyle(
                color: colors.text.withValues(alpha: 0.7),
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            _buildColorRow(
              'Color de Íconos',
              _customIcon,
              (c) => setState(() => _customIcon = c),
              colors,
            ),
            _buildColorRow(
              'Fondo de Íconos',
              _customIconBg,
              (c) => setState(() => _customIconBg = c),
              colors,
            ),
            _buildColorRow(
              'Borde de Íconos',
              _customIconBorder,
              (c) => setState(() => _customIconBorder = c),
              colors,
            ),
            Divider(height: 30, color: colors.cardBorder),
            Text(
              'Formularios y Botones',
              style: TextStyle(
                color: colors.text.withValues(alpha: 0.7),
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            _buildColorRow(
              'Acento en Inputs',
              _customInputColor,
              (c) => setState(() => _customInputColor = c),
              colors,
            ),
            _buildColorRow(
              'Fondo de Botones',
              _customBtnBg,
              (c) => setState(() => _customBtnBg = c),
              colors,
            ),
            Divider(height: 30, color: colors.cardBorder),
            Text(
              'Colores Semánticos (Estados)',
              style: TextStyle(
                color: colors.text.withValues(alpha: 0.7),
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            _buildColorRow(
              'Éxito (Activo)',
              _customSuccess,
              (c) => setState(() => _customSuccess = c),
              colors,
            ),
            _buildColorRow(
              'Error (Inactivo)',
              _customError,
              (c) => setState(() => _customError = c),
              colors,
            ),
            _buildColorRow(
              'Advertencia',
              _customWarning,
              (c) => setState(() => _customWarning = c),
              colors,
            ),
            _buildColorRow(
              'Información',
              _customInfo,
              (c) => setState(() => _customInfo = c),
              colors,
            ),
          ],
          const SizedBox(height: 30),
          Text(
            'Tamaño y Densidad (Nivel 1-5)',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: colors.text,
            ),
          ),
          const SizedBox(height: 10),
          Slider(
            value: _sizeLevel,
            min: 1,
            max: 5,
            divisions: 4,
            label: 'Nivel ${_sizeLevel.toInt()}',
            activeColor: colors.iconBackground,
            inactiveColor: colors.iconBackground.withValues(alpha: 0.2),
            onChanged: (v) => setState(() => _sizeLevel = v),
          ),
          Divider(height: 40, color: colors.cardBorder),
          Text(
            'Vista Previa:',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: colors.text,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: preview.background,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: preview.text.withValues(alpha: 0.2)),
            ),
            child: Column(
              children: [
                Card(
                  color: preview.cardBackground,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: preview.cardBorder, width: 1.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: preview.iconBackground,
                            border: Border.all(color: preview.iconBorder),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.person,
                            color: preview.iconColor,
                            size: 24 * previewScale,
                          ),
                        ),
                        const SizedBox(width: 15),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Hermano Juan',
                                style: TextStyle(
                                  color: preview.text,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16 * previewScale,
                                ),
                              ),
                              Text(
                                'Líder de Red',
                                style: TextStyle(
                                  color: preview.text.withValues(alpha: 0.7),
                                  fontSize: 13 * previewScale,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: preview.successColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: preview.successColor.withValues(
                                alpha: 0.3,
                              ),
                            ),
                          ),
                          child: Text(
                            'ACTIVO',
                            style: TextStyle(
                              fontSize: 10 * previewScale,
                              fontWeight: FontWeight.bold,
                              color: preview.successColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 15),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: preview.inputBackground,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: preview.inputBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.edit,
                        color: preview.text.withValues(alpha: 0.6),
                        size: 20 * previewScale,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Campo de ejemplo...',
                        style: TextStyle(
                          color: preview.text.withValues(alpha: 0.7),
                          fontSize: 14 * previewScale,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 15),
                SizedBox(
                  width: double.infinity,
                  height: 45 * previewScale,
                  child: ElevatedButton(
                    onPressed: () {},
                    style: ElevatedButton.styleFrom(
                      backgroundColor: preview.buttonBackground,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'ACCIÓN DE PRUEBA',
                      style: TextStyle(
                        color: preview.buttonText,
                        fontWeight: FontWeight.bold,
                        fontSize: 14 * previewScale,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 36),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _isLoading ? null : _saveSettings,
              icon: _isLoading
                  ? const SizedBox.shrink()
                  : Icon(Icons.cloud_upload, color: colors.buttonText),
              label: _isLoading
                  ? SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        color: colors.buttonText,
                        strokeWidth: 2,
                      ),
                    )
                  : Text(
                      'GUARDAR EN LA NUBE',
                      style: TextStyle(
                        color: colors.buttonText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.buttonBackground,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: colors.cardBorder),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  /// Construye una tarjeta de selección de imagen global con vista previa local o cacheada desde R2.
  Widget _buildImageUploaderCard(
    String title,
    String typeKey,
    String? currentUrl,
    File? localFile,
    IconData fallbackIcon,
    AppThemeColors colors,
  ) {
    final bool hasLocal = localFile != null;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: colors.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.cardBorder),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: colors.iconBackground.withValues(alpha: 0.1),
            shape: BoxShape.circle,
            border: Border.all(color: colors.iconBorder, width: 2),
          ),
          child: ClipOval(
            child: hasLocal
                ? Image.file(localFile, fit: BoxFit.cover)
                : AppNetworkImage(
                    imageUrl: currentUrl,
                    width: 50,
                    height: 50,
                    fit: BoxFit.cover,
                    fallback: Icon(fallbackIcon, color: colors.iconBackground),
                  ),
          ),
        ),
        title: Text(
          title,
          style: TextStyle(color: colors.text, fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          hasLocal
              ? 'Imagen comprimida lista para guardar'
              : 'Toca para cambiar la imagen',
          style: TextStyle(
            color: hasLocal
                ? colors.successColor
                : colors.text.withValues(alpha: 0.6),
            fontSize: 12,
            fontWeight: hasLocal ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        trailing: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colors.inputBackground,
            shape: BoxShape.circle,
            border: Border.all(color: colors.inputBorder),
          ),
          child: Icon(Icons.upload, color: colors.text, size: 16),
        ),
        onTap: () => _pickImageLocally(typeKey, title, colors),
      ),
    );
  }

  /// Construye una fila interactiva para modificar uno de los colores del tema personalizado.
  Widget _buildColorRow(
    String label,
    Color currentColor,
    ValueChanged<Color> onChanged,
    AppThemeColors colors,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => _pickColor(label, currentColor, onChanged, colors),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: colors.cardBackground,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.cardBorder.withValues(alpha: 0.6)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: TextStyle(color: colors.text)),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: currentColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.cardBorder, width: 1.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
