import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'auth_service.dart';
import 'product_image_service.dart';

/// Exception for product create/update failures.
class ProductMutationException implements Exception {
  final String message;

  ProductMutationException(this.message);

  @override
  String toString() => message;
}

/// Describes the outcome of a product mutation (create or update).
enum MutationOutcome {
  /// Product created/updated successfully, no image involved.
  success,

  /// Product created/updated and image uploaded successfully.
  successWithImage,

  /// Product created/updated but image upload failed.
  partialImageFailed,

  /// Product may have been created but response lacked id_producto.
  createdButUnconfirmed,
}

/// Result of a product mutation operation.
class MutationResult {
  final MutationOutcome outcome;
  final String message;

  const MutationResult({required this.outcome, required this.message});
}

/// Orchestrates product creation and update, including optional image upload.
///
/// Designed for testability: accepts injected [http.Client],
/// [AuthService], and [ProductImageService].
class ProductMutationService {
  final String _baseUrl;
  final http.Client _client;
  final AuthService _authService;
  final ProductImageService _imageService;
  final bool _ownsClient;

  ProductMutationService({
    String? baseUrl,
    http.Client? client,
    AuthService? authService,
    ProductImageService? imageService,
  })  : _baseUrl = _normalizeBaseUrl(
            baseUrl ??
                const String.fromEnvironment('API_BASE_URL',
                    defaultValue: 'https://amazonfish-backend.onrender.com')),
        _client = client ?? http.Client(),
        _ownsClient = client == null,
        _authService = authService ?? AuthService(),
        _imageService = imageService ?? ProductImageService();

  static String _normalizeBaseUrl(String url) {
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// Creates a product, optionally uploading an image afterwards.
  ///
  /// [tipoProducto] is used as the endpoint path segment.
  /// [payload] is the JSON body for the POST request.
  /// [image] is an optional image file to upload after creation.
  ///
  /// Never sends `imagen_url` in the JSON payload.
  Future<MutationResult> createProduct({
    required String tipoProducto,
    required Map<String, dynamic> payload,
    XFile? image,
  }) async {
    final sanitized = Map<String, dynamic>.from(payload);
    sanitized.remove('imagen_url');

    final headers = await _buildHeaders();
    final encodedTipo = Uri.encodeComponent(tipoProducto);
    final uri = Uri.parse('$_baseUrl/api/v1/productos/$encodedTipo');

    final http.Response response;
    try {
      response = await _client
          .post(uri, headers: headers, body: jsonEncode(sanitized))
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw ProductMutationException(
          'No fue posible crear el producto. Tiempo de espera agotado.');
    } on SocketException {
      throw ProductMutationException(
          'No fue posible crear el producto. Error de conexión.');
    } on http.ClientException {
      throw ProductMutationException(
          'No fue posible crear el producto. Error de red.');
    }

    if (response.statusCode != 201) {
      final detail = _extractDetail(response);
      throw ProductMutationException(
          detail ?? 'No fue posible crear el producto. Revise los datos e inténtelo nuevamente.');
    }

    // Extract product ID from response
    final String? productId = _extractProductId(response);
    if (productId == null || productId.isEmpty) {
      return const MutationResult(
        outcome: MutationOutcome.createdButUnconfirmed,
        message:
            'El producto pudo haberse creado, pero no fue posible confirmar su identificador. Recargue el inventario antes de intentarlo nuevamente.',
      );
    }

    if (image == null) {
      return const MutationResult(
        outcome: MutationOutcome.success,
        message: 'Producto creado correctamente.',
      );
    }

    // Attempt image upload
    try {
      await _imageService.uploadImage(productId, image);
      return const MutationResult(
        outcome: MutationOutcome.successWithImage,
        message: 'Producto e imagen creados correctamente.',
      );
    } catch (_) {
      return const MutationResult(
        outcome: MutationOutcome.partialImageFailed,
        message:
            'El producto fue creado, pero no fue posible cargar su imagen. Puede intentarlo nuevamente desde Editar.',
      );
    }
  }

  /// Updates a product, optionally replacing its image afterwards.
  ///
  /// [productId] identifies the product to update.
  /// [payload] is the JSON body for the PUT request.
  /// [image] is an optional new image to upload after updating.
  ///
  /// Never sends `imagen_url` in the JSON payload.
  Future<MutationResult> updateProduct({
    required String productId,
    required Map<String, dynamic> payload,
    XFile? image,
  }) async {
    final sanitized = Map<String, dynamic>.from(payload);
    sanitized.remove('imagen_url');

    final headers = await _buildHeaders();
    final encodedId = Uri.encodeComponent(productId);
    final uri = Uri.parse('$_baseUrl/api/v1/productos/$encodedId');

    final http.Response response;
    try {
      response = await _client
          .put(uri, headers: headers, body: jsonEncode(sanitized))
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw ProductMutationException(
          'No fue posible actualizar el producto. Tiempo de espera agotado.');
    } on SocketException {
      throw ProductMutationException(
          'No fue posible actualizar el producto. Error de conexión.');
    } on http.ClientException {
      throw ProductMutationException(
          'No fue posible actualizar el producto. Error de red.');
    }

    if (response.statusCode != 200) {
      final detail = _extractDetail(response);
      throw ProductMutationException(
          detail ?? 'No fue posible actualizar el producto.');
    }

    if (image == null) {
      return const MutationResult(
        outcome: MutationOutcome.success,
        message: 'Producto actualizado correctamente.',
      );
    }

    // Attempt image replacement
    try {
      await _imageService.uploadImage(productId, image);
      return const MutationResult(
        outcome: MutationOutcome.successWithImage,
        message: 'Producto e imagen actualizados correctamente.',
      );
    } catch (_) {
      return const MutationResult(
        outcome: MutationOutcome.partialImageFailed,
        message:
            'Los datos fueron actualizados, pero no fue posible reemplazar la imagen.',
      );
    }
  }

  /// Builds the Authorization + Content-Type headers.
  Future<Map<String, String>> _buildHeaders() async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      throw ProductMutationException('Sesión expirada.');
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  /// Safely extracts `detail` from an error response body.
  String? _extractDetail(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'];
        if (detail is String && detail.isNotEmpty) {
          return detail;
        }
      }
    } catch (_) {
      // Response is not valid JSON; return null.
    }
    return null;
  }

  /// Safely extracts `id_producto` from a creation response.
  String? _extractProductId(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final id = decoded['id_producto'];
        if (id != null) return id.toString();
      }
    } catch (_) {
      // Response is not valid JSON.
    }
    return null;
  }

  /// Closes the internal HTTP client if this service owns it.
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
