import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'auth_service.dart';

/// Exception thrown when an image upload fails.
class ProductImageUploadException implements Exception {
  final String message;
  final int? statusCode;

  ProductImageUploadException(this.message, [this.statusCode]);

  @override
  String toString() => message;
}

/// Handles uploading product images via the backend multipart endpoint.
///
/// The backend is the sole intermediary with Supabase Storage.
/// Flutter never communicates directly with Supabase.
class ProductImageService {
  final String _baseUrl;
  final http.Client? _injectedClient;
  final AuthService _authService;
  final Duration _timeout;

  /// Creates a [ProductImageService].
  ///
  /// If [client] is provided (for tests), it will be used and NOT closed
  /// by this service. If omitted, an internal client is created per call
  /// and closed in [finally].
  ProductImageService({
    String? baseUrl,
    http.Client? client,
    AuthService? authService,
    Duration? timeout,
  })  : _baseUrl = _normalizeBaseUrl(
            baseUrl ??
                const String.fromEnvironment('API_BASE_URL',
                    defaultValue: 'https://amazonfish-backend.onrender.com')),
        _injectedClient = client,
        _authService = authService ?? AuthService(),
        _timeout = timeout ?? const Duration(seconds: 30);

  static String _normalizeBaseUrl(String url) {
    // Remove trailing slashes
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// Uploads an image for the given [productId].
  ///
  /// Returns the public URL of the uploaded image on success.
  /// Throws [ProductImageUploadException] on any failure.
  Future<String> uploadImage(String productId, XFile imageFile) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      throw ProductImageUploadException('Sesión expirada.', 401);
    }

    final encodedId = Uri.encodeComponent(productId);
    final uri = Uri.parse('$_baseUrl/api/v1/productos/$encodedId/imagen');

    final bool ownsClient = _injectedClient == null;
    final http.Client client = _injectedClient ?? http.Client();

    try {
      final request = http.MultipartRequest('POST', uri)
        ..headers['Authorization'] = 'Bearer $token'
        ..files
            .add(await http.MultipartFile.fromPath('archivo', imageFile.path));

      final http.StreamedResponse streamedResponse;
      try {
        streamedResponse = await client.send(request).timeout(_timeout);
      } on TimeoutException {
        throw ProductImageUploadException(
            'Tiempo de espera agotado al cargar la imagen.', null);
      }

      final response = await http.Response.fromStream(streamedResponse);
      final statusCode = response.statusCode;

      if (statusCode == 200 || statusCode == 201) {
        return _parseSuccessResponse(response);
      }

      _throwForStatusCode(statusCode);
    } on ProductImageUploadException {
      rethrow;
    } on SocketException {
      throw ProductImageUploadException(
          'Error de conexión al cargar la imagen.', null);
    } on http.ClientException {
      throw ProductImageUploadException(
          'Error de red al cargar la imagen.', null);
    } catch (_) {
      throw ProductImageUploadException(
          'No fue posible cargar la imagen.', null);
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  /// Parses a successful response, validating JSON structure and imagen_url.
  String _parseSuccessResponse(http.Response response) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw ProductImageUploadException(
          'No fue posible confirmar la carga de la imagen.', null);
    }

    if (decoded is! Map<String, dynamic>) {
      throw ProductImageUploadException(
          'No fue posible confirmar la carga de la imagen.', null);
    }

    final dynamic url = decoded['imagen_url'];
    if (url is! String || url.isEmpty) {
      throw ProductImageUploadException(
          'No fue posible confirmar la carga de la imagen.', null);
    }

    return url;
  }

  /// Maps HTTP status codes to user-friendly exceptions.
  Never _throwForStatusCode(int statusCode) {
    switch (statusCode) {
      case 400:
        throw ProductImageUploadException(
            'Archivo vacío o inválido.', statusCode);
      case 401:
        throw ProductImageUploadException('Sesión expirada.', statusCode);
      case 403:
        throw ProductImageUploadException(
            'Permisos insuficientes.', statusCode);
      case 404:
        throw ProductImageUploadException(
            'Producto no encontrado.', statusCode);
      case 413:
        throw ProductImageUploadException(
            'La imagen excede el tamaño máximo permitido de 5 MB.', statusCode);
      case 415:
        throw ProductImageUploadException(
            'Formato de imagen no permitido.', statusCode);
      case 502:
        throw ProductImageUploadException(
            'El almacenamiento externo está temporalmente no disponible.',
            statusCode);
      case 503:
        throw ProductImageUploadException(
            'Servicio de almacenamiento no configurado correctamente.',
            statusCode);
      default:
        throw ProductImageUploadException(
            'No fue posible cargar la imagen.', statusCode);
    }
  }
}
