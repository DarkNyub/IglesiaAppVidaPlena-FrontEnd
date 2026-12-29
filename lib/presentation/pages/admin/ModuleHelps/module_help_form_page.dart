import 'package:flutter/material.dart';
import '../../../../core/app_theme_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../data/services/api_service.dart';
import '../../../widgets/master_layout.dart';
import '../../../widgets/ui_components/app_inputs.dart';
import '../../../widgets/ui_components/module_help_sheet.dart';

/// Formulario administrativo para crear y editar guías contextuales del botón de ayuda visual "?".
/// Gestiona clave técnica snake_case, lista dinámica de pasos, preguntas frecuentes y URL de video corto.
class ModuleHelpFormPage extends StatefulWidget {
  final Map<String, dynamic>? existingHelp;

  /// Inicializa el formulario en modo creación o edición de una guía existente.
  const ModuleHelpFormPage({super.key, this.existingHelp});

  @override
  State<ModuleHelpFormPage> createState() => _ModuleHelpFormPageState();
}

class _FaqEntry {
  final TextEditingController questionCtrl;
  final TextEditingController answerCtrl;

  _FaqEntry({String question = '', String answer = ''})
    : questionCtrl = TextEditingController(text: question),
      answerCtrl = TextEditingController(text: answer);

  void dispose() {
    questionCtrl.dispose();
    answerCtrl.dispose();
  }
}

class _ModuleHelpFormPageState extends State<ModuleHelpFormPage> {
  static const List<String> _suggestedModuleKeys = [
    'members_list',
    'member_bulk_upload',
    'users_list',
    'events_list',
    'record_types_list',
    'registry_pending',
    'registry_form',
    'registry_history',
    'missing_reports',
    'reports_list',
    'settings_page',
  ];

  static final RegExp _snakeCaseRegex = RegExp(r'^[a-z][a-z0-9_]*$');

  final ApiService _api = ApiService();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _keyCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _videoCtrl = TextEditingController();

  final List<TextEditingController> _stepCtrls = [];
  final List<_FaqEntry> _faqEntries = [];

  bool _isSaving = false;

  /// Pre-llena los controladores al editar o crea un paso vacío inicial en modo creación.
  @override
  void initState() {
    super.initState();
    final existing = widget.existingHelp;
    if (existing != null) {
      _keyCtrl.text = (existing['moduleKey'] ?? '').toString();
      _titleCtrl.text = (existing['title'] ?? '').toString();
      _videoCtrl.text = (existing['videoUrl'] ?? '').toString();

      final steps = ModuleHelpSheet.parseSteps(existing['stepsJson']);
      for (final step in steps) {
        _stepCtrls.add(TextEditingController(text: step));
      }

      final faqs = ModuleHelpSheet.parseFaqs(existing['faqJson']);
      for (final faq in faqs) {
        _faqEntries.add(
          _FaqEntry(
            question: faq['question'] ?? '',
            answer: faq['answer'] ?? '',
          ),
        );
      }
    }

    if (_stepCtrls.isEmpty) {
      _stepCtrls.add(TextEditingController());
    }
  }

  /// Libera todos los controladores dinámicos y fijos al cerrar la pantalla.
  @override
  void dispose() {
    _keyCtrl.dispose();
    _titleCtrl.dispose();
    _videoCtrl.dispose();
    for (final ctrl in _stepCtrls) {
      ctrl.dispose();
    }
    for (final faq in _faqEntries) {
      faq.dispose();
    }
    super.dispose();
  }

  /// Agrega un nuevo paso vacío al final de la guía rápida.
  void _addStep() {
    setState(() => _stepCtrls.add(TextEditingController()));
  }

  /// Elimina un paso por índice liberando su controlador.
  void _removeStep(int index) {
    if (_stepCtrls.length <= 1) return;
    setState(() {
      final removed = _stepCtrls.removeAt(index);
      removed.dispose();
    });
  }

  /// Agrega un bloque vacío de pregunta frecuente (pregunta + respuesta).
  void _addFaq() {
    setState(() => _faqEntries.add(_FaqEntry()));
  }

  /// Elimina una pregunta frecuente por índice liberando sus controladores.
  void _removeFaq(int index) {
    setState(() {
      final removed = _faqEntries.removeAt(index);
      removed.dispose();
    });
  }

  /// Valida el formulario y persiste la guía mediante POST o PUT en /api/module-helps.
  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final steps = _stepCtrls
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    if (steps.isEmpty) {
      _showSnackbar('Debes ingresar al menos un paso de ayuda.', isError: true);
      return;
    }

    final faqs = _faqEntries
        .map(
          (f) => {
            'question': f.questionCtrl.text.trim(),
            'answer': f.answerCtrl.text.trim(),
          },
        )
        .where((m) => m['question']!.isNotEmpty && m['answer']!.isNotEmpty)
        .toList();

    final payload = <String, dynamic>{
      'moduleKey': _keyCtrl.text.trim().toLowerCase(),
      'title': _titleCtrl.text.trim(),
      'stepsJson': steps,
      'faqJson': faqs.isEmpty ? null : faqs,
      'videoUrl': _videoCtrl.text.trim().isEmpty
          ? null
          : _videoCtrl.text.trim(),
    };

    setState(() => _isSaving = true);
    try {
      if (widget.existingHelp == null) {
        await _api.post(ApiConstants.moduleHelps, payload);
      } else {
        await _api.put(
          '${ApiConstants.moduleHelps}/${widget.existingHelp!['id']}',
          payload,
        );
      }

      if (!mounted) return;
      _showSnackbar('Guía guardada correctamente.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      _showSnackbar(e.toString().replaceAll('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Muestra SnackBar flotante de confirmación o error.
  void _showSnackbar(String msg, {bool isError = false}) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: isError ? colors.errorColor : colors.successColor,
      ),
    );
  }

  /// Construye el formulario dinámico de guía de ayuda con chips de claves sugeridas.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    final isEditing = widget.existingHelp != null;

    return MasterLayout(
      title: isEditing ? 'Editar Guía de Ayuda' : 'Nueva Guía de Ayuda',
      mode: PageMode.form,
      onSave: _save,
      isSaving: _isSaving,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppTextField(
                controller: _keyCtrl,
                label: 'Clave Técnica del Módulo (snake_case) *',
                prefixIcon: Icons.vpn_key_outlined,
                validator: (v) {
                  final clean = (v ?? '').trim().toLowerCase();
                  if (clean.isEmpty) return 'La clave es obligatoria.';
                  if (!_snakeCaseRegex.hasMatch(clean)) {
                    return 'Usa solo minúsculas, números y guion bajo (ej. members_list).';
                  }
                  return null;
                },
              ),
              if (!isEditing) ...[
                Text(
                  'Claves sugeridas de pantallas:',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.text.withValues(alpha: 0.65),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _suggestedModuleKeys
                      .map(
                        (k) => ActionChip(
                          label: Text(
                            k,
                            style: TextStyle(color: colors.text, fontSize: 11),
                          ),
                          backgroundColor: colors.cardBackground,
                          side: BorderSide(color: colors.cardBorder),
                          onPressed: () => setState(() => _keyCtrl.text = k),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 16),
              ],
              AppTextField(
                controller: _titleCtrl,
                label: 'Título visible de la guía *',
                prefixIcon: Icons.title,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'El título es obligatorio.'
                    : null,
              ),
              AppTextField(
                controller: _videoCtrl,
                label: 'URL de Video Tutorial (Opcional, https://...)',
                prefixIcon: Icons.play_circle_outline,
                keyboardType: TextInputType.url,
                validator: (v) {
                  final clean = (v ?? '').trim();
                  if (clean.isEmpty) return null;
                  final uri = Uri.tryParse(clean);
                  if (uri == null ||
                      (!uri.isScheme('https') && !uri.isScheme('http'))) {
                    return 'Ingresa una URL válida http:// o https://.';
                  }
                  return null;
                },
              ),
              const Divider(height: 28),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Pasos Rápidos *',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colors.text,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _addStep,
                    icon: Icon(Icons.add, color: colors.iconBackground),
                    label: Text(
                      'Agregar paso',
                      style: TextStyle(color: colors.iconBackground),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ..._stepCtrls.asMap().entries.map((entry) {
                final idx = entry.key;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: AppTextField(
                          controller: entry.value,
                          label: 'Paso ${idx + 1}',
                          prefixIcon: Icons.looks_one_outlined,
                          maxLines: 2,
                        ),
                      ),
                      if (_stepCtrls.length > 1)
                        IconButton(
                          tooltip: 'Quitar paso',
                          icon: Icon(
                            Icons.delete_outline,
                            color: colors.errorColor,
                          ),
                          onPressed: () => _removeStep(idx),
                        ),
                    ],
                  ),
                );
              }),
              const Divider(height: 28),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Preguntas Frecuentes (Opcional)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colors.text,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _addFaq,
                    icon: Icon(Icons.add, color: colors.iconBackground),
                    label: Text(
                      'Agregar FAQ',
                      style: TextStyle(color: colors.iconBackground),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ..._faqEntries.asMap().entries.map((entry) {
                final idx = entry.key;
                final faq = entry.value;
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  color: colors.cardBackground,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: colors.cardBorder),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Pregunta #${idx + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: colors.text,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Quitar pregunta',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.close,
                                size: 18,
                                color: colors.errorColor,
                              ),
                              onPressed: () => _removeFaq(idx),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        AppTextField(
                          controller: faq.questionCtrl,
                          label: 'Pregunta',
                          prefixIcon: Icons.help_outline,
                        ),
                        AppTextField(
                          controller: faq.answerCtrl,
                          label: 'Respuesta',
                          prefixIcon: Icons.chat_bubble_outline,
                          maxLines: 3,
                        ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ),
    );
  }
}
