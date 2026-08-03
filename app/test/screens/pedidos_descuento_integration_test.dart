import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:amazonfish/screens/modules_screens.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'af_token': 'fake_token'});
  });

  void configureView(
    WidgetTester tester, {
    Size size = const Size(400, 3000),
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget createTestApp(http.Client client, {double width = 450, double height = 3000}) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            height: height,
            child: PedidosModule(httpClient: client),
          ),
        ),
      ),
    );
  }

  // MOCKS
  const configPath = '/api/v1/configuracion/descuento-volumen';
  final requestLog = <http.Request>[];

  MockClient createTrackingMock(
    Map<String, dynamic> configResponse,
    int configStatus, {
    List<dynamic>? productos,
    String? customBody,
    int putStatus = 200,
    String? putBody,
    List<http.Response>? configResponses,
  }) {
    requestLog.clear();
    var configResponseIndex = 0;
    return MockClient((request) async {
      requestLog.add(request);
      if (request.method == 'GET' && request.url.path == configPath) {
        if (configResponses != null) {
          final index = configResponseIndex < configResponses.length
              ? configResponseIndex
              : configResponses.length - 1;
          configResponseIndex++;
          return configResponses[index];
        }
        if (customBody != null) {
          return http.Response(customBody, configStatus);
        }
        return http.Response(jsonEncode(configResponse), configStatus);
      } else if (request.method == 'PUT' && request.url.path == configPath) {
        final responseBody = putBody ??
            jsonEncode({
              'porcentaje_descuento':
                  jsonDecode(request.body)['porcentaje_descuento'],
            });
        return http.Response(responseBody, putStatus);
      } else if (request.method == 'GET' &&
          request.url.path == '/api/v1/productos/') {
        final prods = productos ?? [
          {'id_producto': 'p1', 'nombre': 'Producto 1', 'precio_unitario': '2.00', 'stock_actual': '100', 'tipo_producto': 'Balanceado'},
          {'id_producto': 'p2', 'nombre': 'Producto 2', 'precio_unitario': '3.00', 'stock_actual': '100', 'tipo_producto': 'Insumo'},
          {'id_producto': 'p3', 'nombre': 'Producto 3', 'precio_unitario': '1.00', 'stock_actual': '100', 'tipo_producto': 'Medicamento'},
        ];
        return http.Response(jsonEncode(prods), 200);
      } else if (request.method == 'POST' &&
          request.url.path == '/api/v1/pedidos/') {
        return http.Response(jsonEncode({
          'subtotal': 99.0, // Valores distintos a los locales
          'descuento': 10.0,
          'total': 89.0,
          'porcentaje_descuento_aplicado': 10.0
        }), 201);
      }
      return http.Response('', 404);
    });
  }

  Future<void> verifyPutFailure(
    WidgetTester tester, {
    required int status,
    required String responseBody,
    required String visibleMessage,
  }) async {
    configureView(tester);
    SharedPreferences.setMockInitialValues({
      'af_token': 'fake',
      'af_roles': ['administrador'],
    });
    final client = createTrackingMock(
      {
        'cantidad_umbral': 30,
        'porcentaje_descuento': 5.0,
        'activo': true,
      },
      200,
      putStatus: status,
      putBody: responseBody,
    );
    await tester.pumpWidget(createTestApp(client));
    await tester.pumpAndSettle();

    expect(find.text('Descuento 5% desde 31 u.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '9.5');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text('Guardar'), findsOneWidget);
    expect(find.text(visibleMessage), findsOneWidget);
    expect(find.text('Descuento 5% desde 31 u.'), findsOneWidget);
    final puts = requestLog.where((request) => request.method == 'PUT').toList();
    expect(puts, hasLength(1));
    expect(puts.single.url.path, configPath);
    await tester.pumpAndSettle();
    expect(requestLog.where((request) => request.method == 'PUT'), hasLength(1));
  }

  group('2. Detección de Roles', () {
    testWidgets('Administrador ve el botón', (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({'af_token': 'fake', 'af_roles': ['administrador']});
      final client = createTrackingMock({'cantidad_umbral': 30, 'porcentaje_descuento': 5.0, 'activo': true}, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.settings), findsOneWidget);
      expect(find.byTooltip('Configurar descuento'), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.byTooltip('Reintentar política de descuento'), findsNothing);
    });

    testWidgets('Vendedor no ve el botón ni por Semantics', (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({'af_token': 'fake', 'af_roles': ['vendedor']});
      final client = createTrackingMock({'cantidad_umbral': 30, 'porcentaje_descuento': 5.0, 'activo': true}, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.settings), findsNothing);
      expect(find.byTooltip('Configurar descuento'), findsNothing);
      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.byTooltip('Reintentar política de descuento'), findsNothing);
    });

    testWidgets('Socio no ve el botón ni por Semantics', (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({'af_token': 'fake', 'af_roles': ['socio']});
      final client = createTrackingMock({'cantidad_umbral': 30, 'porcentaje_descuento': 5.0, 'activo': true}, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.settings), findsNothing);
      expect(find.byTooltip('Configurar descuento'), findsNothing);
      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.byTooltip('Reintentar política de descuento'), findsNothing);
    });

    testWidgets('Administrador ve engranaje aunque la política no esté disponible',
        (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({
        'af_token': 'fake',
        'af_roles': ['administrador'],
      });
      final client = createTrackingMock({}, 500);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      expect(find.text('Descuento · cálculo al crear pedido'), findsOneWidget);
      expect(find.byIcon(Icons.settings), findsOneWidget);
      expect(find.byTooltip('Configurar descuento'), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.byTooltip('Reintentar política de descuento'), findsNothing);

      await tester.tap(find.byTooltip('Configurar descuento'));
      await tester.pumpAndSettle();
      expect(find.text('Política de descuento por volumen'), findsOneWidget);
    });
  });

  group('3. Completar el diálogo', () {
    testWidgets('Validaciones del diálogo', (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({'af_token': 'fake', 'af_roles': ['administrador']});
      final client = createTrackingMock({'cantidad_umbral': 30, 'porcentaje_descuento': 5.0, 'activo': true}, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();

      // Botón más incrementa exactamente 1%
      expect(find.text('5.00'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(find.text('6.00'), findsOneWidget);
      expect(requestLog.where((req) => req.method == 'PUT'), isEmpty);

      // Botón menos reduce exactamente 1%
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pumpAndSettle();
      expect(find.text('5.00'), findsOneWidget);
      expect(requestLog.where((req) => req.method == 'PUT'), isEmpty);

      // Menor que cero muestra validación y no guarda.
      await tester.enterText(find.byType(TextField).last, '-0.1');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('El porcentaje debe estar entre 0 y 100.'), findsOneWidget);
      expect(find.text('Guardar'), findsOneWidget);
      expect(requestLog.where((req) => req.method == 'PUT'), isEmpty);

      // Mayor que cien muestra validación y no guarda.
      await tester.enterText(find.byType(TextField).last, '100.1');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('El porcentaje debe estar entre 0 y 100.'), findsOneWidget);
      expect(find.text('Guardar'), findsOneWidget);
      expect(requestLog.where((req) => req.method == 'PUT'), isEmpty);

      // Un decimal válido se acepta, pero Cancelar no realiza PUT.
      await tester.enterText(find.byType(TextField).last, '4.5');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(requestLog.where((req) => req.method == 'PUT'), isEmpty);

      // Guardar ejecuta exactamente un PUT con el decimal válido y actualiza.
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '4.5');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      final puts = requestLog.where((req) => req.method == 'PUT').toList();
      expect(puts.length, 1);
      expect(puts.single.url.path, configPath);
      expect(puts.first.headers['authorization'], 'Bearer fake');
      expect(jsonDecode(puts.first.body), {'porcentaje_descuento': 4.5});
      expect(
        requestLog.expand((request) => request.headers.values),
        isNot(contains('Bearer null')),
      );

      // Exito cierra el diálogo y actualiza la tarjeta
      expect(find.text('Guardar'), findsNothing);
      expect(find.text('Descuento 5% desde 31 u.'), findsOneWidget);
    });
  });

  group('4. Creación y actualización', () {
    testWidgets('POST de pedidos no envía campos indebidos', (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({'af_token': 'fake', 'af_roles': ['vendedor']});
      final client = createTrackingMock({'cantidad_umbral': 30, 'porcentaje_descuento': 5.0, 'activo': true}, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      // Agregar más de 30 unidades al carrito.
      final addProduct = find.byIcon(Icons.add_circle_outline).first;
      for (var i = 0; i < 31; i++) {
        await tester.tap(addProduct);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('Descuento:'), findsNothing);
      expect(find.text('Subtotal:'), findsOneWidget);
      expect(find.text('Total:'), findsOneWidget);

      await tester.tap(find.text('Crear Pedido Borrador'));
      await tester.pumpAndSettle();

      final postReq = requestLog.lastWhere((req) => req.method == 'POST');
      final body = jsonDecode(postReq.body) as Map<String, dynamic>;

      expect(body.containsKey('descuento'), false);
      expect(body.containsKey('subtotal'), false);
      expect(body.containsKey('total'), false);
      expect(body.containsKey('cantidad_total'), false);
      expect(body.containsKey('porcentaje_descuento_aplicado'), false);
      expect(body.containsKey('detalles'), true);

      // Respuesta del backend domina en el mensaje
      expect(find.textContaining('Subtotal: \$99.00'), findsOneWidget);
      expect(find.textContaining('Total: \$89.00'), findsOneWidget);
      expect(find.textContaining('Descuento por volumen aplicado: 10% (-\$10.00)'), findsOneWidget);
    });
  });

  group('4.1 Errores del PUT', () {
    testWidgets('PUT 401 mantiene el diálogo abierto', (tester) async {
      await verifyPutFailure(
        tester,
        status: 401,
        responseBody: jsonEncode({'detail': 'Token inválido'}),
        visibleMessage: 'Token inválido',
      );
    });

    testWidgets('PUT 403 mantiene el diálogo abierto', (tester) async {
      await verifyPutFailure(
        tester,
        status: 403,
        responseBody: jsonEncode({'detail': 'Acceso denegado'}),
        visibleMessage: 'Acceso denegado',
      );
    });

    testWidgets('PUT 422 mantiene el diálogo abierto', (tester) async {
      await verifyPutFailure(
        tester,
        status: 422,
        responseBody: jsonEncode({'detail': 'Porcentaje inválido'}),
        visibleMessage: 'Porcentaje inválido',
      );
    });

    testWidgets('PUT 500 mantiene el diálogo abierto', (tester) async {
      await verifyPutFailure(
        tester,
        status: 500,
        responseBody: jsonEncode({'detail': 'Error interno'}),
        visibleMessage: 'Error interno',
      );
    });

    testWidgets('PUT con JSON inválido mantiene el diálogo abierto',
        (tester) async {
      await verifyPutFailure(
        tester,
        status: 200,
        responseBody: 'invalid',
        visibleMessage: 'Error de conexión',
      );
    });
  });

  group('5. Fallas del GET', () {
    testWidgets('Falla 401', (tester) async {
      configureView(tester);
      final client = createTrackingMock({}, 401);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();
      expect(
        requestLog.where(
          (request) =>
              request.method == 'GET' && request.url.path == configPath,
        ),
        hasLength(2),
      );
      expect(find.text('Descuento · cálculo al crear pedido'), findsOneWidget);
      expect(
        find.text('La política será calculada por el servidor al crear el pedido.'),
        findsNothing,
      );
      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.byTooltip('Reintentar política de descuento'), findsNothing);
      expect(
        tester.getSize(find.byKey(const Key('volumeDiscountCard'))).height,
        inInclusiveRange(48, 60),
      );

      await tester.tap(find.byKey(const Key('volumeDiscountCard')));
      await tester.pumpAndSettle();
      expect(
        find.text('La política será calculada por el servidor al crear el pedido.'),
        findsOneWidget,
      );
    });

    testWidgets('Falla inicial y segundo intento exitoso hacen dos GET',
        (tester) async {
      configureView(tester);
      final client = createTrackingMock(
        {},
        500,
        configResponses: [
          http.Response('', 500),
          http.Response(
            jsonEncode({
              'cantidad_umbral': 30,
              'porcentaje_descuento': 5,
              'activo': true,
            }),
            200,
          ),
        ],
      );
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      expect(
        requestLog.where(
          (request) =>
              request.method == 'GET' && request.url.path == configPath,
        ),
        hasLength(2),
      );
      expect(find.text('Descuento 5% desde 31 u.'), findsOneWidget);
      expect(find.byTooltip('Reintentar política de descuento'), findsNothing);
    });

    testWidgets('Falla 500', (tester) async {
      configureView(tester);
      final client = createTrackingMock({}, 500);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();
      expect(find.text('Descuento · cálculo al crear pedido'), findsOneWidget);
    });
    testWidgets('JSON inválido', (tester) async {
      configureView(tester);
      final client = createTrackingMock({}, 200, customBody: 'invalid');
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();
      expect(find.text('Descuento · cálculo al crear pedido'), findsOneWidget);
    });
    testWidgets('Respuesta sin campos', (tester) async {
      configureView(tester);
      final client = createTrackingMock({'other': 1}, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();
      expect(find.text('Descuento · cálculo al crear pedido'), findsOneWidget);
    });

    testWidgets('Sin token no envía Bearer null', (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({});
      final client = createTrackingMock({}, 401);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      final configGets = requestLog.where(
        (request) =>
            request.method == 'GET' && request.url.path == configPath,
      );
      expect(configGets, hasLength(2));
      expect(
        configGets.every((request) => request.headers['authorization'] == null),
        isTrue,
      );
      expect(
        requestLog.expand((request) => request.headers.values),
        isNot(contains('Bearer null')),
      );
    });
  });

  group('6. Control de solicitudes', () {
    testWidgets('Solamente 2 GET al iniciar, sin extra GETs', (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({'af_token': 'fake', 'af_roles': ['administrador']});
      final client = createTrackingMock({'cantidad_umbral': 30, 'porcentaje_descuento': 5.0, 'activo': true}, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      expect(requestLog.length, 2);
      expect(requestLog[0].method, 'GET');
      expect(requestLog[0].url.path, '/api/v1/productos/');
      expect(requestLog[1].method, 'GET');
      expect(requestLog[1].url.path, configPath);
      expect(
        requestLog.where(
          (request) =>
              request.method == 'GET' && request.url.path == configPath,
        ),
        hasLength(1),
      );

      // Búsqueda
      await tester.enterText(find.byType(TextField).first, 'Prod');
      await tester.pumpAndSettle();
      expect(requestLog.length, 2);

      // Cantidad
      await tester.tap(find.byIcon(Icons.add_circle_outline).first);
      await tester.pumpAndSettle();
      expect(requestLog.length, 2);

      // Filtro
      await tester.tap(find.text('Todos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Balanceado').last);
      await tester.pumpAndSettle();
      expect(requestLog.length, 2);
    });
  });

  group('7. Cálculo visual', () {
    testWidgets('Cálculos', (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({'af_token': 'fake', 'af_roles': ['vendedor']});
      final client = createTrackingMock({'cantidad_umbral': 30, 'porcentaje_descuento': 10.0, 'activo': true}, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      final addP1 = find.byIcon(Icons.add_circle_outline).at(0);
      final addP2 = find.byIcon(Icons.add_circle_outline).at(1);
      final addP3 = find.byIcon(Icons.add_circle_outline).at(2);

      // 30 unidades (20 p1, 10 p2): no aplica
      for(int i=0; i<20; i++) { await tester.tap(addP1); await tester.pump(); }
      for(int i=0; i<10; i++) { await tester.tap(addP2); await tester.pump(); }
      await tester.pumpAndSettle();

      expect(find.text('Descuento 10% · 30/31 u.'), findsOneWidget);
      expect(find.text('Descuento:'), findsNothing);
      expect(find.text('\$70.00'), findsNWidgets(2));

      // +1 unidad (31 en total): aplica
      await tester.tap(addP3); await tester.pump();
      await tester.pumpAndSettle();

      // Subtotal = 20*2 + 10*3 + 1*1 = 40 + 30 + 1 = 71
      expect(
        find.text('Descuento 10% · 31 u. · -\$7.10'),
        findsOneWidget,
      );
      expect(find.text('\$71.00'), findsWidgets); // Subtotal
      expect(find.text('\$63.90'), findsOneWidget); // Total

      // Filtros no pierden cantidad
      await tester.tap(find.text('Todos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Insumo').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('-\$7.10'), findsOneWidget);
    });

    testWidgets('Configuración inactiva no calcula descuento con 31 unidades',
        (tester) async {
      configureView(tester);
      SharedPreferences.setMockInitialValues({
        'af_token': 'fake',
        'af_roles': ['vendedor'],
      });
      final client = createTrackingMock({
        'cantidad_umbral': 30,
        'porcentaje_descuento': 5,
        'activo': false,
      }, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      expect(find.text('Descuento 5% desde 31 u.'), findsOneWidget);
      expect(
        find.text('Descuento por volumen temporalmente inactivo.'),
        findsNothing,
      );
      final addProduct = find.byIcon(Icons.add_circle_outline).first;
      for (var i = 0; i < 31; i++) {
        await tester.tap(addProduct);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('Descuento 5% · 31/31 u.'), findsOneWidget);
      expect(find.text('Descuento:'), findsNothing);
      expect(find.text('\$62.00'), findsNWidgets(2));

      await tester.tap(find.byKey(const Key('volumeDiscountCard')));
      await tester.pumpAndSettle();
      expect(
        find.text('Descuento por volumen temporalmente inactivo.'),
        findsOneWidget,
      );
    });

    testWidgets('Porcentaje cero no aplica descuento', (tester) async {
      configureView(tester);
      final client = createTrackingMock({
        'cantidad_umbral': 30,
        'porcentaje_descuento': 0,
        'activo': true,
      }, 200);
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      final addProduct = find.byIcon(Icons.add_circle_outline).first;
      for (var i = 0; i < 31; i++) {
        await tester.tap(addProduct);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('Descuento 0% · 31/31 u.'), findsOneWidget);
      expect(find.text('Descuento:'), findsNothing);
      expect(find.text('\$62.00'), findsNWidgets(2));
    });

    testWidgets('Subtotal 800 al 5% estima descuento 40 y total 760',
        (tester) async {
      configureView(tester);
      final client = createTrackingMock(
        {
          'cantidad_umbral': 30,
          'porcentaje_descuento': 5,
          'activo': true,
        },
        200,
        productos: [
          {
            'id_producto': 'p800',
            'nombre': 'Producto de prueba',
            'precio_unitario': '25.00',
            'stock_actual': '100',
            'tipo_producto': 'Balanceado',
          },
        ],
      );
      await tester.pumpWidget(createTestApp(client));
      await tester.pumpAndSettle();

      final addProduct = find.byIcon(Icons.add_circle_outline).first;
      for (var i = 0; i < 32; i++) {
        await tester.tap(addProduct);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('Descuento 5% · 32 u. · -\$40.00'), findsOneWidget);
      expect(find.text('Descuento:'), findsNothing);
      expect(find.text('Subtotal:'), findsOneWidget);
      expect(find.text('Total:'), findsOneWidget);
      expect(find.text('\$800.00'), findsOneWidget);
      expect(find.text('\$760.00'), findsOneWidget);
    });
  });

  group('8. Diseño responsivo', () {
    testWidgets('Sin overflow a 320px', (tester) async {
      configureView(tester, size: const Size(320, 800));
      SharedPreferences.setMockInitialValues({'af_token': 'fake', 'af_roles': ['administrador']});
      final client = createTrackingMock({'cantidad_umbral': 30, 'porcentaje_descuento': 5.0, 'activo': true}, 200);
      await tester.pumpWidget(createTestApp(client, width: 320, height: 800));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Descuento 5% desde 31 u.'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('volumeDiscountCard'))).height,
        inInclusiveRange(48, 60),
      );
      expect(find.text('Crear Pedido Borrador'), findsOneWidget);

      await tester.tap(find.byKey(const Key('volumeDiscountCard')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Regla: 5% al superar 30 unidades.'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
