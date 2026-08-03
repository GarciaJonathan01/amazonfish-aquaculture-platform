import 'dart:async';
import 'dart:convert';

import 'package:amazonfish/screens/admin_screen.dart';
import 'package:amazonfish/screens/historial_socio_module.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _HistoryClient extends http.BaseClient {
  _HistoryClient({
    this.failPurchasesOnce = false,
    this.failOrdersOnce = false,
  });

  bool failPurchasesOnce;
  bool failOrdersOnce;
  final List<http.BaseRequest> requests = [];

  static final order = {
    'id_pedido': 'pedido-123456',
    'fecha_pedido': '2026-08-01T12:00:00Z',
    'estado': 'borrador',
    'subtotal': 40,
    'descuento': 2,
    'total': 38,
    'detalles': [
      {
        'cantidad': 2,
        'precio_unitario': 20,
        'subtotal': 40,
        'producto': {
          'nombre': 'Balanceado Tilapia',
          'unidad_medida': 'kg',
          'imagen_url': null,
        },
      },
    ],
  };

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    if (request.url.path == '/api/v1/pedidos/') {
      if (failOrdersOnce) {
        failOrdersOnce = false;
        return _json({'detail': 'error'}, 500);
      }
      return _json([order]);
    }
    if (request.url.path == '/api/v1/ventas/mis-compras') {
      if (failPurchasesOnce) {
        failPurchasesOnce = false;
        return _json({'detail': 'error'}, 500);
      }
      return _json([
        {
          'id_venta': 'venta-123456',
          'fecha_venta': '2026-08-02T12:00:00Z',
          'metodo_pago': 'transferencia',
          'monto_pagado': 38,
          'tiene_evidencia': true,
          'pedido': {...order, 'estado': 'pagado'},
        },
        {
          'id_venta': 'venta-sin-evidencia',
          'fecha_venta': '2026-08-02T12:00:00Z',
          'metodo_pago': 'efectivo',
          'monto_pagado': 38,
          'tiene_evidencia': false,
          'pedido': {...order, 'estado': 'pagado'},
        },
      ]);
    }
    return _json({'detail': 'unexpected'}, 500);
  }

  http.StreamedResponse _json(Object value, [int status = 200]) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(value))),
        status,
        headers: const {'content-type': 'application/json'},
      );
}

Widget _history(http.Client client) => MaterialApp(
      home: HistorialSocioModule(httpClient: client),
    );

Future<void> _openDrawer(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.menu));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'af_token': 'socio-token'}));

  testWidgets('el menú del socio conserva sus tres módulos', (tester) async {
    await _openDrawer(tester, const SocioScreen());
    expect(find.text('Catálogo de Productos'), findsWidgets);
    expect(find.text('Hacer Pedido'), findsWidgets);
    expect(find.text('Mi historial'), findsWidgets);
    expect(find.text('Pedidos y compras'), findsWidgets);
    expect(find.text('Reportes'), findsNothing);
  });

  testWidgets('administrador y vendedor no reciben Mi historial', (tester) async {
    await _openDrawer(tester, const AdminScreen());
    expect(find.text('Mi historial'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _openDrawer(tester, const VendedorScreen());
    expect(find.text('Mi historial'), findsNothing);
  });

  testWidgets('solo consulta pedidos propios y mis compras con autorización',
      (tester) async {
    final client = _HistoryClient();
    await tester.pumpWidget(_history(client));
    await tester.pumpAndSettle();
    final paths = client.requests.map((r) => r.url.path).toList();
    expect(paths, containsAll(['/api/v1/pedidos/', '/api/v1/ventas/mis-compras']));
    expect(paths, isNot(contains('/api/v1/ventas/')));
    expect(paths.where((p) => p.startsWith('/api/v1/usuarios')), isEmpty);
    expect(paths.where((p) => p.startsWith('/api/v1/productos')), isEmpty);
    for (final request in client.requests) {
      expect(request.headers['Authorization'], 'Bearer socio-token');
    }
  });

  testWidgets('lista y detalle del pedido son de solo lectura', (tester) async {
    await tester.pumpWidget(_history(_HistoryClient()));
    await tester.pumpAndSettle();
    expect(find.text('Pedido #pedido-1'), findsOneWidget);
    expect(find.text('Pendiente de cobro'), findsOneWidget);
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Descuento'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Cobrar'), findsNothing);
    expect(find.textContaining('Método de pago'), findsNothing);

    await tester.tap(find.text('Pedido #pedido-1'));
    await tester.pumpAndSettle();
    expect(find.text('Balanceado Tilapia'), findsOneWidget);
    expect(find.text('2.0 kg'), findsOneWidget);
    expect(find.text('\$20.00 / kg'), findsOneWidget);
    expect(find.text('Cobrar'), findsNothing);
  });

  testWidgets('compras distingue ventas con y sin evidencia', (tester) async {
    final client = _HistoryClient();
    await tester.pumpWidget(_history(client));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
    expect(find.text('Compra #venta-12'), findsOneWidget);
    expect(find.text('Compra #venta-si'), findsOneWidget);
    expect(find.text('Mostrar evidencia'), findsOneWidget);
    expect(find.text('Total: \$38.00'), findsNWidgets(2));
    expect(find.text('Método: transferencia'), findsOneWidget);
    expect(client.requests.where((r) => r.url.path.endsWith('/evidencia')), isEmpty);
    await tester.tap(find.text('Mostrar evidencia'));
    await tester.pumpAndSettle();
    expect(
      client.requests.where((r) => r.url.path == '/api/v1/ventas/venta-123456/evidencia'),
      hasLength(1),
    );
    expect(find.text('No se pudo cargar la evidencia'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Evidencia de transferencia'), findsNothing);
  });

  testWidgets('error de compras permite reintentar', (tester) async {
    final client = _HistoryClient(failPurchasesOnce: true);
    await tester.pumpWidget(_history(client));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudieron cargar tus compras'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Compra #venta-12'), findsOneWidget);
    expect(client.requests.where((r) => r.url.path == '/api/v1/ventas/mis-compras'), hasLength(2));
  });

  testWidgets('error de pedidos y reintento son independientes de compras',
      (tester) async {
    final client = _HistoryClient(failOrdersOnce: true);
    await tester.pumpWidget(_history(client));
    await tester.pumpAndSettle();
    expect(find.text('No se pudieron cargar tus pedidos'), findsOneWidget);

    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
    expect(find.text('Compra #venta-12'), findsOneWidget);

    await tester.tap(find.text('Pedidos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Pedido #pedido-1'), findsOneWidget);
    expect(
      client.requests.where((r) => r.url.path == '/api/v1/pedidos/'),
      hasLength(2),
    );
  });

  testWidgets('detalle de compra conserva productos, totales y solo lectura',
      (tester) async {
    await tester.pumpWidget(_history(_HistoryClient()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compra #venta-12'));
    await tester.pumpAndSettle();

    expect(find.text('Balanceado Tilapia'), findsOneWidget);
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Descuento'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Método de pago: transferencia'), findsOneWidget);
    expect(find.text('Monto pagado: \$38.00'), findsOneWidget);
    expect(find.text('Cobrar'), findsNothing);
    expect(find.text('Monto Recibido'), findsNothing);
    expect(find.text('Editar'), findsNothing);
    expect(find.text('Cancelar pedido'), findsNothing);
  });

  testWidgets('muestra carga mientras cada solicitud está pendiente',
      (tester) async {
    final client = _DelayedHistoryClient();
    await tester.pumpWidget(_history(client));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.text('Compras'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    client.compras.complete(_streamJson(<dynamic>[]));
    await tester.pumpAndSettle();
    expect(find.text('Todavía no tienes compras registradas'), findsOneWidget);

    client.pedidos.complete(_streamJson(<dynamic>[]));
    await tester.tap(find.text('Pedidos'));
    await tester.pumpAndSettle();
    expect(find.text('Todavía no tienes pedidos registrados'), findsOneWidget);
  });

  testWidgets('estados vacíos y layout de 320 px no desbordan', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final client = _EmptyHistoryClient();
    await tester.pumpWidget(_history(client));
    await tester.pumpAndSettle();
    expect(find.text('Todavía no tienes pedidos registrados'), findsOneWidget);
    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
    expect(find.text('Todavía no tienes compras registradas'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _EmptyHistoryClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(Stream.value(utf8.encode('[]')), 200);
}

class _DelayedHistoryClient extends http.BaseClient {
  final pedidos = Completer<http.StreamedResponse>();
  final compras = Completer<http.StreamedResponse>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url.path == '/api/v1/pedidos/') return pedidos.future;
    return compras.future;
  }
}

http.StreamedResponse _streamJson(Object value) => http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(value))),
      200,
    );
