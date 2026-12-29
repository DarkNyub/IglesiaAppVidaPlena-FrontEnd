import 'dart:convert';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import '../../../core/user_session.dart';
import '../../../data/services/api_service.dart';

/// Widget reutilizable de imagen remota con caché en disco y autenticación JWT automática para Cloudflare R2 privado.
/// Resuelve rutas relativas del backend y degrada limpiamente al fallback ante ausencia de red o imagen nula.
class AppNetworkImage extends StatelessWidget {
  final String? imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget fallback;
  final BorderRadius? borderRadius;

  /// Inicializa el visor de imagen remota con soporte de caché y cabeceras privadas de sesión.
  const AppNetworkImage({
    super.key,
    required this.imageUrl,
    required this.fallback,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  /// Resuelve la URL final, agrega Authorization Bearer si es recurso privado y renderiza con caché local.
  @override
  Widget build(BuildContext context) {
    final resolvedUrl = ApiService.resolveMediaUrl(imageUrl);
    if (resolvedUrl == null || resolvedUrl.isEmpty) {
      return SizedBox(width: width, height: height, child: fallback);
    }

    final token = UserSession().currentUser?.token ?? '';
    final headers =
        ApiService.isPrivateMediaUrl(resolvedUrl) && token.isNotEmpty
        ? {'Authorization': 'Bearer $token'}
        : null;

    Widget image = CachedNetworkImage(
      imageUrl: resolvedUrl,
      httpHeaders: headers,
      width: width,
      height: height,
      fit: fit,
      placeholder: (_, _) => SizedBox(
        width: width,
        height: height,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ),
      errorWidget: (_, _, _) =>
          SizedBox(width: width, height: height, child: fallback),
    );

    if (borderRadius != null) {
      image = ClipRRect(borderRadius: borderRadius!, child: image);
    }

    return image;
  }
}

/// Utilidad estática para comprimir y redimensionar fotos locales antes de enviarlas en Base64 al backend R2.
/// Reduce el peso de avatares (<50 KB a 400x400 px) y evidencias para ahorrar datos móviles y cuota de almacenamiento.
class ImageCompressionHelper {
  /// Comprime una imagen local al tamaño máximo indicado y la retorna codificada en Base64.
  /// Conserva formato PNG cuando se solicita transparencia (logos) y usa fallback seguro en plataformas sin codec nativo.
  static Future<String> compressToBase64(
    File file, {
    int maxWidth = 400,
    int maxHeight = 400,
    int quality = 75,
    bool preservePngTransparency = false,
  }) async {
    try {
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        final compressed = await FlutterImageCompress.compressWithFile(
          file.absolute.path,
          minWidth: maxWidth,
          minHeight: maxHeight,
          quality: quality,
          format: preservePngTransparency
              ? CompressFormat.png
              : CompressFormat.jpeg,
        );

        if (compressed != null && compressed.isNotEmpty) {
          return base64Encode(compressed);
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Compresión nativa omitida, usando bytes originales: $e');
      }
    }

    final rawBytes = await file.readAsBytes();
    return base64Encode(rawBytes);
  }
}
