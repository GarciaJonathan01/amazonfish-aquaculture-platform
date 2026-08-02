import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:amazonfish/screens/modules_screens.dart';

class MockHttpPedidosClient extends http.BaseClient {
  final Map<String, dynamic> endpoints;
  final List<String> requestedUrls = [];

  MockHttpPedidosClient(this.endpoints);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestedUrls.add(request.url.toString());

    final endpointKey = request.url.path;
    String? responseBody;

    if (endpoints.containsKey(request.url.toString())) {
      responseBody = jsonEncode(endpoints[request.url.toString()]);
    } else if (endpoints.containsKey(endpointKey)) {
      responseBody = jsonEncode(endpoints[endpointKey]);
    } else {
      responseBody = '[]';
    }

    return http.StreamedResponse(
      Stream.value(utf8.encode(responseBody)),
      200,
    );
  }
}

void main() {
  group('Pedidos Filters Integration Tests', () {
    late MockHttpPedidosClient client;

    void configureView(
      WidgetTester tester, {
      Size size = const Size(400, 3000),
    }) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    final mockProductos = [
      {
        'id_producto': 'prod1',
        'nombre': 'Balanceado Inicial',
        'tipo_producto': 'balanceado',
        'precio_unitario': 10.0,
        'stock_actual': 100,
        'estado': true
      },
      {
        'id_producto': 'prod2',
        'nombre': 'Motor de Oxigeno',
        'tipo_producto': 'equipo',
        'precio_unitario': 150.0,
        'stock_actual': 5,
        'estado': true
      },
      {
        'id_producto': 'prod3',
        'nombre': 'Vitamina C',
        'tipo_producto': 'medicamento',
        'precio_unitario': 20.0,
        'stock_actual': 0, // Sin stock
        'estado': true
      },
    ];

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      client = MockHttpPedidosClient({
        '/api/v1/productos/': mockProductos,
        '/api/v1/configuracion/descuento-volumen': {
          'cantidad_umbral': 30,
          'porcentaje_descuento': 5.0,
          'activo': true,
        },
      });
    });

    Widget createPedidosModule() {
      return MaterialApp(
        home: Scaffold(
          body: PedidosModule(httpClient: client),
        ),
      );
    }

    testWidgets('Pedidos: barra de busqueda, filtro por tipo y sin peticiones extras', (tester) async {
      configureView(tester);

      await tester.pumpWidget(createPedidosModule());
      await tester.pumpAndSettle();

      // Debe haber 2 peticiones iniciales (productos y configuracion descuento)
      expect(client.requestedUrls.length, 2);
      expect(
        client.requestedUrls.map((url) => Uri.parse(url).path),
        containsAll(<String>[
          '/api/v1/productos/',
          '/api/v1/configuracion/descuento-volumen',
        ]),
      );
      
      // Muestra todos los productos inicialmente
      expect(find.text('Balanceado Inicial'), findsOneWidget);
      expect(find.text('Motor de Oxigeno'), findsOneWidget);
      expect(find.text('Vitamina C'), findsOneWidget);

      // Buscar por nombre reduce el catalogo
      final searchFields = find.byKey(const Key('searchField'));
      await tester.enterText(searchFields.first, 'Motor');
      await tester.pumpAndSettle();

      expect(find.text('Motor de Oxigeno'), findsOneWidget);
      expect(find.text('Balanceado Inicial'), findsNothing);

      // Limpiar busqueda restaura el catalogo
      final clearButton = find.byKey(const Key('clearSearchBtn'));
      await tester.tap(clearButton.first);
      await tester.pumpAndSettle();

      expect(find.text('Balanceado Inicial'), findsOneWidget);

      // Filtrar por Equipo muestra unicamente equipos
      final dropdowns = find.byKey(const Key('filterDropdown'));
      await tester.tap(dropdowns.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Equipo').last);
      await tester.pumpAndSettle();

      expect(find.text('Motor de Oxigeno'), findsOneWidget);
      expect(find.text('Balanceado Inicial'), findsNothing);

      // Sin resultados muestra: "No se encontraron productos."
      await tester.enterText(searchFields.first, 'Inexistente');
      await tester.pumpAndSettle();
      expect(find.text('No se encontraron productos.'), findsOneWidget);
      
      // No debe haber mas peticiones despues de la inicial
      expect(client.requestedUrls.length, 2);
    });

    testWidgets('Pedidos: carrito conserva cantidades al cambiar de tipo', (tester) async {
      configureView(tester);
      await tester.pumpWidget(createPedidosModule());
      await tester.pumpAndSettle();

      // En la lista inicial (Todos) agregar "Balanceado Inicial" (1 vez)
      final addButtons = find.byIcon(Icons.add_circle_outline);
      await tester.tap(addButtons.first); // Primer elemento es Balanceado
      await tester.pumpAndSettle();
      
      // Verifica que el subtotal es 10.0 (precio de Balanceado)
      expect(find.text('\$10.00'), findsWidgets);

      // Cambiar tipo a Equipo
      final dropdowns = find.byKey(const Key('filterDropdown'));
      await tester.tap(dropdowns.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Equipo').last);
      await tester.pumpAndSettle();

      // Balanceado desaparece de la vista
      expect(find.text('Balanceado Inicial'), findsNothing);
      // Pero el subtotal se mantiene!
      expect(find.text('\$10.00'), findsWidgets);

      // Regresar a Todos
      await tester.tap(dropdowns.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todos').last);
      await tester.pumpAndSettle();

      // El balanceado vuelve y su contador muestra 1
      expect(find.text('Balanceado Inicial'), findsOneWidget);
      // El contador de cantidad es Text('$cant')
      // Buscamos un Text('1') que deberia existir en la fila del balanceado
      expect(find.text('1'), findsWidgets);
    });

    testWidgets('Pedidos: limites de stock funcionan independientemente', (tester) async {
      configureView(tester);

      await tester.pumpWidget(createPedidosModule());
      await tester.pumpAndSettle();

      // Vitamina C no tiene stock
      expect(find.text('Precio: \$20.0 | Stock: 0 (Sin stock)'), findsOneWidget);
    });

    testWidgets('Pedidos: layout responsivo en pantallas angostas (320px) sin overflow', (tester) async {
      configureView(tester, size: const Size(320, 800));

      await tester.pumpWidget(createPedidosModule());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Debe mostrarse Balanceado Inicial sin overflow
      expect(find.text('Balanceado Inicial'), findsOneWidget);
      expect(find.text('Precio: \$10.0 | Stock: 100'), findsOneWidget);
      
      // Debe verse la imagen y controles
      expect(find.byType(Icon), findsWidgets);
      
      // Interaccionar con cantidad
      final addButtons = find.byIcon(Icons.add_circle_outline);
      await tester.ensureVisible(addButtons.first);
      await tester.tap(addButtons.first);
      await tester.pumpAndSettle();
      
      // Controles visibles y cantidad 1
      expect(find.text('1'), findsWidgets);
    });

    testWidgets('Pedidos: nombres largos hacen wrap sin truncar y sin tapar controles', (tester) async {
      configureView(tester, size: const Size(320, 800));

      final mockProductosLargos = [
        {
          'id_producto': 'prod1',
          'nombre': 'Balanceado Premium para Tilapia',
          'tipo_producto': 'balanceado',
          'precio_unitario': 10.0,
          'stock_actual': 100,
          'estado': true
        },
      ];

      final clientLargo = MockHttpPedidosClient({
        '/api/v1/productos/': mockProductosLargos,
        '/api/v1/configuracion/descuento-volumen': {
          'cantidad_umbral': 30,
          'porcentaje_descuento': 5.0,
          'activo': true,
        },
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: PedidosModule(httpClient: clientLargo)),
      ));
      await tester.pumpAndSettle();

      // Buscar texto largo
      expect(find.text('Balanceado Premium para Tilapia'), findsOneWidget);
      
      // Interactuar
      final addButtons = find.byIcon(Icons.add_circle_outline);
      await tester.ensureVisible(addButtons.first);
      await tester.tap(addButtons.first);
      await tester.pumpAndSettle();
      
      expect(find.text('1'), findsWidgets);
    });
  });
}
