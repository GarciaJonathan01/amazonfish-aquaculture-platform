import 'dart:convert';
import 'dart:typed_data';

import 'package:amazonfish/screens/modules_screens.dart';
import 'package:amazonfish/widgets/private_evidence_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _EvidenceClient extends http.BaseClient {
  _EvidenceClient(this.statuses);

  final List<int> statuses;
  final List<http.BaseRequest> requests = [];
  int index = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final status = statuses[index < statuses.length ? index++ : statuses.length - 1];
    if (status == 200) {
      return http.StreamedResponse(
        Stream.value(_onePixelPng),
        200,
        headers: const {'content-type': 'image/webp'},
      );
    }
    return http.StreamedResponse(Stream.value(const <int>[]), status);
  }
}

class _EmptyEvidenceClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(Stream.value(const <int>[]), 200);
}

class _ThrowingEvidenceClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      throw http.ClientException('sin red');
}

final Uint8List _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

Widget _viewer(_EvidenceClient client) => MaterialApp(
      home: Scaffold(
        body: PrivateEvidenceViewer(
          client: client,
          baseUrl: 'https://local.test',
          idVenta: 'venta-42',
          headersProvider: () async => const {'Authorization': 'Bearer token'},
        ),
      ),
    );

void main() {
  testWidgets('200 usa id, Authorization e Image.memory', (tester) async {
    final client = _EvidenceClient([200]);
    await tester.pumpWidget(_viewer(client));
    await tester.pumpAndSettle();
    expect(client.requests, hasLength(1));
    expect(client.requests.single.url.path, '/api/v1/ventas/venta-42/evidencia');
    expect(client.requests.single.headers['Authorization'], 'Bearer token');
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<MemoryImage>());
    expect(find.textContaining('evidencia_path'), findsNothing);
  });

  testWidgets('403 muestra mensaje de permisos', (tester) async {
    await tester.pumpWidget(_viewer(_EvidenceClient([403])));
    await tester.pumpAndSettle();
    expect(find.text('No tienes permiso para consultar esta evidencia'), findsOneWidget);
  });

  testWidgets('404 muestra mensaje de ausencia', (tester) async {
    await tester.pumpWidget(_viewer(_EvidenceClient([404])));
    await tester.pumpAndSettle();
    expect(find.text('La venta no tiene una evidencia disponible'), findsOneWidget);
  });

  testWidgets('200 con cuerpo vacío muestra error general', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PrivateEvidenceViewer(
          client: _EmptyEvidenceClient(),
          baseUrl: 'https://local.test',
          idVenta: 'venta-vacia',
          headersProvider: () async => const {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo cargar la evidencia'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('error de red muestra mensaje general', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PrivateEvidenceViewer(
          client: _ThrowingEvidenceClient(),
          baseUrl: 'https://local.test',
          idVenta: 'venta-red',
          headersProvider: () async => const {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo cargar la evidencia'), findsOneWidget);
  });

  testWidgets('error general permite un único GET adicional al reintentar',
      (tester) async {
    final client = _EvidenceClient([500, 200]);
    await tester.pumpWidget(_viewer(client));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo cargar la evidencia'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(client.requests, hasLength(2));
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('visor no desborda a 320 px', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(_viewer(_EvidenceClient([200])));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reportes descarga evidencia solamente al pulsar el botón',
      (tester) async {
    SharedPreferences.setMockInitialValues({'af_token': 'report-token'});
    final client = _ReportEvidenceClient();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ReportesModule(httpClient: client)),
    ));
    await tester.pumpAndSettle();
    expect(client.evidenceRequests, 0);
    await tester.tap(find.text('Últimas Transacciones'));
    await tester.pumpAndSettle();
    expect(find.text('Mostrar evidencia'), findsOneWidget);
    expect(find.text('\$10'), findsOneWidget);
    expect(find.textContaining('Ana Mar @socio'), findsOneWidget);
    expect(find.text('Fecha: 2026-08-02'), findsOneWidget);
    expect(find.text('Método: transferencia'), findsOneWidget);
    await tester.tap(find.text('Mostrar evidencia'));
    await tester.pumpAndSettle();
    expect(client.evidenceRequests, 1);
    expect(find.text('Evidencia de transferencia'), findsOneWidget);
    expect(find.textContaining('Detalle del Pedido'), findsNothing);
  });

  testWidgets('cerrar y reabrir crea un visor nuevo sin conservar bytes',
      (tester) async {
    final client = _EvidenceClient([200, 200]);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showPrivateEvidenceDialog(
            context: context,
            client: client,
            baseUrl: 'https://local.test',
            idVenta: 'venta-42',
            headersProvider: () async => const {},
          ),
          child: const Text('Abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(client.requests, hasLength(2));
  });
}

class _ReportEvidenceClient extends http.BaseClient {
  int evidenceRequests = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    Object body = <dynamic>[];
    if (request.url.path == '/api/v1/usuarios/') {
      body = [
        {
          'id_usuario': 'u1',
          'username': 'socio',
          'persona': {'nombres': 'Ana', 'apellidos': 'Mar'},
        }
      ];
    } else if (request.url.path == '/api/v1/pedidos/') {
      body = [
        {
          'id_pedido': 'pedido-123456',
          'id_usuario': 'u1',
          'estado': 'pagado',
          'fecha_pedido': '2026-08-01T00:00:00Z',
          'subtotal': 10,
          'descuento': 0,
          'total': 10,
          'detalles': <dynamic>[],
        }
      ];
    } else if (request.url.path == '/api/v1/ventas/') {
      body = [
        {
          'id_venta': 'venta-123456',
          'fecha_venta': '2026-08-02T00:00:00Z',
          'metodo_pago': 'transferencia',
          'monto_pagado': 10,
          'tiene_evidencia': true,
          'pedido': {
            'id_pedido': 'pedido-123456',
            'id_usuario': 'u1',
          },
        }
      ];
    } else if (request.url.path == '/api/v1/ventas/venta-123456/evidencia') {
      evidenceRequests++;
      return http.StreamedResponse(Stream.value(_onePixelPng), 200);
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      200,
      headers: const {'content-type': 'application/json'},
    );
  }
}
