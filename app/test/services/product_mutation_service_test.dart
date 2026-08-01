import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:amazonfish/services/product_mutation_service.dart';
import 'package:amazonfish/services/auth_service.dart';
import 'package:amazonfish/services/product_image_service.dart';

class MockAuthService extends AuthService {
  final String? mockToken;
  MockAuthService({this.mockToken = 'test-token'}) : super();
  @override
  Future<String?> getToken() async => mockToken;
}

class MockProductImageService extends ProductImageService {
  bool uploadCalled = false;
  String? lastProductId;
  bool shouldFail = false;

  MockProductImageService() : super(
    baseUrl: 'http://test',
    client: http.Client(),
    authService: MockAuthService()
  );

  @override
  Future<String> uploadImage(String productId, XFile imageFile) async {
    uploadCalled = true;
    lastProductId = productId;
    if (shouldFail) throw ProductImageUploadException('Upload failed');
    return 'http://example.com/image.jpg';
  }
}

class MockMutationHttpClient extends http.BaseClient {
  int? statusCode;
  String responseBody;
  http.BaseRequest? lastRequest;
  bool throwTimeout = false;
  bool throwSocket = false;
  bool throwClient = false;

  MockMutationHttpClient({this.statusCode = 201, this.responseBody = '{}'});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    lastRequest = request;
    if (throwTimeout) throw TimeoutException('Timeout');
    if (throwSocket) throw const SocketException('Socket');
    if (throwClient) throw http.ClientException('Client');
    return http.StreamedResponse(
      Stream.value(utf8.encode(responseBody)),
      statusCode!,
    );
  }
}

void main() {
  late XFile xFile;
  late File tempFile;

  setUp(() async {
    tempFile = File('test_image.jpg');
    await tempFile.writeAsBytes([0xFF, 0xD8]);
    xFile = XFile(tempFile.path);
  });

  tearDown(() async {
    if (await tempFile.exists()) await tempFile.delete();
  });

  group('ProductMutationService createProduct', () {
    test('without image doesn\'t call image service', () async {
      final mockClient = MockMutationHttpClient(statusCode: 201, responseBody: '{"id_producto": "test-id"}');
      final mockImageService = MockProductImageService();
      final service = ProductMutationService(
        client: mockClient,
        authService: MockAuthService(),
        imageService: mockImageService,
      );

      final result = await service.createProduct(tipoProducto: 'pez', payload: {'name': 'test'});
      expect(result.outcome, MutationOutcome.success);
      expect(mockImageService.uploadCalled, isFalse);
    });

    test('with image calls it after POST 201', () async {
      final mockClient = MockMutationHttpClient(statusCode: 201, responseBody: '{"id_producto": "test-id"}');
      final mockImageService = MockProductImageService();
      final service = ProductMutationService(
        client: mockClient,
        authService: MockAuthService(),
        imageService: mockImageService,
      );

      final result = await service.createProduct(tipoProducto: 'pez', payload: {'name': 'test'}, image: xFile);
      expect(result.outcome, MutationOutcome.successWithImage);
      expect(mockImageService.uploadCalled, isTrue);
      expect(mockImageService.lastProductId, 'test-id');
    });

    test('POST failure throws ProductMutationException', () async {
      final mockClient = MockMutationHttpClient(statusCode: 400, responseBody: '{"detail": "Bad request"}');
      final service = ProductMutationService(client: mockClient, authService: MockAuthService());

      expect(
        () => service.createProduct(tipoProducto: 'pez', payload: {}),
        throwsA(isA<ProductMutationException>().having((e) => e.message, 'message', 'Bad request')),
      );
    });

    test('POST failure doesn\'t call image service', () async {
      final mockClient = MockMutationHttpClient(statusCode: 400, responseBody: '{}');
      final mockImageService = MockProductImageService();
      final service = ProductMutationService(
        client: mockClient,
        authService: MockAuthService(),
        imageService: mockImageService,
      );

      try {
        await service.createProduct(tipoProducto: 'pez', payload: {}, image: xFile);
      } catch (_) {}

      expect(mockImageService.uploadCalled, isFalse);
    });

    test('image failure returns partialImageFailed outcome', () async {
      final mockClient = MockMutationHttpClient(statusCode: 201, responseBody: '{"id_producto": "test-id"}');
      final mockImageService = MockProductImageService()..shouldFail = true;
      final service = ProductMutationService(
        client: mockClient,
        authService: MockAuthService(),
        imageService: mockImageService,
      );

      final result = await service.createProduct(tipoProducto: 'pez', payload: {}, image: xFile);
      expect(result.outcome, MutationOutcome.partialImageFailed);
    });

    test('removes imagen_url from payload', () async {
      final mockClient = MockMutationHttpClient(statusCode: 201, responseBody: '{"id_producto": "test-id"}');
      final service = ProductMutationService(client: mockClient, authService: MockAuthService());

      await service.createProduct(tipoProducto: 'pez', payload: {'name': 'test', 'imagen_url': 'http://url.com'});

      final reqBody = await mockClient.lastRequest!.finalize().bytesToString();
      expect(reqBody, isNot(contains('imagen_url')));
    });

    test('201 without id_producto returns createdButUnconfirmed', () async {
      final mockClient = MockMutationHttpClient(statusCode: 201, responseBody: '{}');
      final service = ProductMutationService(client: mockClient, authService: MockAuthService());

      final result = await service.createProduct(tipoProducto: 'pez', payload: {});
      expect(result.outcome, MutationOutcome.createdButUnconfirmed);
    });
  });

  group('ProductMutationService updateProduct', () {
    test('without image, success', () async {
      final mockClient = MockMutationHttpClient(statusCode: 200, responseBody: '{}');
      final mockImageService = MockProductImageService();
      final service = ProductMutationService(
        client: mockClient,
        authService: MockAuthService(),
        imageService: mockImageService,
      );

      final result = await service.updateProduct(productId: 'test-id', payload: {});
      expect(result.outcome, MutationOutcome.success);
      expect(mockImageService.uploadCalled, isFalse);
    });

    test('with image calls after PUT 200', () async {
      final mockClient = MockMutationHttpClient(statusCode: 200, responseBody: '{}');
      final mockImageService = MockProductImageService();
      final service = ProductMutationService(
        client: mockClient,
        authService: MockAuthService(),
        imageService: mockImageService,
      );

      final result = await service.updateProduct(productId: 'test-id', payload: {}, image: xFile);
      expect(result.outcome, MutationOutcome.successWithImage);
      expect(mockImageService.uploadCalled, isTrue);
      expect(mockImageService.lastProductId, 'test-id');
    });

    test('PUT failure throws', () async {
      final mockClient = MockMutationHttpClient(statusCode: 500, responseBody: '{"detail": "Server error"}');
      final service = ProductMutationService(client: mockClient, authService: MockAuthService());

      expect(
        () => service.updateProduct(productId: 'test-id', payload: {}),
        throwsA(isA<ProductMutationException>().having((e) => e.message, 'message', 'Server error')),
      );
    });

    test('image failure returns partialImageFailed', () async {
      final mockClient = MockMutationHttpClient(statusCode: 200, responseBody: '{}');
      final mockImageService = MockProductImageService()..shouldFail = true;
      final service = ProductMutationService(
        client: mockClient,
        authService: MockAuthService(),
        imageService: mockImageService,
      );

      final result = await service.updateProduct(productId: 'test-id', payload: {}, image: xFile);
      expect(result.outcome, MutationOutcome.partialImageFailed);
    });

    test('removes imagen_url from payload', () async {
      final mockClient = MockMutationHttpClient(statusCode: 200, responseBody: '{}');
      final service = ProductMutationService(client: mockClient, authService: MockAuthService());

      await service.updateProduct(productId: 'test-id', payload: {'name': 'test', 'imagen_url': 'http://url.com'});

      final reqBody = await mockClient.lastRequest!.finalize().bytesToString();
      expect(reqBody, isNot(contains('imagen_url')));
    });
  });

  group('ProductMutationService Network Errors & Edge Cases', () {
    test('Handles token absence', () async {
      final service = ProductMutationService(
        client: MockMutationHttpClient(),
        authService: MockAuthService(mockToken: null),
      );

      expect(
        () => service.createProduct(tipoProducto: 'pez', payload: {}),
        throwsA(isA<ProductMutationException>().having((e) => e.message, 'message', 'Sesión expirada.')),
      );
    });

    test('Handles timeout error', () async {
      final mockClient = MockMutationHttpClient()..throwTimeout = true;
      final service = ProductMutationService(client: mockClient, authService: MockAuthService());

      expect(
        () => service.createProduct(tipoProducto: 'pez', payload: {}),
        throwsA(isA<ProductMutationException>().having((e) => e.message, 'message', contains('Tiempo de espera agotado'))),
      );
    });

    test('Handles socket error', () async {
      final mockClient = MockMutationHttpClient()..throwSocket = true;
      final service = ProductMutationService(client: mockClient, authService: MockAuthService());

      expect(
        () => service.updateProduct(productId: '1', payload: {}),
        throwsA(isA<ProductMutationException>().having((e) => e.message, 'message', contains('Error de conexión'))),
      );
    });

    test('Handles client exception error', () async {
      final mockClient = MockMutationHttpClient()..throwClient = true;
      final service = ProductMutationService(client: mockClient, authService: MockAuthService());

      expect(
        () => service.updateProduct(productId: '1', payload: {}),
        throwsA(isA<ProductMutationException>().having((e) => e.message, 'message', contains('Error de red'))),
      );
    });

    test('Handles invalid JSON in error responses', () async {
      final mockClient = MockMutationHttpClient(statusCode: 400, responseBody: 'invalid json');
      final service = ProductMutationService(client: mockClient, authService: MockAuthService());

      expect(
        () => service.createProduct(tipoProducto: 'pez', payload: {}),
        throwsA(isA<ProductMutationException>().having((e) => e.message, 'message', 'No fue posible crear el producto. Revise los datos e inténtelo nuevamente.')),
      );
    });
  });
}
