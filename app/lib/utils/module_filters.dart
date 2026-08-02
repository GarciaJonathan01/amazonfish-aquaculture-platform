String normalizeText(String? text) {
  if (text == null) return '';
  String normalized = text.trim().toLowerCase();
  normalized = normalized.replaceAll(RegExp(r'[áàäâ]'), 'a');
  normalized = normalized.replaceAll(RegExp(r'[éèëê]'), 'e');
  normalized = normalized.replaceAll(RegExp(r'[íìïî]'), 'i');
  normalized = normalized.replaceAll(RegExp(r'[óòöô]'), 'o');
  normalized = normalized.replaceAll(RegExp(r'[úùüû]'), 'u');
  return normalized;
}

List<String> getActiveRoles(Map<String, dynamic>? usuario) {
  if (usuario == null) return [];
  final rolesList = usuario['roles'];
  if (rolesList is! List) return [];

  final activeRoles = <String>[];
  for (final ur in rolesList) {
    if (ur is! Map) continue;
    if (ur['estado'] != true) continue;
    final rol = ur['rol'];
    if (rol is! Map) continue;
    final nombre = rol['nombre'];
    if (nombre is String && nombre.trim().isNotEmpty) {
      activeRoles.add(nombre);
    }
  }
  return activeRoles;
}

List<dynamic> filterPersonas(List<dynamic>? personas, List<dynamic>? usuarios,
    String searchText, String selectedRole) {
  if (personas == null) return [];
  final normSearch = normalizeText(searchText);
  final isRoleFilterActive = normalizeText(selectedRole) != 'todos';
  final lowerRole = normalizeText(selectedRole);

  return personas.where((p) {
    if (p is! Map) return false;

    final nombres = normalizeText(p['nombres']?.toString());
    final apellidos = normalizeText(p['apellidos']?.toString());
    final fullName = '$nombres $apellidos'.trim();

    bool matchesSearch = normSearch.isEmpty ||
        nombres.contains(normSearch) ||
        apellidos.contains(normSearch) ||
        fullName.contains(normSearch);

    if (!matchesSearch) return false;

    if (isRoleFilterActive) {
      if (usuarios == null) return false;
      final idPersona = p['id_persona'];
      final usuario = usuarios.firstWhere(
          (u) => u is Map && u['id_persona'] == idPersona,
          orElse: () => null);
      if (usuario == null) return false;

      final activeRoles = getActiveRoles(usuario as Map<String, dynamic>?);
      if (!activeRoles.any((r) => normalizeText(r) == lowerRole)) {
        return false;
      }
    }

    return true;
  }).toList();
}

List<dynamic> filterUsuarios(
    List<dynamic>? usuarios, String searchText, String selectedRole) {
  if (usuarios == null) return [];
  final normSearch = normalizeText(searchText);
  final isRoleFilterActive = normalizeText(selectedRole) != 'todos';
  final lowerRole = normalizeText(selectedRole);

  return usuarios.where((u) {
    if (u is! Map) return false;

    final username = normalizeText(u['username']?.toString());
    final persona = u['persona'];
    String nombres = '';
    String apellidos = '';
    if (persona is Map) {
      nombres = normalizeText(persona['nombres']?.toString());
      apellidos = normalizeText(persona['apellidos']?.toString());
    }
    final fullName = '$nombres $apellidos'.trim();

    bool matchesSearch = normSearch.isEmpty ||
        username.contains(normSearch) ||
        nombres.contains(normSearch) ||
        apellidos.contains(normSearch) ||
        fullName.contains(normSearch);

    if (!matchesSearch) return false;

    if (isRoleFilterActive) {
      final activeRoles = getActiveRoles(u as Map<String, dynamic>?);
      if (!activeRoles.any((r) => normalizeText(r) == lowerRole)) {
        return false;
      }
    }

    return true;
  }).toList();
}

List<dynamic> filterProductos(List<dynamic>? productos, String searchText,
    {String? tipoProducto}) {
  if (productos == null) return [];
  final normSearch = normalizeText(searchText);
  final isTipoFilterActive = tipoProducto != null &&
      tipoProducto.trim().isNotEmpty &&
      normalizeText(tipoProducto) != 'todos';
  final lowerTipo = normalizeText(tipoProducto);

  return productos.where((p) {
    if (p is! Map) return false;
    final nombre = normalizeText(p['nombre']?.toString());

    bool matchesSearch = normSearch.isEmpty || nombre.contains(normSearch);
    if (!matchesSearch) return false;

    if (isTipoFilterActive) {
      final tipo = normalizeText(p['tipo_producto']?.toString());
      if (tipo != lowerTipo) return false;
    }

    return true;
  }).toList();
}

Map<String, dynamic>? resolverUsuario(
    String? idUsuario, List<dynamic>? usuarios) {
  if (idUsuario == null || usuarios == null) return null;
  for (final u in usuarios) {
    if (u is Map && u['id_usuario'] == idUsuario) {
      return u as Map<String, dynamic>;
    }
  }
  return null;
}

Map<String, dynamic>? resolverPedido(String? idPedido, List<dynamic>? pedidos) {
  if (idPedido == null || pedidos == null) return null;
  for (final p in pedidos) {
    if (p is Map && p['id_pedido'] == idPedido) {
      return p as Map<String, dynamic>;
    }
  }
  return null;
}

String getNombreCompletoUsuario(Map<String, dynamic>? usuario) {
  if (usuario == null) return '';
  final persona = usuario['persona'];
  if (persona is Map) {
    final nombres = persona['nombres']?.toString() ?? '';
    final apellidos = persona['apellidos']?.toString() ?? '';
    return '$nombres $apellidos'.trim();
  }
  return '';
}

List<dynamic> filterPedidosPorUsuario(List<dynamic>? pedidos,
    List<dynamic>? usuarios, String searchText, String selectedUserId) {
  if (pedidos == null) return [];
  final normSearch = normalizeText(searchText);
  final isUserFilterActive = normalizeText(selectedUserId) != 'todos';

  return pedidos.where((p) {
    if (p is! Map) return false;

    final idUsuario = p['id_usuario']?.toString();
    if (isUserFilterActive && idUsuario != selectedUserId) {
      return false;
    }

    if (normSearch.isNotEmpty) {
      final u = resolverUsuario(idUsuario, usuarios);
      if (u == null) return false;

      final username = normalizeText(u['username']?.toString());
      final persona = u['persona'];
      String nombres = '';
      String apellidos = '';
      if (persona is Map) {
        nombres = normalizeText(persona['nombres']?.toString());
        apellidos = normalizeText(persona['apellidos']?.toString());
      }
      final fullName = '$nombres $apellidos'.trim();

      bool matchesSearch = username.contains(normSearch) ||
          nombres.contains(normSearch) ||
          apellidos.contains(normSearch) ||
          fullName.contains(normSearch);
      if (!matchesSearch) return false;
    }

    return true;
  }).toList();
}

List<dynamic> filterVentasPorUsuario(List<dynamic>? ventas,
    List<dynamic>? usuarios, String searchText, String selectedUserId) {
  if (ventas == null) return [];
  final normSearch = normalizeText(searchText);
  final isUserFilterActive = normalizeText(selectedUserId) != 'todos';

  return ventas.where((v) {
    if (v is! Map) return false;

    final pedido = v['pedido'];
    if (pedido is! Map) return false;

    final idUsuario = pedido['id_usuario']?.toString();
    if (isUserFilterActive && idUsuario != selectedUserId) {
      return false;
    }

    if (normSearch.isNotEmpty) {
      final u = resolverUsuario(idUsuario, usuarios);
      if (u == null) return false;

      final username = normalizeText(u['username']?.toString());
      final persona = u['persona'];
      String nombres = '';
      String apellidos = '';
      if (persona is Map) {
        nombres = normalizeText(persona['nombres']?.toString());
        apellidos = normalizeText(persona['apellidos']?.toString());
      }
      final fullName = '$nombres $apellidos'.trim();

      bool matchesSearch = username.contains(normSearch) ||
          nombres.contains(normSearch) ||
          apellidos.contains(normSearch) ||
          fullName.contains(normSearch);
      if (!matchesSearch) return false;
    }

    return true;
  }).toList();
}
