import 'package:flutter_test/flutter_test.dart';
import 'package:amazonfish/utils/module_filters.dart';

void main() {
  group('Module Filters', () {
    test('Búsqueda ignora mayúsculas', () {
      final res = normalizeText('JOSÉ');
      expect(res, 'jose');
    });

    test('Búsqueda ignora tildes', () {
      final res = normalizeText('Álvarez');
      expect(res, 'alvarez');
    });

    test('Datos null o incompletos no generan excepción', () {
      expect(normalizeText(null), '');
      expect(getActiveRoles(null), []);
      expect(getActiveRoles({'roles': null}), []);
      expect(filterPersonas(null, null, '', 'Todos'), []);
      expect(filterUsuarios(null, '', 'Todos'), []);
      expect(filterProductos(null, ''), []);
    });

    group('Personas', () {
      final List<dynamic> personas = [
        {'id_persona': '1', 'nombres': 'José', 'apellidos': 'Pérez'},
        {'id_persona': '2', 'nombres': 'María', 'apellidos': 'Gómez'},
        {'id_persona': '3', 'nombres': 'Ana', 'apellidos': 'Ríos'},
      ];

      final List<dynamic> usuarios = [
        {
          'id_usuario': 'u1',
          'id_persona': '1',
          'roles': [
            {
              'estado': true,
              'rol': {'nombre': 'administrador'}
            },
            {
              'estado': false,
              'rol': {'nombre': 'vendedor'}
            },
          ]
        },
        {
          'id_usuario': 'u2',
          'id_persona': '2',
          'roles': [
            {
              'estado': true,
              'rol': {'nombre': 'vendedor'}
            },
            {
              'estado': true,
              'rol': {'nombre': 'socio'}
            },
          ]
        }
      ];

      test('Persona se encuentra por nombre completo', () {
        final res = filterPersonas(personas, usuarios, 'José Pérez', 'Todos');
        expect(res.length, 1);
        expect(res.first['id_persona'], '1');
      });

      test('Persona se filtra por administrador', () {
        final res = filterPersonas(personas, usuarios, '', 'administrador');
        expect(res.length, 1);
        expect(res.first['id_persona'], '1');
      });

      test('Persona se filtra por vendedor', () {
        final res = filterPersonas(personas, usuarios, '', 'vendedor');
        expect(res.length, 1);
        expect(res.first['id_persona'], '2'); // User 1 has it inactive
      });

      test('Persona se filtra por socio', () {
        final res = filterPersonas(personas, usuarios, '', 'socio');
        expect(res.length, 1);
        expect(res.first['id_persona'], '2');
      });

      test('Roles inactivos no cuentan', () {
        final res = filterPersonas(personas, usuarios, '', 'vendedor');
        expect(res.length, 1);
        expect(res.first['id_persona'], '2'); // User 1's vendedor role is false
      });

      test('Persona sin usuario aparece en Todos', () {
        final res = filterPersonas(personas, usuarios, 'Ana', 'Todos');
        expect(res.length, 1);
        expect(res.first['id_persona'], '3');
      });

      test('Persona sin usuario no aparece en filtro específico', () {
        final res = filterPersonas(personas, usuarios, 'Ana', 'administrador');
        expect(res.isEmpty, true);
      });
    });

    group('Usuarios', () {
      final usuarios = [
        {
          'id_usuario': 'u1',
          'username': 'jperez',
          'persona': {'nombres': 'José', 'apellidos': 'Pérez'},
          'roles': [
            {
              'estado': true,
              'rol': {'nombre': 'administrador'}
            },
          ]
        },
        {
          'id_usuario': 'u2',
          'username': 'mgomez',
          'persona': {'nombres': 'María', 'apellidos': 'Gómez'},
          'roles': [
            {
              'estado': true,
              'rol': {'nombre': 'vendedor'}
            },
            {
              'estado': true,
              'rol': {'nombre': 'socio'}
            },
          ]
        },
      ];

      test('Usuario se encuentra por nombre de persona', () {
        final res = filterUsuarios(usuarios, 'José', 'Todos');
        expect(res.length, 1);
        expect(res.first['username'], 'jperez');
      });

      test('Usuario se encuentra por username', () {
        final res = filterUsuarios(usuarios, 'mgomez', 'Todos');
        expect(res.length, 1);
        expect(res.first['username'], 'mgomez');
      });

      test('Usuario con varios roles aparece en los filtros correspondientes',
          () {
        final resVendedor = filterUsuarios(usuarios, '', 'vendedor');
        expect(resVendedor.length, 1);
        expect(resVendedor.first['username'], 'mgomez');

        final resSocio = filterUsuarios(usuarios, '', 'socio');
        expect(resSocio.length, 1);
        expect(resSocio.first['username'], 'mgomez');
      });
    });

    group('Inventario', () {
      final List<dynamic> productos = [
        {'nombre': 'Balanceado Inicial', 'tipo_producto': 'balanceado'},
        {'nombre': 'Cámara', 'tipo_producto': 'equipo'},
        {'nombre': 'Medicina', 'tipo_producto': 'medicamento'},
      ];

      test('Producto se encuentra por nombre con tilde', () {
        final res = filterProductos(productos, 'camara');
        expect(res.length, 1);
        expect(res.first['nombre'], 'Cámara');
      });

      test('Producto se filtra por tipo balanceado', () {
        final res = filterProductos(productos, '', tipoProducto: 'balanceado');
        expect(res.length, 1);
        expect(res.first['nombre'], 'Balanceado Inicial');
      });

      test('Producto se filtra por tipo equipo', () {
        final res = filterProductos(productos, '', tipoProducto: 'equipo');
        expect(res.length, 1);
        expect(res.first['nombre'], 'Cámara');
      });

      test('Producto se filtra por tipo medicamento', () {
        final res = filterProductos(productos, '', tipoProducto: 'medicamento');
        expect(res.length, 1);
        expect(res.first['nombre'], 'Medicina');
      });

      test('Filtro por insumo no devuelve resultados si no hay', () {
        final res = filterProductos(productos, '', tipoProducto: 'insumo');
        expect(res.isEmpty, true);
      });

      test('"todos" devuelve todos los productos', () {
        final res = filterProductos(productos, '', tipoProducto: 'todos');
        expect(res.length, 3);
      });

      test('Combina nombre y tipo', () {
        final res =
            filterProductos(productos, 'camara', tipoProducto: 'equipo');
        expect(res.length, 1);
        expect(res.first['nombre'], 'Cámara');

        final resEmpty =
            filterProductos(productos, 'camara', tipoProducto: 'balanceado');
        expect(resEmpty.isEmpty, true);
      });

      test('Tipo null o nombre null no genera excepcion', () {
        final res = filterProductos([
          {'nombre': null, 'tipo_producto': null}
        ], '', tipoProducto: null);
        expect(res.length, 1);
      });
    });

    group('Reportes (Pedidos y Ventas)', () {
      final usuarios = [
        {
          'id_usuario': 'u1',
          'username': 'jperez',
          'persona': {'nombres': 'Jos\u00E9', 'apellidos': 'P\u00E9rez'},
        },
      ];

      final pedidos = [
        {'id_pedido': 'p1', 'id_usuario': 'u1', 'subtotal': 100},
        {
          'id_pedido': 'p2',
          'id_usuario': 'u2',
          'subtotal': 50
        }, // Usuario no en la lista
      ];

      final ventas = [
        {
          'id_venta': 'v1',
          'pedido': {'id_pedido': 'p1', 'id_usuario': 'u1'}
        },
        {
          'id_venta': 'v2',
          'pedido': {'id_pedido': 'p2', 'id_usuario': 'u2'}
        },
      ];

      test('resuelve usuario por id', () {
        final res = resolverUsuario('u1', usuarios);
        expect(res?['username'], 'jperez');
      });

      test('resuelve pedido por id', () {
        final res = resolverPedido('p1', pedidos);
        expect(res?['subtotal'], 100);
      });

      test('busca pedido por nombre', () {
        final res = filterPedidosPorUsuario(pedidos, usuarios, 'jos\u00E9', 'Todos');
        expect(res.length, 1);
        expect(res.first['id_pedido'], 'p1');
      });

      test('busca pedido por apellido', () {
        final res =
            filterPedidosPorUsuario(pedidos, usuarios, 'p\u00E9rez', 'Todos');
        expect(res.length, 1);
      });

      test('busca pedido por nombre completo', () {
        final res =
            filterPedidosPorUsuario(pedidos, usuarios, 'jos\u00E9 p\u00E9rez', 'Todos');
        expect(res.length, 1);
      });

      test('busca pedido por username', () {
        final res =
            filterPedidosPorUsuario(pedidos, usuarios, 'jperez', 'Todos');
        expect(res.length, 1);
      });

      test('filtra por id_usuario especifico', () {
        final res = filterPedidosPorUsuario(pedidos, usuarios, '', 'u1');
        expect(res.length, 1);
        expect(res.first['id_pedido'], 'p1');
      });

      test('combina busqueda y usuario', () {
        final res = filterPedidosPorUsuario(pedidos, usuarios, 'jperez', 'u1');
        expect(res.length, 1);

        final resEmpty =
            filterPedidosPorUsuario(pedidos, usuarios, 'mgomez', 'u1');
        expect(resEmpty.isEmpty, true);
      });

      test('filtra ventas por persona', () {
        final res = filterVentasPorUsuario(ventas, usuarios, 'jos\u00E9', 'Todos');
        expect(res.length, 1);
        expect(res.first['id_venta'], 'v1');
      });

      test('persona null, pedido o venta incompletos no generan excepcion', () {
        final badUsuarios = [
          {'id_usuario': 'u3', 'username': 'test'}
        ]; // sin persona
        final resPedidos = filterPedidosPorUsuario([
          {'id_pedido': 'px'}
        ], badUsuarios, 'jperez', 'Todos');
        expect(resPedidos.isEmpty, true);

        final resVentas = filterVentasPorUsuario([
          {'id_venta': 'vx'}
        ], badUsuarios, 'jperez', 'Todos');
        expect(resVentas.isEmpty, true);

        final badPedidos = filterPedidosPorUsuario([
          {'id_pedido': 'py', 'id_usuario': 'u3'}
        ], badUsuarios, 'test', 'Todos');
        expect(badPedidos.length, 1);
      });

      test('ignora mayusculas y tildes', () {
        final res = filterPedidosPorUsuario(pedidos, usuarios, 'JOS', 'Todos');
        expect(res.length, 1);
      });
    });
  });
}
