import 'dart:convert';

import 'package:amazonfish/screens/modules_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _ReportClient extends http.BaseClient {
  _ReportClient(this.products, {this.sales = const []});

  final List<dynamic> products;
  final List<dynamic> sales;
  final List<Uri> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request.url);
    final data = switch (request.url.path) {
      '/api/v1/productos/' => products,
      '/api/v1/ventas/' => sales,
      _ => <dynamic>[],
    };
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(data))),
      200,
      headers: const {'content-type': 'application/json'},
    );
  }
}

Widget _app(_ReportClient client) => MaterialApp(
      home: Scaffold(body: ReportesModule(httpClient: client)),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'af_token': 'token'}));

  testWidgets('KPI conserva alertas reales, datos y orden requerido', (tester) async {
    final client = _ReportClient([
      {
        'nombre': 'Zulu',
        'codigo_producto': 'Z-1',
        'tipo_producto': 'Balanceado',
        'stock_actual': 2,
        'stock_minimo': 5,
        'unidad_medida': 'kg',
      },
      {
        'nombre': 'Beta',
        'codigo_producto': 'B-1',
        'tipo_producto': 'Equipo',
        'stock_actual': 1,
        'stock_minimo': 9,
        'unidad_medida': 'u',
      },
      {
        'nombre': 'Alfa',
        'codigo_producto': 'A-1',
        'tipo_producto': 'Equipo',
        'stock_actual': 0,
        'stock_minimo': 8,
        'unidad_medida': 'u',
      },
      {'nombre': 'Exacto', 'stock_actual': 5, 'stock_minimo': 5},
      {'nombre': 'Inválido', 'stock_actual': 'x', 'stock_minimo': 5},
    ]);
    await tester.pumpWidget(_app(client));
    await tester.pumpAndSettle();

    expect(find.text('Productos en Alerta'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Total Recaudado'), findsOneWidget);
    expect(find.text('Ventas Realizadas'), findsOneWidget);
    expect(find.text('Ver productos'), findsOneWidget);

    await tester.tap(find.text('Ver productos'));
    await tester.pumpAndSettle();

    expect(find.text('Productos en alerta (3)'), findsOneWidget);
    expect(find.text('Alfa'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Zulu'), findsOneWidget);
    expect(find.text('Exacto'), findsNothing);
    expect(find.text('Inválido'), findsNothing);
    expect(find.text('Stock actual: 2 kg'), findsOneWidget);
    expect(find.text('Mínimo: 5 kg'), findsOneWidget);
    expect(find.text('Faltan: 3 kg'), findsOneWidget);
    expect(find.byIcon(Icons.inventory_2_outlined), findsNWidgets(3));

    final alfaY = tester.getTopLeft(find.text('Alfa')).dy;
    final betaY = tester.getTopLeft(find.text('Beta')).dy;
    final zuluY = tester.getTopLeft(find.text('Zulu')).dy;
    expect(alfaY, lessThan(betaY));
    expect(betaY, lessThan(zuluY));
    expect(tester.takeException(), isNull);
  });

  testWidgets('sin alertas presenta el estado vacío', (tester) async {
    await tester.pumpWidget(_app(_ReportClient([
      {'nombre': 'Normal', 'stock_actual': 5, 'stock_minimo': 5},
    ])));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver productos'));
    await tester.pumpAndSettle();
    expect(find.text('Productos en alerta (0)'), findsOneWidget);
    expect(find.text('No hay productos con stock bajo'), findsOneWidget);
  });

  testWidgets('no solicita imágenes hasta abrir el detalle', (tester) async {
    final client = _ReportClient([
      {
        'nombre': 'Con imagen',
        'stock_actual': 1,
        'stock_minimo': 2,
        'imagen_url': 'https://example.invalid/large.png',
      },
    ]);
    await tester.pumpWidget(_app(client));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(client.requests.length, 4);
  });

  testWidgets(
      'negativos son válidos, null texto y NaN no fallan, imagen rota usa fallback y KPI no cambia',
      (tester) async {
    final client = _ReportClient(
      [
        {
          'nombre': 'Stock negativo',
          'codigo_producto': 'NEG-1',
          'tipo_producto': 'insumo',
          'stock_actual': -2,
          'stock_minimo': 5,
          'unidad_medida': 'kg',
          'imagen_url': 'https://example.invalid/imagen-rota.png',
        },
        {'nombre': 'Null', 'stock_actual': null, 'stock_minimo': 5},
        {'nombre': 'Texto', 'stock_actual': 'texto', 'stock_minimo': 5},
        {'nombre': 'NaN', 'stock_actual': 'NaN', 'stock_minimo': 5},
      ],
      sales: const [
        {'monto_pagado': 10},
        {'monto_pagado': 15},
      ],
    );
    await tester.pumpWidget(_app(client));
    await tester.pumpAndSettle();

    expect(find.text('\$25.00'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    await tester.tap(find.text('Ver productos'));
    await tester.pumpAndSettle();
    expect(find.text('Productos en alerta (1)'), findsOneWidget);
    expect(find.text('Stock negativo'), findsOneWidget);
    expect(find.text('Faltan: 7 kg'), findsOneWidget);
    expect(find.text('Null'), findsNothing);
    expect(find.text('Texto'), findsNothing);
    expect(find.text('NaN'), findsNothing);
    expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('layout de alertas no desborda a 320 px', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(_app(_ReportClient([
      {
        'nombre': 'Balanceado Tilapia con nombre muy extenso',
        'codigo_producto': 'PROD-BAL-2026-0001',
        'tipo_producto': 'Balanceado de crecimiento',
        'stock_actual': 2,
        'stock_minimo': 5,
        'unidad_medida': 'kilogramos',
      },
    ])));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ver productos'));
    await tester.tap(find.text('Ver productos'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
