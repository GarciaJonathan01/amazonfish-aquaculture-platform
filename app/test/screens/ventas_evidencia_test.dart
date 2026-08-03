import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:amazonfish/screens/modules_screens.dart';
import 'package:amazonfish/services/payment_evidence_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Picker implements PaymentEvidencePicker {
  _Picker(this.results);

  final List<XFile?> results;
  int calls = 0;

  @override
  Future<XFile?> pickFromGallery() async => results[calls++];
}

class _DelayedPicker implements PaymentEvidencePicker {
  final result = Completer<XFile?>();

  @override
  Future<XFile?> pickFromGallery() => result.future;
}

class _PaymentClient extends http.BaseClient {
  _PaymentClient({
    this.paymentStatus = 201,
    this.delayPayment = false,
    this.invalidPaymentBody = false,
    this.throwPaymentError = false,
  });

  final int paymentStatus;
  final bool delayPayment;
  final bool invalidPaymentBody;
  final bool throwPaymentError;
  final List<http.BaseRequest> requests = [];
  final Completer<void> release = Completer<void>();

  int get paymentCount => requests
      .where((r) => r.url.path.startsWith('/api/v1/ventas/pagar/'))
      .length;
  int get orderLoads => requests
      .where((r) => r.url.path == '/api/v1/pedidos/')
      .length;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    if (request.url.path == '/api/v1/pedidos/') {
      return _json([_order]);
    }
    if (request.url.path.startsWith('/api/v1/ventas/pagar/')) {
      if (delayPayment) await release.future;
      if (throwPaymentError) throw http.ClientException('sin red');
      if (paymentStatus == 201) {
        return _json({
          'id_venta': 'venta-123456',
          'fecha_venta': '2026-08-02T12:00:00Z',
          'metodo_pago': 'efectivo',
          'pedido': _order,
        }, 201);
      }
      if (invalidPaymentBody) {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{json inválido')),
          paymentStatus,
        );
      }
      return _json({'detail': 'Evidencia inválida'}, paymentStatus);
    }
    return _json({}, 404);
  }

  http.StreamedResponse _json(Object value, [int status = 200]) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(value))),
        status,
        headers: const {'content-type': 'application/json'},
      );

  static final _order = {
    'id_pedido': 'pedido-123456',
    'fecha_pedido': '2026-08-01T12:00:00Z',
    'subtotal': 20,
    'descuento': 0,
    'total': 20,
    'detalles': [
      {
        'cantidad': 2,
        'precio_unitario': 10,
        'subtotal': 20,
        'producto': {'nombre': 'Tilapia', 'unidad_medida': 'kg'},
      }
    ],
  };
}

final _validImage = XFile.fromData(
  Uint8List.fromList(const [
    137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
    0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137,
  ]),
  path: r'C:\private\evidencia.png',
  name: 'evidencia.png',
  mimeType: 'image/png',
);

final _replacementImage = XFile.fromData(
  Uint8List.fromList(const [1, 2, 3, 4]),
  path: r'C:\private\reemplazo.webp',
  name: 'reemplazo.webp',
  mimeType: 'image/webp',
);

Widget _app(_PaymentClient client, PaymentEvidencePicker picker) => MaterialApp(
      home: Scaffold(
        body: VentasModule(httpClient: client, evidencePicker: picker),
      ),
    );

Future<void> _openCharge(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.tap(find.text('Cobrar'));
  await tester.pumpAndSettle();
}

Future<void> _selectTransfer(WidgetTester tester) async {
  await tester.tap(find.text('Efectivo').last);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Transferencia Bancaria').last);
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'af_token': 'pay-token'}));

  group('normalización multiplataforma del nombre', () {
    for (final path in [
      r'C:\private\evidencia.png',
      'C:/private/evidencia.png',
      '/home/user/evidencia.png',
      'evidencia.png',
    ]) {
      test('$path devuelve solo evidencia.png', () {
        expect(normalizePaymentEvidenceFilename(path), 'evidencia.png');
      });
    }

    test('elimina CR, LF y otros caracteres de control', () {
      expect(
        normalizePaymentEvidenceFilename('C:/private/evi\rden\ncia.png'),
        'evidencia.png',
      );
    });

    test('nombre vacío o sin segmento usa fallback controlado', () {
      expect(normalizePaymentEvidenceFilename(''), 'evidencia');
      expect(normalizePaymentEvidenceFilename('C:/private/'), 'evidencia');
    });
  });

  testWidgets('efectivo oculta selector y envía multipart sin archivo',
      (tester) async {
    final client = _PaymentClient();
    await tester.pumpWidget(_app(client, _Picker(const [])));
    await _openCharge(tester);
    expect(find.text('Seleccionar imagen'), findsNothing);
    await tester.tap(find.text('Completar Transacción'));
    await tester.pumpAndSettle();

    expect(client.paymentCount, 1);
    final request = client.requests.whereType<http.MultipartRequest>().single;
    expect(request.fields['metodo_pago'], 'efectivo');
    expect(request.fields['monto_pagado'], '20.0');
    expect(request.files, isEmpty);
    expect(request.headers['Authorization'], 'Bearer pay-token');
    expect(request.headers['Content-Type'], isNot('application/json'));
    expect(client.orderLoads, 2);
    expect(find.text('PROFORMA DIGITAL'), findsOneWidget);
  });

  testWidgets('transferencia exige evidencia y no cierra ante validación',
      (tester) async {
    final client = _PaymentClient();
    await tester.pumpWidget(_app(client, _Picker(const [])));
    await _openCharge(tester);
    await _selectTransfer(tester);
    expect(find.text('Evidencia de transferencia *'), findsOneWidget);
    expect(find.text('Seleccionar imagen'), findsOneWidget);
    await tester.tap(find.text('Completar Transacción'));
    await tester.pump();
    expect(find.text('Selecciona la evidencia de transferencia'), findsOneWidget);
    expect(find.text('Procesar Cobro'), findsOneWidget);
    expect(client.paymentCount, 0);
  });

  testWidgets('transferencia válida envía bytes con el contrato exacto',
      (tester) async {
    final client = _PaymentClient();
    await tester.pumpWidget(_app(client, _Picker([_validImage])));
    await _openCharge(tester);
    await _selectTransfer(tester);
    await _tapVisible(tester, find.text('Seleccionar imagen'));
    expect(
      tester.widgetList<Text>(find.byType(Text)).map((text) => text.data),
      contains('evidencia.png'),
    );
    expect(find.text(r'C:\private\evidencia.png'), findsNothing);
    await tester.tap(find.text('Completar Transacción'));
    await tester.pumpAndSettle();

    final request = client.requests.whereType<http.MultipartRequest>().single;
    expect(request.fields, {'metodo_pago': 'transferencia', 'monto_pagado': '20.0'});
    expect(request.files, hasLength(1));
    expect(request.files.single.field, 'evidencia');
    expect(request.files.single.filename, 'evidencia.png');
    expect(request.files.single.filename, isNot(contains(r'C:\private')));
    expect(request.fields.values.where((v) => v.contains(r'\')), isEmpty);
    expect(request.headers['Authorization'], 'Bearer pay-token');
    expect(request.headers['Content-Type'], isNot('application/json'));
    expect(request.headers.values, isNot(contains('multipart/form-data')));
  });

  testWidgets('archivo vacío y mayor de 5 MB se rechazan sin request',
      (tester) async {
    final empty = XFile.fromData(Uint8List(0), name: 'vacía.png');
    final tooLarge = XFile.fromData(Uint8List(5 * 1024 * 1024 + 1), name: 'grande.webp');
    final client = _PaymentClient();
    await tester.pumpWidget(_app(client, _Picker([empty, tooLarge])));
    await _openCharge(tester);
    await _selectTransfer(tester);
    await _tapVisible(tester, find.text('Seleccionar imagen'));
    expect(find.text('La evidencia seleccionada está vacía'), findsOneWidget);
    await _tapVisible(tester, find.text('Seleccionar imagen'));
    expect(find.text('La evidencia no puede superar 5 MB'), findsOneWidget);
    expect(client.paymentCount, 0);
  });

  testWidgets('cancelar picker conserva y efectivo limpia la selección',
      (tester) async {
    final client = _PaymentClient();
    await tester.pumpWidget(_app(client, _Picker([_validImage, null])));
    await _openCharge(tester);
    await _selectTransfer(tester);
    await _tapVisible(tester, find.text('Seleccionar imagen'));
    await _tapVisible(tester, find.text('Reemplazar imagen'));
    expect(find.text('evidencia.png'), findsOneWidget);
    expect(find.text(r'C:\private\evidencia.png'), findsNothing);

    await tester.tap(find.text('Transferencia Bancaria').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Efectivo').last);
    await tester.pumpAndSettle();
    expect(find.text('evidencia.png'), findsNothing);
    await _selectTransfer(tester);
    await tester.tap(find.text('Completar Transacción'));
    await tester.pump();
    expect(find.text('Selecciona la evidencia de transferencia'), findsOneWidget);
  });

  testWidgets('422 muestra detail y no permite doble envío', (tester) async {
    final client = _PaymentClient(paymentStatus: 422, delayPayment: true);
    await tester.pumpWidget(_app(client, _Picker(const [])));
    await _openCharge(tester);
    final submit = find.text('Completar Transacción');
    await tester.tap(submit);
    await tester.tap(submit, warnIfMissed: false);
    client.release.complete();
    await tester.pumpAndSettle();
    expect(find.text('Evidencia inválida'), findsOneWidget);
    expect(find.text('Procesar Cobro'), findsOneWidget);
    expect(client.paymentCount, 1);
  });

  testWidgets('quitar, reemplazar y reabrir no conservan evidencia',
      (tester) async {
    final client = _PaymentClient();
    await tester.pumpWidget(
      _app(client, _Picker([_validImage, _replacementImage])),
    );
    await _openCharge(tester);
    await _selectTransfer(tester);
    await _tapVisible(tester, find.text('Seleccionar imagen'));
    expect(find.text('evidencia.png'), findsOneWidget);

    await _tapVisible(tester, find.byTooltip('Quitar evidencia'));
    expect(find.text('evidencia.png'), findsNothing);
    expect(find.text('Seleccionar imagen'), findsOneWidget);

    await _tapVisible(tester, find.text('Seleccionar imagen'));
    expect(find.text('reemplazo.webp'), findsOneWidget);
    expect(find.text(r'C:\private\reemplazo.webp'), findsNothing);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cobrar'));
    await tester.pumpAndSettle();
    await _selectTransfer(tester);
    expect(find.text('reemplazo.webp'), findsNothing);
    expect(find.text('Seleccionar imagen'), findsOneWidget);
  });

  testWidgets('JSON inválido del error mantiene el diálogo utilizable',
      (tester) async {
    final client = _PaymentClient(
      paymentStatus: 500,
      invalidPaymentBody: true,
    );
    await tester.pumpWidget(_app(client, _Picker(const [])));
    await _openCharge(tester);
    await tester.tap(find.text('Completar Transacción'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo registrar la venta.'), findsOneWidget);
    expect(find.text('Procesar Cobro'), findsOneWidget);
    expect(find.text('Completar Transacción'), findsOneWidget);
    expect(client.paymentCount, 1);
  });

  testWidgets('error de red restaura el estado y no cierra el diálogo',
      (tester) async {
    final client = _PaymentClient(throwPaymentError: true);
    await tester.pumpWidget(_app(client, _Picker(const [])));
    await _openCharge(tester);
    await tester.tap(find.text('Completar Transacción'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo registrar la venta.'), findsOneWidget);
    expect(find.text('Completar Transacción'), findsOneWidget);
    expect(client.paymentCount, 1);
  });

  testWidgets('cerrar mientras la galería está abierta no actualiza un diálogo desmontado',
      (tester) async {
    final picker = _DelayedPicker();
    await tester.pumpWidget(_app(_PaymentClient(), picker));
    await _openCharge(tester);
    await _selectTransfer(tester);
    await tester.ensureVisible(find.text('Seleccionar imagen'));
    await tester.tap(find.text('Seleccionar imagen'));
    await tester.pump();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    picker.result.complete(_validImage);
    await tester.pumpAndSettle();
    expect(find.text('Procesar Cobro'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
