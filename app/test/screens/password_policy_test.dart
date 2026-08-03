import 'dart:convert';

import 'package:amazonfish/screens/login_screen.dart';
import 'package:amazonfish/screens/modules_screens.dart';
import 'package:amazonfish/screens/admin_screen.dart';
import 'package:amazonfish/services/auth_service.dart';
import 'package:amazonfish/utils/password_policy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthService extends AuthService {
  _FakeAuthService({this.roles = const ['socio']});

  final List<String> roles;
  int loginCalls = 0;
  int registerCalls = 0;
  int recoveryCalls = 0;
  int logoutCalls = 0;
  String? submittedPassword;

  @override
  Future<List<String>> login(String username, String password) async {
    loginCalls++;
    submittedPassword = password;
    return roles;
  }

  @override
  Future<void> logout() async {
    logoutCalls++;
    await super.logout();
  }

  @override
  Future<void> register({
    required String nombres,
    required String apellidos,
    required String identificacion,
    required String correo,
    required String telefono,
    required String username,
    required String password,
  }) async {
    registerCalls++;
    submittedPassword = password;
  }

  @override
  Future<void> recoverPassword({
    required String username,
    required String identificacion,
    required String correo,
    required String newPassword,
  }) async {
    recoveryCalls++;
    submittedPassword = newPassword;
  }
}

class _AdminClient extends http.BaseClient {
  final List<http.BaseRequest> requests = [];
  final List<Map<String, dynamic>> submittedUsers = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    if (request.method == 'POST' && request.url.path == '/api/v1/usuarios/') {
      final body = jsonDecode((request as http.Request).body) as Map<String, dynamic>;
      submittedUsers.add(body);
      return _json({
        'id_usuario': 'u-new',
        'id_persona': body['id_persona'],
        'username': body['username'],
        'estado': true,
        'fecha_creacion': '2026-08-03T00:00:00Z',
      }, 201);
    }
    if (request.url.path == '/api/v1/personas/') {
      return _json([
        {
          'id_persona': 'p1',
          'nombres': 'Persona',
          'apellidos': 'Disponible',
          'identificacion': '1',
          'correo': 'persona@test.local',
          'estado': true,
          'fecha_creacion': '2026-08-03T00:00:00Z',
        }
      ]);
    }
    return _json(<dynamic>[]);
  }

  http.StreamedResponse _json(Object value, [int status = 200]) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(value))),
        status,
        headers: const {'content-type': 'application/json'},
      );
}

Widget _loginApp(_FakeAuthService service) => MaterialApp(
      home: LoginScreen(authService: service),
    );

Future<void> _openRegister(WidgetTester tester, _FakeAuthService service) async {
  await tester.pumpWidget(_loginApp(service));
  await tester.pumpAndSettle();
  final registerLink = find.text('Registrarse');
  await tester.ensureVisible(registerLink);
  await tester.tap(registerLink);
  await tester.pumpAndSettle();
}

Future<void> _fillRegistration(WidgetTester tester, String password) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), 'Nombre');
  await tester.enterText(fields.at(1), 'Apellido');
  await tester.enterText(fields.at(2), '1234567890');
  await tester.enterText(fields.at(3), 'persona@test.local');
  await tester.enterText(fields.at(4), '0999999999');
  await tester.enterText(fields.at(5), 'usuario_nuevo');
  await tester.enterText(fields.at(6), password);
}

Future<void> _openRecovery(WidgetTester tester, _FakeAuthService service) async {
  await tester.pumpWidget(_loginApp(service));
  await tester.pumpAndSettle();
  final recoveryLink = find.text('¿Olvidó su clave?');
  await tester.ensureVisible(recoveryLink);
  await tester.tap(recoveryLink);
  await tester.pumpAndSettle();
}

Future<void> _submitVisible(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

Future<void> _fillRecovery(WidgetTester tester, String password) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), 'usuario');
  await tester.enterText(fields.at(1), '1234567890');
  await tester.enterText(fields.at(2), 'persona@test.local');
  await tester.enterText(fields.at(3), password);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'af_token': 'token'}));

  group('política compartida', () {
    for (final password in ['Amazon1!', 'clave(2026)', '1234567*']) {
      test('$password es válida', () {
        expect(validateStrongPassword(password), isNull);
      });
    }

    test('rechaza menos de ocho caracteres', () {
      expect(validateStrongPassword('A1!bcde'), contains('8 caracteres'));
    });

    test('rechaza contraseña sin número', () {
      expect(validateStrongPassword('AmazonFish!'), contains('número'));
    });

    test('rechaza contraseña sin símbolo', () {
      expect(validateStrongPassword('AmazonFish1'), contains('carácter especial'));
    });

    test('espacio no cuenta como símbolo', () {
      expect(validateStrongPassword('Amazon 1'), contains('carácter especial'));
    });

    test('no recorta silenciosamente', () {
      expect(validateStrongPassword(' Amazon1! '), isNull);
    });
  });

  testWidgets('registro muestra ayuda de política', (tester) async {
    await _openRegister(tester, _FakeAuthService());
    expect(find.text(passwordPolicyHelp), findsOneWidget);
  });

  testWidgets('recuperación muestra ayuda de política', (tester) async {
    await _openRecovery(tester, _FakeAuthService());
    expect(find.text(passwordPolicyHelp), findsOneWidget);
  });

  for (final entry in {
    'menos de 8': 'A1!bcde',
    'sin número': 'AmazonFish!',
    'sin símbolo': 'AmazonFish1',
    'espacio como símbolo': 'Amazon 1',
  }.entries) {
    testWidgets('registro ${entry.key} no envía', (tester) async {
      final service = _FakeAuthService();
      await _openRegister(tester, service);
      await _fillRegistration(tester, entry.value);
      await _submitVisible(tester, 'Registrarse');
      expect(service.registerCalls, 0);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == entry.value,
        ),
        findsNothing,
      );
    });
  }

  testWidgets('registro válido utiliza servicio compartido y permite enviar',
      (tester) async {
    final service = _FakeAuthService();
    await _openRegister(tester, service);
    await _fillRegistration(tester, 'Amazon1!');
    await _submitVisible(tester, 'Registrarse');
    expect(service.registerCalls, 1);
    expect(service.submittedPassword, 'Amazon1!');
  });

  testWidgets('recuperación débil no envía y no refleja contraseña',
      (tester) async {
    final service = _FakeAuthService();
    await _openRecovery(tester, service);
    await _fillRecovery(tester, 'Recovery1');
    await _submitVisible(tester, 'Restablecer Clave');
    expect(service.recoveryCalls, 0);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == 'Recovery1',
      ),
      findsNothing,
    );
  });

  testWidgets('recuperación válida permite enviar', (tester) async {
    final service = _FakeAuthService();
    await _openRecovery(tester, service);
    await _fillRecovery(tester, 'Recovery1!');
    await _submitVisible(tester, 'Restablecer Clave');
    expect(service.recoveryCalls, 1);
    expect(service.submittedPassword, 'Recovery1!');
  });

  testWidgets('login histórico no aplica política nueva', (tester) async {
    final service = _FakeAuthService();
    await tester.pumpWidget(_loginApp(service));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'legacy');
    await tester.enterText(fields.at(1), 'old');
    await tester.tap(find.text('Iniciar Sesión'));
    await tester.pump();
    expect(service.loginCalls, 1);
    expect(service.submittedPassword, 'old');
  });

  for (final entry in <String, Type>{
    'administrador': AdminScreen,
    'vendedor': VendedorScreen,
    'socio': SocioScreen,
  }.entries) {
    testWidgets('${entry.key} abre su pantalla explícita', (tester) async {
      final service = _FakeAuthService(roles: [entry.key]);
      await tester.pumpWidget(_loginApp(service));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'usuario');
      await tester.enterText(fields.at(1), 'password-histórica');
      await tester.tap(find.text('Iniciar Sesión'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Sesión iniciada correctamente.'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.byType(entry.value), findsOneWidget);
    });
  }

  testWidgets('prioridad de múltiples roles sigue admin, vendedor, socio',
      (tester) async {
    final service = _FakeAuthService(
      roles: const ['socio', 'vendedor', 'administrador'],
    );
    await tester.pumpWidget(_loginApp(service));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'usuario');
    await tester.enterText(fields.at(1), 'histórica');
    await tester.tap(find.text('Iniciar Sesión'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminScreen), findsOneWidget);
  });

  testWidgets('usuario sin rol no navega y limpia la sesión', (tester) async {
    final service = _FakeAuthService(roles: const []);
    await tester.pumpWidget(_loginApp(service));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'sin_rol');
    await tester.enterText(fields.at(1), 'histórica');
    await tester.tap(find.text('Iniciar Sesión'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(
      find.text('Tu usuario no tiene un rol activo. Contacta al administrador.'),
      findsOneWidget,
    );
    expect(find.byType(SocioScreen), findsNothing);
    expect(service.logoutCalls, 1);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('af_token'), isNull);
    expect(preferences.getStringList('af_roles'), isNull);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
  });

  testWidgets('creación administrativa valida localmente antes del POST',
      (tester) async {
    final client = _AdminClient();
    await tester.pumpWidget(MaterialApp(
      home: PersonasUsuariosModule(httpClient: client),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usuarios'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text(passwordPolicyHelp), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'admin_nuevo');
    await tester.enterText(fields.at(1), 'SinNumero!');
    await tester.tap(find.text('Guardar'));
    await tester.pump();
    expect(client.submittedUsers, isEmpty);
    expect(find.text('Nuevo Usuario'), findsOneWidget);

    await tester.enterText(fields.at(1), 'Admin2026!');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(client.submittedUsers, hasLength(1));
    expect(client.submittedUsers.single['password'], 'Admin2026!');
  });

  testWidgets('formularios de contraseña no desbordan a 320 px', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await _openRegister(tester, _FakeAuthService());
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    final recoveryLink = find.text('¿Olvidó su clave?');
    await tester.ensureVisible(recoveryLink);
    await tester.tap(recoveryLink);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
