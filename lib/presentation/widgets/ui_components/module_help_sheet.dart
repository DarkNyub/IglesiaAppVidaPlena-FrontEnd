import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/app_theme_colors.dart';
import '../../../core/constants/api_constants.dart';
import '../../../data/services/api_service.dart';

/// Modal inferior reutilizable que consulta y renderiza la guía visual de un módulo desde PostgreSQL.
/// Mantiene caché ligero en memoria por clave técnica y muestra pasos numerados, FAQ en acordeón y enlace de video.
class ModuleHelpSheet extends StatefulWidget {
  final String moduleKey;

  /// Inicializa el visor de ayuda para la clave técnica del módulo solicitado.
  const ModuleHelpSheet({super.key, required this.moduleKey});

  static final Map<String, Map<String, dynamic>> _sessionCache = {};

  /// Abre el BottomSheet de ayuda rápida para el moduleKey indicado.
  static Future<void> show(BuildContext context, String moduleKey) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ModuleHelpSheet(moduleKey: moduleKey),
    );
  }

  /// Limpia la caché en memoria de guías (invocado al guardar o editar una guía desde administración).
  static void clearCache([String? moduleKey]) {
    if (moduleKey == null) {
      _sessionCache.clear();
    } else {
      _sessionCache.remove(moduleKey.trim().toLowerCase());
    }
  }

  /// Convierte stepsJson (List o String JSON) en una lista limpia de pasos de texto no vacíos.
  static List<String> parseSteps(dynamic raw) {
    dynamic decoded = raw;
    if (decoded is String && decoded.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {
        return [];
      }
    }
    if (decoded is! List) return [];
    return decoded
        .map((e) => e?.toString().trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// Convierte faqJson (List o String JSON) en pares estructurados {question, answer}.
  static List<Map<String, String>> parseFaqs(dynamic raw) {
    dynamic decoded = raw;
    if (decoded is String && decoded.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {
        return [];
      }
    }
    if (decoded is! List) return [];

    final List<Map<String, String>> result = [];
    for (final item in decoded) {
      if (item is Map) {
        final q = (item['question'] ?? '').toString().trim();
        final a = (item['answer'] ?? '').toString().trim();
        if (q.isNotEmpty && a.isNotEmpty) {
          result.add({'question': q, 'answer': a});
        }
      }
    }
    return result;
  }

  @override
  State<ModuleHelpSheet> createState() => _ModuleHelpSheetState();
}

class _ModuleHelpSheetState extends State<ModuleHelpSheet> {
  final ApiService _api = ApiService();

  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _helpData;

  /// Carga la guía desde la caché de sesión o consulta GET /api/module-helps/by-key/{moduleKey}.
  @override
  void initState() {
    super.initState();
    _loadHelp();
  }

  /// Obtiene la guía del servidor actualizando la caché local en memoria.
  Future<void> _loadHelp({bool forceRefresh = false}) async {
    final normalizedKey = widget.moduleKey.trim().toLowerCase();

    if (!forceRefresh &&
        ModuleHelpSheet._sessionCache.containsKey(normalizedKey)) {
      setState(() {
        _helpData = ModuleHelpSheet._sessionCache[normalizedKey];
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await _api.get(
        ApiConstants.moduleHelpByKey(normalizedKey),
      );
      if (!mounted) return;

      if (response is Map) {
        final parsed = Map<String, dynamic>.from(response);
        ModuleHelpSheet._sessionCache[normalizedKey] = parsed;
        setState(() {
          _helpData = parsed;
          _isLoading = false;
        });
      } else {
        setState(() {
          _errorMessage = 'Aún no hay una guía configurada para esta pantalla.';
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      final cleanMsg = e.toString().replaceAll('Exception: ', '').trim();
      setState(() {
        _errorMessage = cleanMsg.isNotEmpty
            ? cleanMsg
            : 'Aún no existe una guía disponible para este módulo.';
        _isLoading = false;
      });
    }
  }

  /// Copia el enlace del video tutorial al portapapeles para abrirlo desde el navegador o YouTube.
  void _copyVideoUrl(String url, AppThemeColors colors) {
    Clipboard.setData(ClipboardData(text: url));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Enlace del video copiado al portapapeles.',
          style: TextStyle(color: Colors.white),
        ),
        backgroundColor: colors.successColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Construye el modal desplazable con pasos numerados, FAQ expandibles y bloque opcional de video.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppThemeColors>()!;

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (_, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            children: [
              Container(
                width: 42,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: colors.cardBorder,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.help_outline, color: colors.iconBackground),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      (_helpData?['title'] ?? 'Ayuda Rápida').toString(),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: colors.text,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Recargar guía',
                    icon: Icon(
                      Icons.refresh,
                      size: 20,
                      color: colors.text.withValues(alpha: 0.7),
                    ),
                    onPressed: _isLoading
                        ? null
                        : () => _loadHelp(forceRefresh: true),
                  ),
                ],
              ),
              Divider(color: colors.cardBorder, height: 18),
              Expanded(
                child: _isLoading
                    ? Center(
                        child: CircularProgressIndicator(
                          color: colors.iconBackground,
                        ),
                      )
                    : _errorMessage != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.menu_book_outlined,
                                size: 52,
                                color: colors.text.withValues(alpha: 0.35),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _errorMessage!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: colors.text.withValues(alpha: 0.75),
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _buildHelpBody(scrollController, colors),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Renderiza el contenido de pasos, preguntas frecuentes y video tutorial desde la guía cargada.
  Widget _buildHelpBody(
    ScrollController scrollController,
    AppThemeColors colors,
  ) {
    final steps = ModuleHelpSheet.parseSteps(_helpData?['stepsJson']);
    final faqs = ModuleHelpSheet.parseFaqs(_helpData?['faqJson']);
    final videoUrl = (_helpData?['videoUrl'] ?? '').toString().trim();

    return ListView(
      controller: scrollController,
      children: [
        if (steps.isNotEmpty) ...[
          Text(
            'Pasos rápidos',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: colors.iconBackground,
            ),
          ),
          const SizedBox(height: 10),
          ...steps.asMap().entries.map((entry) {
            final idx = entry.key + 1;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.iconBackground,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$idx',
                      style: TextStyle(
                        color: colors.iconColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        entry.value,
                        style: TextStyle(color: colors.text, fontSize: 14),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
        if (faqs.isNotEmpty) ...[
          const SizedBox(height: 12),
          Divider(color: colors.cardBorder),
          const SizedBox(height: 8),
          Text(
            'Preguntas frecuentes',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: colors.iconBackground,
            ),
          ),
          const SizedBox(height: 6),
          ...faqs.map(
            (faq) => Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              color: colors.inputBackground,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: colors.cardBorder),
              ),
              child: ExpansionTile(
                title: Text(
                  faq['question']!,
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      faq['answer']!,
                      style: TextStyle(
                        color: colors.text.withValues(alpha: 0.82),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (videoUrl.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.infoColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colors.infoColor.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.play_circle_outline, color: colors.infoColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Video tutorial corto',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: colors.text,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        videoUrl,
                        style: TextStyle(
                          color: colors.text.withValues(alpha: 0.7),
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _copyVideoUrl(videoUrl, colors),
                  icon: Icon(Icons.copy, size: 16, color: colors.infoColor),
                  label: Text(
                    'Copiar',
                    style: TextStyle(color: colors.infoColor),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
