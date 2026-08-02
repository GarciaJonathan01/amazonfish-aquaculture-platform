import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:amazonfish/screens/modules_screens.dart';

class MockHttpReportesClient extends http.BaseClient {
  final Map<String, dynamic> endpoints;
  final List<String> requestedUrls = [];
  final List<Map<String, String>> requestedHeaders = [];
  bool failVentas = false;

  MockHttpReportesClient(this.endpoints);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestedUrls.add(request.url.toString());
    requestedHeaders.add(request.headers);

    if (failVentas && request.url.toString().contains('/api/v1/ventas/')) {
      return http.StreamedResponse(
        Stream.value(utf8.encode('{"error": "Unauthorized"}')),
        401,
      );
    }

    final path = request.url.path;
    final responseBody = endpoints[path];
    if (responseBody != null) {
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(responseBody))),
        200,
      );
    }
    return http.StreamedResponse(Stream.value(utf8.encode('[]')), 404);
  }
}

void main() {
  group('Reportes History Integration Tests', () {
    late MockHttpReportesClient client;

    final mockUsuarios = [
      {
        'id_usuario': 'u1',
        'username': 'jperez',
        'persona': {'nombres': 'Jose', 'apellidos': 'Perez'},
      },
      {
        'id_usuario': 'u2',
        'username': 'mgomez',
        'persona': {'nombres': 'Maria', 'apellidos': 'Gomez'},
      }
    ];

    final mockProductos = [
      {
        'id_producto': 'prod1',
        'stock_actual': 10,
        'stock_minimo': 5
      }
    ];

    final mockPedidos = [
      {
        'id_pedido': 'ped12345678',
        'id_usuario': 'u1',
        'estado': 'borrador',
        'fecha_pedido': '2023-01-01T10:00:00Z',
        'subtotal': 100.0,
        'descuento': 0.0,
        'total': 100.0,
        'detalles': [
          {
            'producto': {
              'nombre': 'Balanceado Inicial Tilapia Premium Extra Largo',
              'tipo_producto': 'balanceado',
              'unidad_medida': 'kg',
              'imagen_url': 'http://example.com/img.png'
            },
            'cantidad': 10,
            'precio_unitario': 10.0,
            'subtotal': 100.0
          },
          {
            'producto': null,
            'cantidad': 2,
            'precio_unitario': 5.0,
            'subtotal': 10.0
          }
        ]
      },
      {
        'id_pedido': 'ped87654321',
        'id_usuario': 'u2',
        'estado': 'pagado',
        'fecha_pedido': '2023-01-02T10:00:00Z',
        'subtotal': 50.0,
        'descuento': 5.0,
        'total': 45.0,
        'detalles': [
          {
            'producto': {
              'nombre': 'Oxigenador',
              'tipo_producto': 'equipo',
              'unidad_medida': 'unidad',
              'imagen_url': null
            },
            'cantidad': 1,
            'precio_unitario': 50.0,
            'subtotal': 50.0
          }
        ]
      }
    ];

    final mockVentas = [
      {
        'id_venta': 'ven11111111',
        'fecha_venta': '2023-01-02T11:00:00Z',
        'metodo_pago': 'efectivo',
        'monto_pagado': 45.0,
        'pedido': mockPedidos[1]
      }
    ];

    setUp(() {
      SharedPreferences.setMockInitialValues({'af_token': 'fake_token'});
      client = MockHttpReportesClient({
        '/api/v1/usuarios/': mockUsuarios,
        '/api/v1/productos/': mockProductos,
        '/api/v1/pedidos/': mockPedidos,
        '/api/v1/ventas/': mockVentas,
      });
    });

    Widget createReportesModule() {
      return MaterialApp(
        home: Scaffold(
          body: ReportesModule(httpClient: client),
        ),
      );
    }

    testWidgets('Carga inicial y validacion de interfaz base con Authorization', (tester) async {
      await tester.pumpWidget(createReportesModule());
      await tester.pumpAndSettle();

      // 1. Peticion inicial a cada endpoint
      expect(client.requestedUrls.length, 4);

      // 2. Cada solicitud contiene header Authorization y ninguna sin headers
      for (final headers in client.requestedHeaders) {
        expect(headers.containsKey('Authorization'), true);
        expect(headers['Authorization'], 'Bearer fake_token');
      }

      // Muestra KPI
      expect(find.text('Total Recaudado'), findsOneWidget);
      expect(find.text('Ventas Realizadas'), findsOneWidget);
      expect(find.text('Productos en Alerta'), findsOneWidget);
      expect(find.text('\$45.00'), findsOneWidget);
      
      // 6. Las respuestas usan la forma real
      expect(find.text('Pedido #ped12345 - Jose Perez @jperez'), findsOneWidget);
    });

    testWidgets('Error 401 en ventas no simula 0.00 real y muestra error parcial', (tester) async {
      client.failVentas = true;
      await tester.pumpWidget(createReportesModule());
      await tester.pumpAndSettle();

      // 4. Una respuesta 401 en ventas muestra error parcial
      expect(find.text('Error parcial al cargar datos.'), findsOneWidget);
      
      // 5. Historial de pedidos sigue visible (pedidos no fallaron)
      expect(find.text('Historial de Pedidos'), findsOneWidget);
      try {
        expect(find.text('Pedido #ped12345 - Jose Perez @jperez'), findsOneWidget);
      } catch (e) {
        final textWidgets = tester.widgetList<Text>(find.byType(Text));
        for (var t in textWidgets) {
          debugPrint('FOUND TEXT: ${t.data}');
        }
        rethrow;
      }
    });

    testWidgets('Filtros locales (sin peticiones adicionales)', (tester) async {
      await tester.pumpWidget(createReportesModule());
      await tester.pumpAndSettle();
      
      final reqCount = client.requestedUrls.length;

      // 7. Filtra por nombre
      final searchFields = find.byKey(const Key('searchField'));
      await tester.enterText(searchFields.first, 'Jose');
      await tester.pumpAndSettle();

      try {
        expect(find.text('Pedido #ped12345 - Jose Perez @jperez', skipOffstage: false), findsOneWidget);
      } catch(e) {
        final textWidgets = tester.widgetList<Text>(find.byType(Text));
        for (var t in textWidgets) {
          debugPrint('FOUND TEXT: ${t.data}');
        }
        rethrow;
      }
      expect(find.text('Pedido #ped87654 - Maria Gomez @mgomez'), findsNothing);

      // 8. Filtra por username
      await tester.enterText(searchFields.first, 'mgomez');
      await tester.pumpAndSettle();
      expect(find.text('Pedido #ped12345 - Jose Perez @jperez'), findsNothing);
      expect(find.text('Pedido #ped87654 - Maria Gomez @mgomez'), findsOneWidget);
      
      // Limpiar busqueda
      final clearButton = find.byKey(const Key('clearSearchBtn'));
      await tester.tap(clearButton.first);
      await tester.pumpAndSettle();

      // 9. Filtra por usuario seleccionado
      final dropdowns = find.byKey(const Key('filterDropdown'));
      await tester.tap(dropdowns.first);
      await tester.pumpAndSettle();
      
      await tester.tap(find.text('Jose Perez (@jperez)').last);
      await tester.pumpAndSettle();
      
      // 3. Cambiar usuario no realiza nuevas peticiones
      expect(client.requestedUrls.length, reqCount);
      expect(find.text('Pedido #ped12345 - Jose Perez @jperez'), findsOneWidget);
      expect(find.text('Pedido #ped87654 - Maria Gomez @mgomez'), findsNothing);
      
      // 10. Estado vacio
      await tester.enterText(searchFields.first, 'inexistente');
      await tester.pumpAndSettle();
      expect(find.text('No se encontraron pedidos para los filtros seleccionados.'), findsOneWidget);
    });

    testWidgets('Detalles del pedido: visualizacion completa', (tester) async {
      await tester.pumpWidget(createReportesModule());
      await tester.pumpAndSettle();
      final reqCount = client.requestedUrls.length;

      // 11. Pulsar pedido abre detalles
      await tester.scrollUntilVisible(find.text('Pedido #ped12345 - Jose Perez @jperez'), 100, scrollable: find.byType(Scrollable).first); await tester.tap(find.text('Pedido #ped12345 - Jose Perez @jperez'));
      await tester.pumpAndSettle();
      
      // 22. No realiza peticion al abrir
      expect(client.requestedUrls.length, reqCount);

      // Muestra persona
      expect(find.text('Persona: Jose Perez'), findsOneWidget);
      
      // 12. Muestra productos
      // 24. Nombres largos wrap (no podemos probar wrap directamente pero verificamos existencia)
      expect(find.text('Balanceado Inicial Tilapia Premium Extra Largo'), findsOneWidget);
      
      // 13. Muestra imagen o placeholder
      expect(find.byType(Image), findsWidgets);
      
      // 14. Muestra cantidad
      expect(find.text('10.0 kg'), findsOneWidget);
      
      // 15. Muestra precio unitario
      expect(find.text('\$10.00 / kg'), findsOneWidget);
      
      // 16. Muestra subtotal del item
      expect(find.text('\$100.00'), findsWidgets);
      
      // 17. Muestra subtotal, descuento y total de la factura
      expect(find.text('\$100.0'), findsWidgets);
      
      // 19. Pedido borrador no exige informacion venta
      expect(find.text('Informaci\u00F3n de Pago'), findsNothing);
      
      // 20. Producto null
      expect(find.text('Producto no disponible'), findsWidgets);
      
      // Cerrar modal
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      
      // 21. Pulsar transaccion abre mismo detalle
      await tester.drag(find.byType(ListView), const Offset(0, -800));
      await tester.pumpAndSettle();
      
      await tester.tap(find.text('Últimas Transacciones')); await tester.pumpAndSettle(); await tester.scrollUntilVisible(find.text('Transacci\u00F3n #ven11111 - Maria Gomez @mgomez'), 100, scrollable: find.byType(Scrollable).first); await tester.tap(find.text('Transacci\u00F3n #ven11111 - Maria Gomez @mgomez'));
      await tester.pumpAndSettle();
      
      // 18. Pedido pagado muestra info venta
      expect(find.text('Informaci\u00F3n de Pago'), findsOneWidget);
      expect(find.text('M\u00E9todo de pago: efectivo'), findsOneWidget);
      expect(find.text('Monto pagado: \$45.0'), findsOneWidget);
    });

    testWidgets('Layout responsivo (320px)', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(createReportesModule());
      await tester.pumpAndSettle();
      
      await tester.scrollUntilVisible(find.text('Pedido #ped12345 - Jose Perez @jperez'), 100, scrollable: find.byType(Scrollable).first); await tester.tap(find.text('Pedido #ped12345 - Jose Perez @jperez'));
      await tester.pumpAndSettle();
      
      // 23. Sin overflow a 320 px (tester fallara automaticamente si lo hay)
      expect(find.text('Detalle del Pedido #ped12345'), findsOneWidget);
    });
  });
}
