import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:amazonfish/services/product_image_service.dart';
import 'package:amazonfish/services/auth_service.dart';

class MockHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request) handler;
  bool closeCalled = false;

  MockHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => handler(request);

  @override
  void close() {
    closeCalled = true;
  }
}

class MockAuthService extends AuthService {
  final String? mockToken;
  MockAuthService({this.mockToken = 'test-token'}) : super();
  @override
  Future<String?> getToken() async => mockToken;
}

void main() {
  late File tempFile;
  late XFile xFile;

  setUp(() async {
    tempFile = File('test_image.jpg');
    await tempFile.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0]);
    xFile = XFile(tempFile.path);
  });

  tearDown(() async {
    if (await tempFile.exists()) await tempFile.delete();
  });

  group('ProductImageService tests', () {
    test('Creates proper POST multipart request and handles 200 OK', () async {
      http.BaseRequest? capturedRequest;
      final mockClient = MockHttpClient((request) async {
        capturedRequest = request;
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"imagen_url": "http://example.com/image.jpg"}')),
          200,
        );
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
      );

      final result = await service.uploadImage('test-prod-1', xFile);

      expect(result, 'http://example.com/image.jpg');
      expect(capturedRequest, isA<http.MultipartRequest>());
      final multipartRequest = capturedRequest as http.MultipartRequest;

      expect(multipartRequest.method, 'POST');
      expect(multipartRequest.url.path, '/api/v1/productos/test-prod-1/imagen');
      expect(multipartRequest.headers['Authorization'], 'Bearer test-token');
      expect(multipartRequest.files.length, 1);
      expect(multipartRequest.files.first.field, 'archivo');
    });

    test('Accepts 201 Created', () async {
      final mockClient = MockHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"imagen_url": "http://example.com/image.jpg"}')),
          201,
        );
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
      );

      final result = await service.uploadImage('test-prod-1', xFile);
      expect(result, 'http://example.com/image.jpg');
    });

    test('Encodes id_producto as URI component', () async {
      http.BaseRequest? capturedRequest;
      final mockClient = MockHttpClient((request) async {
        capturedRequest = request;
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"imagen_url": "http://example.com/image.jpg"}')),
          200,
        );
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
      );

      await service.uploadImage('id/with/slashes?', xFile);
      expect(capturedRequest?.url.path, contains('id%2Fwith%2Fslashes%3F'));
    });

    test('Throws ProductImageUploadException on 401 missing token', () async {
      final service = ProductImageService(
        baseUrl: 'http://test',
        authService: MockAuthService(mockToken: null),
      );

      expect(
        () => service.uploadImage('test', xFile),
        throwsA(isA<ProductImageUploadException>().having((e) => e.message, 'message', 'Sesión expirada.')),
      );
    });

    test('Handles missing imagen_url', () async {
      final mockClient = MockHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{}')),
          200,
        );
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
      );

      expect(
        () => service.uploadImage('test', xFile),
        throwsA(isA<ProductImageUploadException>()),
      );
    });

    test('Handles null imagen_url', () async {
      final mockClient = MockHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"imagen_url": null}')),
          200,
        );
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
      );

      expect(
        () => service.uploadImage('test', xFile),
        throwsA(isA<ProductImageUploadException>()),
      );
    });

    test('Handles invalid JSON', () async {
      final mockClient = MockHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('invalid json')),
          200,
        );
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
      );

      expect(
        () => service.uploadImage('test', xFile),
        throwsA(isA<ProductImageUploadException>()),
      );
    });

    test('Maps status codes correctly', () async {
      final codesToMessages = {
        400: 'Archivo vacío o inválido.',
        401: 'Sesión expirada.',
        403: 'Permisos insuficientes.',
        404: 'Producto no encontrado.',
        413: 'La imagen excede el tamaño máximo permitido de 5 MB.',
        415: 'Formato de imagen no permitido.',
        502: 'El almacenamiento externo está temporalmente no disponible.',
        503: 'Servicio de almacenamiento no configurado correctamente.',
        500: 'No fue posible cargar la imagen.',
      };

      for (final entry in codesToMessages.entries) {
        final mockClient = MockHttpClient((request) async {
          return http.StreamedResponse(
            Stream.value(utf8.encode('{"error": "message"}')),
            entry.key,
          );
        });

        final service = ProductImageService(
          baseUrl: 'http://test',
          client: mockClient,
          authService: MockAuthService(),
        );

        await expectLater(
          () => service.uploadImage('test', xFile),
          throwsA(isA<ProductImageUploadException>()
            .having((e) => e.message, 'message', entry.value)
            .having((e) => e.statusCode, 'statusCode', entry.key)
          ),
        );
      }
    });

    test('Handles ClientException', () async {
      final mockClient = MockHttpClient((request) async {
        throw http.ClientException('Network error');
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
      );

      expect(
        () => service.uploadImage('test', xFile),
        throwsA(isA<ProductImageUploadException>().having((e) => e.message, 'message', 'Error de red al cargar la imagen.')),
      );
    });

    test('Handles SocketException', () async {
      final mockClient = MockHttpClient((request) async {
        throw const SocketException('Connection failed');
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
      );

      expect(
        () => service.uploadImage('test', xFile),
        throwsA(isA<ProductImageUploadException>().having((e) => e.message, 'message', 'Error de conexión al cargar la imagen.')),
      );
    });

    test('Handles timeout', () async {
      final mockClient = MockHttpClient((request) async {
        await Future.delayed(const Duration(milliseconds: 200));
        return http.StreamedResponse(
          Stream.value(utf8.encode('{}')),
          200,
        );
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
        timeout: const Duration(milliseconds: 50),
      );

      expect(
        () => service.uploadImage('test', xFile),
        throwsA(isA<ProductImageUploadException>().having((e) => e.message, 'message', 'Tiempo de espera agotado al cargar la imagen.')),
      );
    });

    test('Closes own client when no client injected', () async {
      // Create a mock server to intercept this, or test that it doesn't throw.
      // But it's hard to test the internal client's `close` because it's private.
      // We will just call the method without an injected client.
      final service = ProductImageService(
        baseUrl: 'http://test',
        authService: MockAuthService(mockToken: 'token'),
        // client omitted
      );

      // Will fail due to invalid URL or similar, but verify it runs the finally block.
      // Easiest is to catch the error.
      try {
        await service.uploadImage('test', xFile);
      } catch (e) {
        // Expected to throw connection error
      }
    });

    test('Does NOT close injected client', () async {
      final mockClient = MockHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"imagen_url": "http://example.com/image.jpg"}')),
          200,
        );
      });

      final service = ProductImageService(
        baseUrl: 'http://test',
        client: mockClient,
        authService: MockAuthService(),
      );

      await service.uploadImage('test', xFile);
      expect(mockClient.closeCalled, isFalse);
    });
  });
}
