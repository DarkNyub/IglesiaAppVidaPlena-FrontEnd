import 'dart:convert';
import 'package:excel/excel.dart' hide Border;
import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/system_role_manager.dart';
import '../../../../core/user_session.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/organization_structure_selector.dart';

typedef _JsonRow = Map<String, dynamic>;

/// Pantalla de Carga Masiva Unificada con plantilla Excel de 2 pestañas, sede destino obligatoria y reporte .txt.
/// Permite crear/actualizar miembros y generar cuentas temporales (MustChangePassword = true) en una sola operación.
class MemberBulkUploadPage extends StatefulWidget {
  const MemberBulkUploadPage({super.key});

  @override
  State<MemberBulkUploadPage> createState() => _MemberBulkUploadPageState();
}

class _MemberBulkUploadPageState extends State<MemberBulkUploadPage> {
  final ApiService _api = ApiService();

  bool _isLoadingCatalogs = true;
  bool _isProcessing = false;
  bool _uploadedAny = false;

  List<dynamic> _structures = [];
  List<dynamic> _churchRoles = [];
  List<dynamic> _systemRoles = [];

  int? _targetStructureId;
  Map<String, dynamic>? _uploadResult;

  /// Carga estructuras visibles, cargos eclesiásticos y roles técnicos para armar la plantilla de 2 pestañas.
  @override
  void initState() {
    super.initState();
    _loadCatalogs();
  }

  /// Consulta los catálogos activos desde el backend respetando permisos del rol en sesión.
  Future<void> _loadCatalogs() async {
    try {
      final isAdminOrSuper = SystemRoles.isAdminOrSuper(UserSession().role);
      final futures = <Future<dynamic>>[
        _api.get(ApiConstants.organizationStructures),
        _api.get(ApiConstants.churchRoles),
        if (isAdminOrSuper) _api.get(ApiConstants.systemRoles),
      ];

      final responses = await Future.wait(futures);
      if (!mounted) return;

      setState(() {
        _structures = responses[0] is List
            ? (responses[0] as List)
                  .where((s) => s is Map && s['isDeleted'] != true)
                  .toList()
            : [];
        _churchRoles = responses[1] is List
            ? (responses[1] as List)
                  .where((r) => r is Map && r['isDeleted'] != true)
                  .toList()
            : [];

        if (isAdminOrSuper && responses.length > 2 && responses[2] is List) {
          _systemRoles = (responses[2] as List)
              .where(
                (r) =>
                    r is Map &&
                    r['isDeleted'] != true &&
                    !SystemRoles.isSuperAdmin(r['name']?.toString()),
              )
              .toList();
        } else {
          _systemRoles = [
            {'id': 0, 'name': 'Lider (asignado automáticamente)'},
          ];
        }

        if (_structures.isNotEmpty) {
          final rootCandidate = _structures.firstWhere(
            (s) => s['parentId'] == null,
            orElse: () => _structures.first,
          );
          _targetStructureId = rootCandidate['id'] as int?;
        }
        _isLoadingCatalogs = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingCatalogs = false);
      _showSnackbar(
        'Error cargando catálogos: ${e.toString().replaceAll('Exception: ', '')}',
        isError: true,
      );
    }
  }

  /// Genera y descarga la plantilla .xlsx oficial de 2 pestañas (Carga_Masiva + Catalogos_Referencia).
  Future<void> _downloadTemplateXlsx() async {
    setState(() => _isProcessing = true);
    try {
      final excel = Excel.createExcel();
      const dataSheetName = 'Carga_Masiva';
      const catalogSheetName = 'Catalogos_Referencia';

      final defaultSheet = excel.getDefaultSheet();
      final dataSheet = excel[dataSheetName];
      final catalogSheet = excel[catalogSheetName];
      if (defaultSheet != null &&
          defaultSheet != dataSheetName &&
          defaultSheet != catalogSheetName) {
        excel.delete(defaultSheet);
      }

      // Pestaña 1: Plantilla operativa
      dataSheet.appendRow(<CellValue?>[
        TextCellValue('Nombres*'),
        TextCellValue('Apellidos*'),
        TextCellValue('Documento'),
        TextCellValue('Telefono'),
        TextCellValue('Email'),
        TextCellValue('Direccion'),
        TextCellValue('EstructuraId'),
        TextCellValue('CargoId'),
        TextCellValue('CrearUsuario (SI/NO)'),
        TextCellValue('UsuarioOpcional'),
        TextCellValue('RolSistemaId'),
      ]);

      final sampleStructureId = _targetStructureId ?? 0;
      final sampleRoleId = _churchRoles.isNotEmpty
          ? (_churchRoles.first['id'] as int? ?? 0)
          : 0;

      dataSheet.appendRow(<CellValue?>[
        TextCellValue('Ejemplo Juan'),
        TextCellValue('Perez'),
        TextCellValue('1020304050'),
        TextCellValue('3001234567'),
        TextCellValue('juan.ejemplo@iglesia.org'),
        TextCellValue('Calle 100 # 15-20'),
        IntCellValue(sampleStructureId),
        IntCellValue(sampleRoleId),
        TextCellValue('NO'),
        TextCellValue(''),
        TextCellValue(''),
      ]);

      // Pestaña 2: Catálogos en vivo (solo referencia visual)
      catalogSheet.appendRow(<CellValue?>[
        TextCellValue('=== ESTRUCTURAS DISPONIBLES ==='),
        TextCellValue('ID'),
        TextCellValue('Nombre'),
        TextCellValue('Tipo'),
        TextCellValue('Padre'),
      ]);
      for (final s in _structures) {
        catalogSheet.appendRow(<CellValue?>[
          TextCellValue('Estructura'),
          IntCellValue((s['id'] as int?) ?? 0),
          TextCellValue((s['name'] ?? '').toString()),
          TextCellValue((s['organizationTypeName'] ?? '').toString()),
          TextCellValue((s['parentName'] ?? 'Raíz').toString()),
        ]);
      }

      catalogSheet.appendRow(<CellValue?>[TextCellValue('')]);
      catalogSheet.appendRow(<CellValue?>[
        TextCellValue('=== CARGOS ECLESIASTICOS ==='),
        TextCellValue('ID'),
        TextCellValue('Nombre'),
        TextCellValue('Nivel Autoridad'),
      ]);
      for (final r in _churchRoles) {
        catalogSheet.appendRow(<CellValue?>[
          TextCellValue('Cargo'),
          IntCellValue((r['id'] as int?) ?? 0),
          TextCellValue((r['name'] ?? '').toString()),
          IntCellValue((r['authorityLevel'] as int?) ?? 0),
        ]);
      }

      catalogSheet.appendRow(<CellValue?>[TextCellValue('')]);
      catalogSheet.appendRow(<CellValue?>[
        TextCellValue('=== ROLES TECNICOS PERMITIDOS ==='),
        TextCellValue('ID'),
        TextCellValue('Nombre'),
      ]);
      for (final sr in _systemRoles) {
        catalogSheet.appendRow(<CellValue?>[
          TextCellValue('RolSistema'),
          IntCellValue((sr['id'] as int?) ?? 0),
          TextCellValue((sr['name'] ?? '').toString()),
        ]);
      }

      final bytes = excel.encode();
      if (bytes == null) throw Exception('Error codificando la plantilla.');

      await FileSaver.instance.saveAs(
        name: 'Plantilla_Carga_Masiva_VidaPlena',
        bytes: Uint8List.fromList(bytes),
        fileExtension: 'xlsx',
        mimeType: MimeType.microsoftExcel,
      );

      if (mounted) {
        _showSnackbar(
          'Plantilla descargada (2 pestañas: Carga_Masiva y Catalogos_Referencia).',
        );
      }
    } catch (e) {
      if (mounted) {
        _showSnackbar('Error generando plantilla: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  /// Selecciona un archivo .xlsx, lo parsea fila a fila y lo envía a POST /api/members/bulk-upload.
  Future<void> _pickAndUploadExcel() async {
    if (_targetStructureId == null) {
      _showSnackbar(
        'Debes seleccionar primero la Sede o Estructura destino obligatoria.',
        isError: true,
      );
      return;
    }

    try {
      final List<PlatformFile> picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls'],
      );
      if (picked.isEmpty) return;

      setState(() => _isProcessing = true);

      final Uint8List? bytes = await picked.first.readAsBytes();
      if (bytes == null) {
        throw Exception('No se pudieron leer los bytes del archivo.');
      }

      final excel = Excel.decodeBytes(bytes);
      final targetSheetName = excel.tables.containsKey('Carga_Masiva')
          ? 'Carga_Masiva'
          : excel.tables.keys.first;
      final rows = excel.tables[targetSheetName]?.rows ?? [];

      final List<_JsonRow> membersPayload = [];

      for (int i = 1; i < rows.length; i++) {
        final row = rows[i];
        if (row.isEmpty) continue;

        final firstName = _cellText(row, 0);
        final lastName = _cellText(row, 1);
        final document = _cellText(row, 2);

        if (firstName.isEmpty && lastName.isEmpty && document.isEmpty) {
          continue;
        }

        final phone = _cellText(row, 3);
        final email = _cellText(row, 4);
        final address = _cellText(row, 5);
        final structureId = int.tryParse(_cellText(row, 6));
        final churchRoleId = int.tryParse(_cellText(row, 7));
        final createUserFlag = _parseBoolFlag(_cellText(row, 8));
        final username = _cellText(row, 9);
        final systemRoleId = int.tryParse(_cellText(row, 10));

        final _JsonRow roles = {};
        if (structureId != null &&
            structureId > 0 &&
            churchRoleId != null &&
            churchRoleId > 0) {
          roles['structureId'] = structureId;
          roles['roleId'] = churchRoleId;
        }

        membersPayload.add({
          'rowNumber': i + 1,
          'firstName': firstName,
          'lastName': lastName,
          'document': document.isEmpty ? null : document,
          'phone': phone.isEmpty ? null : phone,
          'email': email.isEmpty ? null : email,
          'address': address.isEmpty ? null : address,
          'roles': roles,
          'createUser': createUserFlag,
          'username': username.isEmpty ? null : username,
          'systemRoleId': (systemRoleId != null && systemRoleId > 0)
              ? systemRoleId
              : null,
        });
      }

      if (membersPayload.isEmpty) {
        throw Exception(
          'El archivo no contiene filas con datos en la hoja "$targetSheetName".',
        );
      }

      final response = await _api.post(ApiConstants.membersBulkUpload, {
        'targetStructureId': _targetStructureId,
        'members': membersPayload,
      });

      if (!mounted) return;
      if (response is Map<String, dynamic>) {
        setState(() {
          _uploadResult = response;
          _uploadedAny = true;
        });
        _showSnackbar((response['message'] ?? 'Carga procesada.').toString());
      }
    } catch (e) {
      if (mounted) {
        _showSnackbar(
          e.toString().replaceAll('Exception: ', ''),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  /// Guarda en el dispositivo el reporte detallado .txt con resultados y claves temporales generadas.
  Future<void> _downloadReportTxt() async {
    final reportText = _uploadResult?['reportText']?.toString() ?? '';
    if (reportText.isEmpty) return;

    try {
      final bytes = Uint8List.fromList(utf8.encode(reportText));
      final fileName =
          'Reporte_Carga_Masiva_${DateTime.now().millisecondsSinceEpoch}';
      await FileSaver.instance.saveAs(
        name: fileName,
        bytes: bytes,
        fileExtension: 'txt',
        mimeType: MimeType.text,
      );
      if (mounted) _showSnackbar('Reporte .txt guardado exitosamente.');
    } catch (e) {
      if (mounted) {
        _showSnackbar('Error guardando reporte .txt: $e', isError: true);
      }
    }
  }

  /// Extrae texto limpio de una celda Excel eliminando sufijos ".0" en números enteros.
  String _cellText(List<Data?> row, int colIndex) {
    if (colIndex >= row.length) return '';
    final val = row[colIndex]?.value;
    if (val == null) return '';

    switch (val) {
      case IntCellValue():
        return val.value.toString();
      case DoubleCellValue():
        return val.value == val.value.truncateToDouble()
            ? val.value.toInt().toString()
            : val.value.toString();
      case BoolCellValue():
        return val.value ? 'SI' : 'NO';
      case DateCellValue():
        return '${val.year.toString().padLeft(4, '0')}-${val.month.toString().padLeft(2, '0')}-${val.day.toString().padLeft(2, '0')}';
      case DateTimeCellValue():
        return '${val.year.toString().padLeft(4, '0')}-${val.month.toString().padLeft(2, '0')}-${val.day.toString().padLeft(2, '0')}';
      default:
        return val.toString().trim();
    }
  }

  /// Interpreta banderas afirmativas (SI, SÍ, TRUE, 1, X) de la columna CrearUsuario.
  bool _parseBoolFlag(String raw) {
    final normalized = raw.trim().toUpperCase();
    return normalized == 'SI' ||
        normalized == 'SÍ' ||
        normalized == 'TRUE' ||
        normalized == '1' ||
        normalized == 'YES' ||
        normalized == 'X';
  }

  /// Muestra SnackBar flotante de estado.
  void _showSnackbar(String msg, {bool isError = false}) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: isError ? colors.errorColor : colors.successColor,
      ),
    );
  }

  /// Construye el asistente de Carga Masiva Unificada con selector de sede, botones y visor de resultados.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final isAdminOrSuper = SystemRoles.isAdminOrSuper(UserSession().role);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _uploadedAny);
      },
      child: MasterLayout(
        title: 'Carga Masiva Unificada',
        mode: PageMode.form,
        child: _isLoadingCatalogs
            ? Center(
                child: CircularProgressIndicator(color: colors.iconBackground),
              )
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.infoColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colors.infoColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '¿Cómo funciona?',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: colors.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isAdminOrSuper
                              ? '1. Descarga la plantilla (.xlsx de 2 pestañas con IDs reales).\n'
                                    '2. Elige la Sede destino obligatoria para filas sin estructura.\n'
                                    '3. Si una cédula ya existe se actualizan solo los campos cambiados; si marcas CrearUsuario = SI se crea cuenta con clave temporal y cambio obligatorio.'
                              : '1. Descarga la plantilla (.xlsx con las estructuras de tu rama).\n'
                                    '2. Elige tu Sede o Grupo destino obligatorio.\n'
                                    '3. Como Líder solo se agregan miembros nuevos (las cédulas ya registradas se omiten) y puedes delegar cuentas temporales con rol Lider.',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.text.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  OrganizationStructureSelector(
                    label: 'Sede / Estructura Destino (Obligatoria) *',
                    value: _targetStructureId,
                    structures: _structures,
                    allowNull: false,
                    onChanged: (val) =>
                        setState(() => _targetStructureId = val),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isProcessing
                              ? null
                              : _downloadTemplateXlsx,
                          icon: const Icon(Icons.table_view),
                          label: const Text('Plantilla .xlsx'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isProcessing ? null : _pickAndUploadExcel,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colors.buttonBackground,
                          ),
                          icon: _isProcessing
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.buttonText,
                                  ),
                                )
                              : Icon(
                                  Icons.upload_file,
                                  color: colors.buttonText,
                                ),
                          label: Text(
                            _isProcessing ? 'Procesando...' : 'Cargar Excel',
                            style: TextStyle(
                              color: colors.buttonText,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_uploadResult != null) ...[
                    const SizedBox(height: 24),
                    Divider(color: colors.cardBorder),
                    const SizedBox(height: 12),
                    _buildResultSection(colors),
                  ],
                ],
              ),
      ),
    );
  }

  /// Renderiza los conteos, el botón de descarga del reporte .txt y el desglose fila a fila.
  Widget _buildResultSection(AppThemeColors colors) {
    final res = _uploadResult!;
    final items = (res['items'] as List<dynamic>?) ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Resultado del Proceso',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.text,
              ),
            ),
            ElevatedButton.icon(
              onPressed: _downloadReportTxt,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.successColor,
              ),
              icon: const Icon(
                Icons.description,
                size: 16,
                color: Colors.white,
              ),
              label: const Text(
                'Descargar .txt',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _statChip(
              'Creados: ${res['createdCount'] ?? 0}',
              colors.successColor,
            ),
            _statChip(
              'Actualizados: ${res['updatedCount'] ?? 0}',
              colors.infoColor,
            ),
            _statChip(
              'Usuarios nuevos: ${res['usersCreatedCount'] ?? 0}',
              colors.iconBackground,
            ),
            _statChip(
              'Omitidos: ${res['skippedCount'] ?? 0}',
              colors.warningColor,
            ),
            _statChip('Errores: ${res['errorCount'] ?? 0}', colors.errorColor),
          ],
        ),
        const SizedBox(height: 14),
        ...items.map((raw) {
          final row = raw as Map;
          final status = (row['status'] ?? '').toString();
          Color badgeColor = colors.infoColor;
          if (status == 'CREATED') badgeColor = colors.successColor;
          if (status == 'ERROR') badgeColor = colors.errorColor;
          if (status == 'SKIPPED' || status == 'UNCHANGED') {
            badgeColor = colors.warningColor;
          }

          final generatedUser = row['generatedUsername']?.toString();
          final tempPass = row['temporaryPassword']?.toString();

          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            color: colors.cardBackground,
            child: ListTile(
              dense: true,
              title: Text(
                'Fila ${row['rowNumber']} • ${row['fullName']}',
                style: TextStyle(
                  color: colors.text,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (row['detail'] ?? '').toString(),
                    style: TextStyle(
                      color: colors.text.withValues(alpha: 0.75),
                      fontSize: 12,
                    ),
                  ),
                  if (generatedUser != null && generatedUser.isNotEmpty)
                    Text(
                      'Usuario: $generatedUser | Clave temporal: $tempPass',
                      style: TextStyle(
                        color: colors.successColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: badgeColor,
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  /// Construye un chip compacto para los contadores del resumen de carga masiva.
  Widget _statChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }
}
