import 'dart:async';
import 'dart:convert';

import 'package:amazonfish/screens/modules_screens.dart';
import 'package:amazonfish/utils/password_policy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _ManagementClient extends http.BaseClient {
  _ManagementClient({
    this.longPersonName = false,
    this.createUserStatus = 201,
    this.assignStatus = 201,
    this.removeStatus = 204,
    this.invalidErrorJson = false,
    this.throwOnRoleMutation = false,
    this.rolesGate,
  });

  final bool longPersonName;
  final int createUserStatus;
  final int assignStatus;
  final int removeStatus;
  final bool invalidErrorJson;
  final bool throwOnRoleMutation;
  final Completer<void>? rolesGate;

  final requests = <http.BaseRequest>[];
  final submittedUsers = <Map<String, dynamic>>[];
  final assignmentBodies = <Map<String, dynamic>>[];
  int usersGetCount = 0;
  int assignmentCalls = 0;

  List<Map<String, dynamic>> roles = [
    {'id_rol': 'r-admin', 'nombre': 'administrador', 'estado': true},
    {'id_rol': 'r-seller', 'nombre': 'vendedor', 'estado': true},
    {'id_rol': 'r-partner', 'nombre': 'socio', 'estado': true},
  ];

  List<Map<String, dynamic>> users = [
    {
      'id_usuario': 'u-none',
      'id_persona': 'p1',
      'username': 'sin_rol',
      'estado': true,
      'persona': {'nombres': 'Usuario', 'apellidos': 'Sin Rol'},
      'roles': <dynamic>[],
    },
    {
      'id_usuario': 'u-partner',
      'id_persona': 'p2',
      'username': 'socio_activo',
      'estado': true,
      'persona': {'nombres': 'Socio', 'apellidos': 'Activo'},
      'roles': [
        {
          'id_usuario_rol': 'ur-partner',
          'id_usuario': 'u-partner',
          'id_rol': 'r-partner',
          'estado': true,
          'rol': {'id_rol': 'r-partner', 'nombre': 'socio'}
        },
        {
          'id_usuario_rol': 'ur-seller-old',
          'id_usuario': 'u-partner',
          'id_rol': 'r-seller',
          'estado': false,
          'rol': {'id_rol': 'r-seller', 'nombre': 'vendedor'}
        },
      ],
    },
  ];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final path = request.url.path;
    if (request.method == 'GET' && path == '/api/v1/personas/') {
      final longName = List.filled(12, 'NombreExtremadamenteLargo').join();
      return _json([
        {
          'id_persona': 'p1',
          'nombres': longPersonName ? longName : 'Persona',
          'apellidos': longPersonName ? 'ApellidoMuyLargo' : 'Disponible',
          'identificacion': '1',
          'correo': 'persona@test.local',
          'estado': true,
        }
      ]);
    }
    if (request.method == 'GET' && path == '/api/v1/usuarios/') {
      usersGetCount++;
      return _json(users);
    }
    if (request.method == 'GET' && path == '/api/v1/roles/') {
      if (rolesGate != null) await rolesGate!.future;
      return _json(roles);
    }
    if (request.method == 'POST' && path == '/api/v1/usuarios/') {
      final body = jsonDecode((request as http.Request).body) as Map<String, dynamic>;
      submittedUsers.add(body);
      if (createUserStatus != 201) return _error(createUserStatus);
      return _json({'id_usuario': 'created'}, 201);
    }
    if (request.method == 'POST' && path == '/api/v1/roles/asignar') {
      assignmentCalls++;
      if (throwOnRoleMutation) throw Exception('sin conexión');
      final body = jsonDecode((request as http.Request).body) as Map<String, dynamic>;
      assignmentBodies.add(body);
      if (assignStatus != 200 && assignStatus != 201) return _error(assignStatus);
      _activateRole(body['id_usuario'] as String, body['id_rol'] as String);
      return _json({'estado': true}, assignStatus);
    }
    if (request.method == 'DELETE' && path.startsWith('/api/v1/roles/remover/')) {
      if (throwOnRoleMutation) throw Exception('sin conexión');
      if (removeStatus != 204) return _error(removeStatus);
      final assignmentId = path.split('/').last;
      for (final user in users) {
        for (final role in user['roles'] as List<dynamic>) {
          if (role['id_usuario_rol'] == assignmentId) role['estado'] = false;
        }
      }
      return http.StreamedResponse(const Stream.empty(), 204);
    }
    return _json(<dynamic>[]);
  }

  void _activateRole(String userId, String roleId) {
    final user = users.firstWhere((item) => item['id_usuario'] == userId);
    final userRoles = user['roles'] as List<dynamic>;
    final role = roles.firstWhere((item) => item['id_rol'] == roleId);
    final existing = userRoles.cast<Map<String, dynamic>?>().firstWhere(
          (item) => item?['id_rol'] == roleId,
          orElse: () => null,
        );
    if (existing != null) {
      existing['estado'] = true;
      return;
    }
    userRoles.add({
      'id_usuario_rol': 'ur-${role['nombre']}',
      'id_usuario': userId,
      'id_rol': roleId,
      'estado': true,
      'rol': {'id_rol': roleId, 'nombre': role['nombre']},
    });
  }

  http.StreamedResponse _error(int status) => invalidErrorJson
      ? http.StreamedResponse(Stream.value(utf8.encode('<html>error</html>')), status)
      : _json({'detail': 'Error controlado $status'}, status);

  http.StreamedResponse _json(Object body, [int status = 200]) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(body))),
        status,
        headers: const {'content-type': 'application/json'},
      );
}

Widget _peopleApp(_ManagementClient client) => MaterialApp(
      home: PersonasUsuariosModule(httpClient: client),
    );

Widget _rolesApp(_ManagementClient client) => MaterialApp(
      home: RolesPermisosModule(httpClient: client),
    );

Future<void> _openNewUser(WidgetTester tester, _ManagementClient client) async {
  await tester.pumpWidget(_peopleApp(client));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Usuarios'));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(FloatingActionButton));
  await tester.pumpAndSettle();
}

Future<void> _openRoleDialog(
  WidgetTester tester,
  _ManagementClient client, {
  int userIndex = 0,
}) async {
  await tester.pumpWidget(_rolesApp(client));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.edit).at(userIndex));
  await tester.pumpAndSettle();
}

Future<void> _selectRole(WidgetTester tester, String title, bool value) async {
  final tile = tester.widget<CheckboxListTile>(
    find.widgetWithText(CheckboxListTile, title),
  );
  if (tile.value != value) {
    await tester.tap(find.text(title));
    await tester.pump();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'af_token': 'token'}));

  testWidgets('Nuevo Usuario es adaptable y conserva nombre corto', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await _openNewUser(tester, _ManagementClient());
    expect(find.text('Persona Disponible'), findsWidgets);
    expect(find.text(passwordPolicyHelp), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nombre largo usa ellipsis sin overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await _openNewUser(tester, _ManagementClient(longPersonName: true));
    final ellipsized = tester.widgetList<Text>(find.byType(Text)).where(
          (text) => text.data?.contains('NombreExtremadamenteLargo') == true,
        );
    expect(ellipsized, isNotEmpty);
    expect(ellipsized.every((text) => text.maxLines == 1), isTrue);
    expect(ellipsized.every((text) => text.overflow == TextOverflow.ellipsis), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('teclado visible no desborda Nuevo Usuario', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await _openNewUser(tester, _ManagementClient());
    await tester.tap(find.byType(TextFormField).last);
    tester.view.viewInsets = const FakeViewPadding(bottom: 360);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('contraseña inválida no envía y mantiene ayuda', (tester) async {
    final client = _ManagementClient();
    await _openNewUser(tester, client);
    await tester.enterText(find.byType(TextFormField).at(0), 'usuario');
    await tester.enterText(find.byType(TextFormField).at(1), 'SinNumero!');
    await tester.tap(find.text('Guardar'));
    await tester.pump();
    expect(client.submittedUsers, isEmpty);
    expect(find.text('Nuevo Usuario'), findsOneWidget);
    expect(find.text(passwordPolicyHelp), findsOneWidget);
  });

  testWidgets('contraseña válida crea usuario', (tester) async {
    final client = _ManagementClient();
    await _openNewUser(tester, client);
    await tester.enterText(find.byType(TextFormField).at(0), 'usuario');
    await tester.enterText(find.byType(TextFormField).at(1), 'Usuario1!');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(client.submittedUsers, hasLength(1));
    expect(client.submittedUsers.single['password'], 'Usuario1!');
    expect(find.text('Usuario creado correctamente'), findsOneWidget);
  });

  testWidgets('error backend mantiene Nuevo Usuario abierto', (tester) async {
    final client = _ManagementClient(createUserStatus: 500, invalidErrorJson: true);
    await _openNewUser(tester, client);
    await tester.enterText(find.byType(TextFormField).at(0), 'usuario');
    await tester.enterText(find.byType(TextFormField).at(1), 'Usuario1!');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo Usuario'), findsOneWidget);
    expect(find.text('No se pudo crear el usuario'), findsOneWidget);
  });

  testWidgets('tarjetas distinguen roles activos, socio y Ninguno', (tester) async {
    await tester.pumpWidget(_rolesApp(_ManagementClient()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Roles activos: Ninguno'), findsOneWidget);
    expect(find.textContaining('Roles activos: socio'), findsOneWidget);
    expect(find.textContaining('Roles activos: socio, vendedor'), findsNothing);
  });

  for (final status in [201, 200]) {
    testWidgets('asignación $status confirma éxito, recarga y actualiza tarjeta', (tester) async {
      final client = _ManagementClient(assignStatus: status);
      await _openRoleDialog(tester, client);
      await _selectRole(tester, 'Vendedor', true);
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(client.assignmentBodies, hasLength(1));
      expect(client.assignmentBodies.single, {
        'id_usuario': 'u-none',
        'id_rol': 'r-seller',
      });
      expect(client.usersGetCount, 2);
      expect(find.text('Roles actualizados correctamente'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Roles activos: vendedor'), findsOneWidget);
    });
  }

  for (final status in [400, 500]) {
    testWidgets('asignación $status mantiene diálogo y no muestra éxito', (tester) async {
      final client = _ManagementClient(assignStatus: status);
      await _openRoleDialog(tester, client);
      await _selectRole(tester, 'Vendedor', true);
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Error controlado $status'), findsOneWidget);
      expect(find.textContaining('Asignar Roles a'), findsOneWidget);
      expect(find.text('Roles actualizados correctamente'), findsNothing);
    });
  }

  testWidgets('error de red mantiene diálogo y no muestra éxito', (tester) async {
    final client = _ManagementClient(throwOnRoleMutation: true);
    await _openRoleDialog(tester, client);
    await _selectRole(tester, 'Vendedor', true);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sin conexión'), findsOneWidget);
    expect(find.text('Roles actualizados correctamente'), findsNothing);
  });

  testWidgets('JSON de error inválido no causa crash', (tester) async {
    final client = _ManagementClient(assignStatus: 500, invalidErrorJson: true);
    await _openRoleDialog(tester, client);
    await _selectRole(tester, 'Vendedor', true);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo asignar el rol vendedor'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no permite guardar mientras roles siguen cargando', (tester) async {
    final gate = Completer<void>();
    final client = _ManagementClient(rolesGate: gate);
    await tester.pumpWidget(_rolesApp(client));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Guardar'), findsNothing);
    expect(client.assignmentCalls, 0);
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('doble toque genera una sola asignación', (tester) async {
    final client = _ManagementClient();
    await _openRoleDialog(tester, client);
    await _selectRole(tester, 'Vendedor', true);
    final save = find.text('Guardar');
    await tester.tap(save);
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(client.assignmentCalls, 1);
  });

  testWidgets('remover usa id_usuario_rol correcto y conserva otros roles', (tester) async {
    final client = _ManagementClient();
    await _openRoleDialog(tester, client, userIndex: 1);
    await _selectRole(tester, 'Socio / Cliente', false);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    final deletes = client.requests.where(
      (request) => request.method == 'DELETE',
    );
    expect(deletes, hasLength(1));
    expect(deletes.single.url.path, '/api/v1/roles/remover/ur-partner');
    expect(
      (client.users[1]['roles'] as List).where(
        (role) => role['id_usuario_rol'] == 'ur-seller-old',
      ),
      hasLength(1),
    );
  });

  testWidgets('remoción distinta de 204 mantiene diálogo y no muestra éxito',
      (tester) async {
    final client = _ManagementClient(removeStatus: 500);
    await _openRoleDialog(tester, client, userIndex: 1);
    await _selectRole(tester, 'Socio / Cliente', false);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Error controlado 500'), findsOneWidget);
    expect(find.textContaining('Asignar Roles a'), findsOneWidget);
    expect(find.text('Roles actualizados correctamente'), findsNothing);
  });

  testWidgets('diálogo de roles no desborda a 320 px', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final client = _ManagementClient();
    client.users[0]['username'] = List.filled(10, 'usuario_largo').join();
    await _openRoleDialog(tester, client);
    expect(tester.takeException(), isNull);
  });
}
