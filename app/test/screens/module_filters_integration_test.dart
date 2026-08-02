import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:amazonfish/screens/modules_screens.dart';

class MockHttpFilterClient extends http.BaseClient {
  final Map<String, dynamic> endpoints;
  final List<String> requestedUrls = [];

  MockHttpFilterClient(this.endpoints);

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
  group('Filtros Integration Tests', () {
    late MockHttpFilterClient client;

    final mockPersonas = [
      {
        'id_persona': 'p1',
        'nombres': 'Jose',
        'apellidos': 'Perez',
        'identificacion': '111',
        'correo': 'a@a',
        'estado': true
      },
      {
        'id_persona': 'p2',
        'nombres': 'Maria',
        'apellidos': 'Gomez',
        'identificacion': '222',
        'correo': 'b@b',
        'estado': true
      },
    ];

    final mockUsuarios = [
      {
        'id_usuario': 'u1',
        'id_persona': 'p1',
        'username': 'jperez',
        'estado': true,
        'persona': {'nombres': 'Jose', 'apellidos': 'Perez'},
        'roles': [
          {
            'estado': true,
            'rol': {'nombre': 'administrador'}
          }
        ]
      },
      {
        'id_usuario': 'u2',
        'id_persona': 'p2',
        'username': 'mgomez',
        'estado': true,
        'persona': {'nombres': 'Maria', 'apellidos': 'Gomez'},
        'roles': [
          {
            'estado': true,
            'rol': {'nombre': 'vendedor'}
          }
        ]
      }
    ];

    final mockRoles = [
      {'id_rol': 'r1', 'nombre': 'administrador', 'estado': true},
      {'id_rol': 'r2', 'nombre': 'vendedor', 'estado': true},
      {'id_rol': 'r3', 'nombre': 'socio', 'estado': true},
    ];

    final mockProductosAll = [
      {'id_producto': 'prod1', 'nombre': 'Bala 1', 'estado': true},
      {'id_producto': 'prod2', 'nombre': 'Med 1', 'estado': true},
    ];
    final mockProductosEquipo = [
      {'id_producto': 'prod3', 'nombre': 'Equ 1', 'estado': true},
    ];
    final mockProductosBalanceado = [
      {'id_producto': 'prod1', 'nombre': 'Bala 1', 'estado': true},
    ];

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      client = MockHttpFilterClient({
        '/api/v1/personas/': mockPersonas,
        '/api/v1/usuarios/': mockUsuarios,
        '/api/v1/roles/': mockRoles,
        'https://amazonfish-backend.onrender.com/api/v1/productos/':
            mockProductosAll,
        'https://amazonfish-backend.onrender.com/api/v1/productos/?tipo=equipo':
            mockProductosEquipo,
        'https://amazonfish-backend.onrender.com/api/v1/productos/?tipo=balanceado':
            mockProductosBalanceado,
      });
    });

    Widget createPersonasUsuarios() {
      return MaterialApp(
        home: Scaffold(
          body: PersonasUsuariosModule(httpClient: client),
        ),
      );
    }

    Widget createRoles() {
      return MaterialApp(
        home: Scaffold(
          body: RolesPermisosModule(httpClient: client),
        ),
      );
    }

    Widget createInventario() {
      return MaterialApp(
        home: Scaffold(
          body: InventarioModule(httpClient: client),
        ),
      );
    }

    testWidgets('Personas: buscar por nombre y filtrar por rol',
        (tester) async {
      await tester.pumpWidget(createPersonasUsuarios());
      await tester.pumpAndSettle();

      for (final widget in tester.allWidgets) { 
        if (widget is Text) print('Text: ${widget.data}'); 
      }
      expect(find.text('Jose Perez'), findsWidgets);
      expect(find.text('Maria Gomez'), findsOneWidget);

      final searchFields = find.byKey(const Key('searchField'));
      await tester.enterText(searchFields.first, 'Jose');
      await tester.pumpAndSettle();

      expect(find.text('Jose Perez'), findsOneWidget);
      expect(find.text('Maria Gomez'), findsNothing);

      await tester.enterText(searchFields.first, '');
      await tester.pumpAndSettle();

      final dropdowns = find.byKey(const Key('filterDropdown'));
      await tester.tap(dropdowns.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vendedor').last);
      await tester.pumpAndSettle();

      expect(find.text('Jose Perez'), findsNothing);
      expect(find.text('Maria Gomez'), findsOneWidget);
    });

    testWidgets('Usuarios: buscar por username y filtrar', (tester) async {
      await tester.pumpWidget(createPersonasUsuarios());
      await tester.pumpAndSettle();

      // Tap "Usuarios" tab
      await tester.tap(find.text('Usuarios'));
      await tester.pumpAndSettle();

      expect(find.text('jperez'), findsWidgets);
      expect(find.text('mgomez'), findsWidgets);

      final searchFields = find.byKey(const Key('searchField'));
      await tester.enterText(searchFields.last, 'mgomez');
      await tester.pumpAndSettle();

      expect(find.text('jperez'), findsNothing);
      expect(find.text('mgomez'), findsWidgets);

      await tester.enterText(searchFields.last, '');
      await tester.pumpAndSettle();

      final dropdowns = find.byKey(const Key('filterDropdown'));
      await tester.tap(dropdowns.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Administrador').last);
      await tester.pumpAndSettle();

      expect(find.text('jperez'), findsWidgets);
      expect(find.text('mgomez'), findsNothing);
    });

    testWidgets('Roles: búsqueda y filtro', (tester) async {
      await tester.pumpWidget(createRoles());
      await tester.pumpAndSettle();

      expect(find.text('jperez'), findsWidgets);
      expect(find.text('mgomez'), findsWidgets);

      await tester.enterText(find.byKey(const Key('searchField')), 'jperez');
      await tester.pumpAndSettle();

      expect(find.text('jperez'), findsWidgets);
      expect(find.text('mgomez'), findsNothing);

      await tester.enterText(find.byKey(const Key('searchField')), '');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('filterDropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vendedor').last);
      await tester.pumpAndSettle();

      expect(find.text('jperez'), findsNothing);
      expect(find.text('mgomez'), findsWidgets);
    });

    testWidgets('Inventario: consulta API real para el tipo, búsqueda local',
        (tester) async {
      await tester.pumpWidget(createInventario());
      await tester.pumpAndSettle();

      // Should have 2 products (from mockProductosAll)
      expect(find.text('Bala 1'), findsWidgets);
      expect(find.text('Med 1'), findsOneWidget);
      final reqCountInitial = client.requestedUrls.length;

      // Type text: local filter, no new requests
      await tester.enterText(find.byKey(const Key('searchField')), 'Bala');
      await tester.pumpAndSettle();

      expect(find.text('Bala 1'), findsWidgets);
      expect(find.text('Med 1'), findsNothing);
      expect(client.requestedUrls.length, reqCountInitial);

      await tester.enterText(
          find.byKey(const Key('searchField')), 'Inexistente 123');
      await tester.pumpAndSettle();
      expect(find.text('No se encontraron productos.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('searchField')), '');
      await tester.pumpAndSettle();

      // Change dropdown: makes new request
      await tester.tap(find.byKey(const Key('filterDropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Equipo').last);
      await tester.pumpAndSettle();

      expect(client.requestedUrls.length, reqCountInitial + 1);
      expect(client.requestedUrls.last, contains('tipo=equipo'));
      expect(find.text('Equ 1'), findsOneWidget);
    });
  });
}
