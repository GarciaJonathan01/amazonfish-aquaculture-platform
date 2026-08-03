import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import '../services/auth_service.dart';
import 'components/app_dialog.dart';
import 'package:image_picker/image_picker.dart';
import '../services/product_mutation_service.dart';
import '../widgets/product_image_preview.dart';
import '../widgets/order_product_line.dart';
import '../widgets/product_inventory_card.dart';
import '../utils/module_filters.dart';
import '../utils/password_policy.dart';
import '../widgets/module_search_filter_bar.dart';
import '../services/payment_evidence_picker.dart';
import '../widgets/private_evidence_viewer.dart';

/// Base URL for API requests
const String _baseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://amazonfish-backend.onrender.com',
);

/// Get authorization headers helper
Future<Map<String, String>> _getHeaders() async {
  final token = await AuthService().getToken();
  return {
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };
}

String _responseDetail(http.Response response, String fallback) {
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) {
      final detail = decoded['detail'];
      if (detail is String && detail.trim().isNotEmpty) return detail;
    }
  } catch (_) {
    // La respuesta puede no ser JSON; se usa un mensaje controlado.
  }
  return fallback;
}

// ════════════════════════════════════════════════════════════════
// 1. MÓDULO PERSONAS Y USUARIOS
// ════════════════════════════════════════════════════════════════
class PersonasUsuariosModule extends StatefulWidget {
  final http.Client? httpClient;
  const PersonasUsuariosModule({super.key, this.httpClient});

  @override
  State<PersonasUsuariosModule> createState() => _PersonasUsuariosModuleState();
}

class _PersonasUsuariosModuleState extends State<PersonasUsuariosModule> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<dynamic> _personas = [];
  List<dynamic> _usuarios = [];
  bool _isLoading = false;

  late http.Client _client;
  bool _ownsClient = false;

  final _searchPersonasCtrl = TextEditingController();
  final _searchUsuariosCtrl = TextEditingController();
  String _filtroRolPersonas = 'Todos';
  String _filtroRolUsuarios = 'Todos';

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.httpClient == null;
    _client = widget.httpClient ?? http.Client();
    _tabController = TabController(length: 2, vsync: this);
    _cargarDatos();
  }

  @override
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
    _searchPersonasCtrl.dispose();
    _searchUsuariosCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _cargarDatos() async {
    setState(() => _isLoading = true);
    try {
      final headers = await _getHeaders();

      // Personas
      final resP = await _client.get(Uri.parse('$_baseUrl/api/v1/personas/'), headers: headers);
      if (resP.statusCode == 200) {
        _personas = jsonDecode(resP.body);
      }

      // Usuarios
      final resU = await _client.get(Uri.parse('$_baseUrl/api/v1/usuarios/'), headers: headers);
      if (resU.statusCode == 200) {
        _usuarios = jsonDecode(resU.body);
      }
    } catch (e) {
      // ignore
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _crearPersonaDialog() {
    final namesCtrl = TextEditingController();
    final lastCtrl = TextEditingController();
    final idCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          title: Text('Nueva Persona', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: namesCtrl, decoration: const InputDecoration(labelText: 'Nombres')),
                TextField(controller: lastCtrl, decoration: const InputDecoration(labelText: 'Apellidos')),
                TextField(controller: idCtrl, decoration: const InputDecoration(labelText: 'Cédula / Identificación')),
                TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Correo')),
                TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Teléfono')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () async {
                if (namesCtrl.text.isEmpty || lastCtrl.text.isEmpty || idCtrl.text.isEmpty || emailCtrl.text.isEmpty) {
                  if (!mounted) return; AppDialog.show(context, title: 'Campos incompletos', message: 'Por favor llene los campos obligatorios', type: DialogType.error);
                  return;
                }
                Navigator.pop(ctx);
                setState(() => _isLoading = true);
                try {
                  final headers = await _getHeaders();
                  final res = await http.post(
                    Uri.parse('$_baseUrl/api/v1/personas/'),
                    headers: headers,
                    body: jsonEncode({
                      'nombres': namesCtrl.text.trim(),
                      'apellidos': lastCtrl.text.trim(),
                      'identificacion': idCtrl.text.trim(),
                      'correo': emailCtrl.text.trim(),
                      'telefono': phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
                    }),
                  );
                  if (res.statusCode == 201) {
                    if (!mounted) return; AppDialog.show(context, title: 'Éxito', message: 'Persona creada correctamente', type: DialogType.success);
                    _cargarDatos();
                  } else {
                    final err = jsonDecode(res.body)['detail'];
                    if (!mounted) return; AppDialog.show(context, title: 'Error', message: err ?? 'No se pudo crear', type: DialogType.error);
                  }
                } catch (e) {
                  // ignore
                } finally {
                  setState(() => _isLoading = false);
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _crearUsuarioDialog() async {
    if (_personas.isEmpty) {
      if (!mounted) return; AppDialog.show(context, title: 'Sin personas', message: 'Primero cree una persona para asociarle un usuario', type: DialogType.error);
      return;
    }
    String? selectedPersonaId = _personas[0]['id_persona'];
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;
    String? saveError;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: Text('Nuevo Usuario', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            content: SizedBox(
              width: math.min(420, MediaQuery.sizeOf(ctx).width - 64),
              child: SingleChildScrollView(
                padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom > 0 ? 8 : 0),
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonFormField<String>(
                        value: selectedPersonaId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Persona Asociada'),
                        selectedItemBuilder: (_) => _personas.map<Widget>((p) {
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${p['nombres']} ${p['apellidos']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        items: _personas.map<DropdownMenuItem<String>>((p) {
                          return DropdownMenuItem<String>(
                            value: p['id_persona'],
                            child: Text(
                              '${p['nombres']} ${p['apellidos']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: isSaving
                            ? null
                            : (val) => setDialogState(() => selectedPersonaId = val),
                        validator: (value) => value == null ? 'Seleccione una persona' : null,
                      ),
                      TextFormField(
                        controller: userCtrl,
                        enabled: !isSaving,
                        scrollPadding: const EdgeInsets.only(bottom: 140),
                        decoration: const InputDecoration(labelText: 'Username'),
                        validator: (value) => value == null || value.trim().isEmpty
                            ? 'Ingrese un username'
                            : null,
                      ),
                      TextFormField(
                        controller: passCtrl,
                        enabled: !isSaving,
                        obscureText: true,
                        scrollPadding: const EdgeInsets.only(bottom: 140),
                        decoration: const InputDecoration(
                          labelText: 'Contraseña',
                          helperText: passwordPolicyHelp,
                        ),
                        validator: validateStrongPassword,
                      ),
                      if (saveError != null) ...[
                        const SizedBox(height: 12),
                        Text(saveError!, style: const TextStyle(color: Colors.red)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        if (!(formKey.currentState?.validate() ?? false)) return;
                        setDialogState(() {
                          isSaving = true;
                          saveError = null;
                        });
                        try {
                          final headers = await _getHeaders();
                          final response = await _client.post(
                            Uri.parse('$_baseUrl/api/v1/usuarios/'),
                            headers: headers,
                            body: jsonEncode({
                              'id_persona': selectedPersonaId,
                              'username': userCtrl.text.trim(),
                              'password': passCtrl.text,
                            }),
                          );
                          if (response.statusCode != 201) {
                            throw Exception(_responseDetail(response, 'No se pudo crear el usuario'));
                          }
                          await _cargarDatos();
                          if (!mounted || !ctx.mounted) return;
                          Navigator.pop(ctx);
                          await AppDialog.show(
                            context,
                            title: 'Éxito',
                            message: 'Usuario creado correctamente',
                            type: DialogType.success,
                          );
                        } catch (error) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            saveError = error.toString().replaceFirst('Exception: ', '');
                            isSaving = false;
                          });
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Guardar'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final filteredPersonas = filterPersonas(_personas, _usuarios, _searchPersonasCtrl.text, _filtroRolPersonas);
    final filteredUsuarios = filterUsuarios(_usuarios, _searchUsuariosCtrl.text, _filtroRolUsuarios);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: TabBar(
          controller: _tabController,
          labelColor: const Color(0xFF0284C7),
          unselectedLabelColor: isDark ? Colors.white54 : Colors.black54,
          indicatorColor: const Color(0xFF0284C7),
          tabs: const [
            Tab(text: 'Personas'),
            Tab(text: 'Usuarios'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                // Vista Personas
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: ModuleSearchFilterBar(
                        searchController: _searchPersonasCtrl,
                        searchHint: 'Buscar por nombres o apellidos...',
                        onSearchChanged: (_) => setState(() {}),
                        onClearSearch: () {
                          _searchPersonasCtrl.clear();
                          setState(() {});
                        },
                        filterLabel: 'Rol asignado',
                        selectedFilter: _filtroRolPersonas,
                        filterOptions: const ['Todos', 'Administrador', 'Vendedor', 'Socio'],
                        onFilterChanged: (val) {
                          if (val != null) setState(() => _filtroRolPersonas = val);
                        },
                      ),
                    ),
                    Expanded(
                      child: filteredPersonas.isEmpty
                          ? const Center(child: Text('No se encontraron personas.'))
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              itemCount: filteredPersonas.length,
                              itemBuilder: (_, i) {
                                final p = filteredPersonas[i] as Map<String, dynamic>;
                    return Card(
                      color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: ListTile(
                        leading: const CircleAvatar(backgroundColor: Color(0xFF0284C7), child: Icon(Icons.person, color: Colors.white)),
                        title: Text('${p['nombres']} ${p['apellidos']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('Identificación: ${p['identificacion']}\nCorreo: ${p['correo']}'),
                        trailing: Icon(p['estado'] ? Icons.check_circle : Icons.cancel, color: p['estado'] ? Colors.green : Colors.red),
                      ),
                    );
                  },
                ),
                    ),
                  ],
                ),
                // Vista Usuarios
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: ModuleSearchFilterBar(
                        searchController: _searchUsuariosCtrl,
                        searchHint: 'Buscar por nombres o username...',
                        onSearchChanged: (_) => setState(() {}),
                        onClearSearch: () {
                          _searchUsuariosCtrl.clear();
                          setState(() {});
                        },
                        filterLabel: 'Rol activo',
                        selectedFilter: _filtroRolUsuarios,
                        filterOptions: const ['Todos', 'Administrador', 'Vendedor', 'Socio'],
                        onFilterChanged: (val) {
                          if (val != null) setState(() => _filtroRolUsuarios = val);
                        },
                      ),
                    ),
                    Expanded(
                      child: filteredUsuarios.isEmpty
                          ? const Center(child: Text('No se encontraron usuarios.'))
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              itemCount: filteredUsuarios.length,
                              itemBuilder: (_, i) {
                                final u = filteredUsuarios[i] as Map<String, dynamic>;
                                final rolesStr = getActiveRoles(u as Map<String, dynamic>?).join(', ');
                                final persona = u['persona'] ?? {};
                                final nombrePersona = '${persona['nombres'] ?? ''} ${persona['apellidos'] ?? ''}'.trim();
                                return Card(
                      color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: ListTile(
                        leading: const CircleAvatar(backgroundColor: Color(0xFFFF6B35), child: Icon(Icons.alternate_email, color: Colors.white)),
                        title: Text('${u['username']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${nombrePersona.isNotEmpty ? '$nombrePersona\n' : ''}Roles: ${rolesStr.isEmpty ? "Ninguno" : rolesStr}'),
                        trailing: Icon(u['estado'] ? Icons.check_circle : Icons.cancel, color: u['estado'] ? Colors.green : Colors.red),
                      ),
                    );
                  },
                ),
                    ),
                  ],
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: const Color(0xFF0284C7),
        onPressed: () {
          if (_tabController.index == 0) {
            _crearPersonaDialog();
          } else {
            _crearUsuarioDialog();
          }
        },
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
// 2. MÓDULO ROLES Y PERMISOS
// ════════════════════════════════════════════════════════════════
class RolesPermisosModule extends StatefulWidget {
  final http.Client? httpClient;
  const RolesPermisosModule({super.key, this.httpClient});

  @override
  State<RolesPermisosModule> createState() => _RolesPermisosModuleState();
}

class _RolesPermisosModuleState extends State<RolesPermisosModule> {
  List<dynamic> _usuarios = [];
  List<dynamic> _rolesDisponibles = [];
  bool _isLoading = true;
  bool _rolesLoaded = false;
  String? _loadError;

  late http.Client _client;
  bool _ownsClient = false;

  final _searchCtrl = TextEditingController();
  String _filtroRol = 'Todos';

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.httpClient == null;
    _client = widget.httpClient ?? http.Client();
    _cargarDatosRoles();
  }

  @override
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<List<dynamic>> _obtenerUsuarios() async {
    final headers = await _getHeaders();
    final response = await _client.get(
      Uri.parse('$_baseUrl/api/v1/usuarios/'),
      headers: headers,
    );
    if (response.statusCode != 200) {
      throw Exception(_responseDetail(response, 'No se pudieron cargar los usuarios'));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) throw const FormatException('Respuesta de usuarios inválida');
    return decoded;
  }

  Future<List<dynamic>> _obtenerRoles() async {
    final headers = await _getHeaders();
    final response = await _client.get(
      Uri.parse('$_baseUrl/api/v1/roles/'),
      headers: headers,
    );
    if (response.statusCode != 200) {
      throw Exception(_responseDetail(response, 'No se pudieron cargar los roles'));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) throw const FormatException('Respuesta de roles inválida');
    return decoded;
  }

  Future<void> _cargarDatosRoles() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _rolesLoaded = false;
        _loadError = null;
      });
    }
    try {
      final results = await Future.wait([_obtenerUsuarios(), _obtenerRoles()]);
      if (!mounted) return;
      setState(() {
        _usuarios = results[0];
        _rolesDisponibles = results[1];
        _rolesLoaded = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error is FormatException
            ? 'La respuesta del servidor no es válida'
            : error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String? _findRolId(String nombre) {
    try {
      final r = _rolesDisponibles.firstWhere((element) => element['nombre'] == nombre);
      return r['id_rol'];
    } catch (_) {
      return null;
    }
  }

  String? _findUsuarioRolId(List<dynamic> userRoles, String nombreRol) {
    try {
      final ur = userRoles.firstWhere((r) => r['rol']?['nombre'] == nombreRol && r['estado'] == true);
      return ur['id_usuario_rol'];
    } catch (_) {
      return null;
    }
  }

  Future<void> _guardarRoles({
    required dynamic user,
    required List<dynamic> userRoles,
    required bool isAdmin,
    required bool isSeller,
    required bool isPartner,
  }) async {
    final roleIds = <String, String?>{
      'administrador': _findRolId('administrador'),
      'vendedor': _findRolId('vendedor'),
      'socio': _findRolId('socio'),
    };
    if (roleIds.values.any((id) => id == null || id.isEmpty)) {
      throw Exception('No están disponibles todos los identificadores de rol');
    }

    final desired = <String, bool>{
      'administrador': isAdmin,
      'vendedor': isSeller,
      'socio': isPartner,
    };
    final previous = <String, bool>{
      for (final roleName in desired.keys)
        roleName: userRoles.any(
          (role) => role['rol']?['nombre'] == roleName && role['estado'] == true,
        ),
    };
    final headers = await _getHeaders();

    for (final roleName in desired.keys) {
      if (desired[roleName] == true && previous[roleName] != true) {
        final response = await _client.post(
          Uri.parse('$_baseUrl/api/v1/roles/asignar'),
          headers: headers,
          body: jsonEncode({
            'id_usuario': user['id_usuario'],
            'id_rol': roleIds[roleName],
          }),
        );
        if (response.statusCode != 200 && response.statusCode != 201) {
          throw Exception(
            _responseDetail(response, 'No se pudo asignar el rol $roleName'),
          );
        }
      } else if (desired[roleName] != true && previous[roleName] == true) {
        final assignmentId = _findUsuarioRolId(userRoles, roleName);
        if (assignmentId == null) {
          throw Exception('No se encontró la asignación activa de $roleName');
        }
        final response = await _client.delete(
          Uri.parse('$_baseUrl/api/v1/roles/remover/$assignmentId'),
          headers: headers,
        );
        if (response.statusCode != 204) {
          throw Exception(
            _responseDetail(response, 'No se pudo remover el rol $roleName'),
          );
        }
      }
    }

    final refreshedUsers = await _obtenerUsuarios();
    final refreshedUser = refreshedUsers.cast<dynamic>().firstWhere(
          (candidate) => candidate is Map && candidate['id_usuario'] == user['id_usuario'],
          orElse: () => null,
        );
    if (refreshedUser is! Map<String, dynamic>) {
      throw Exception('No se pudo confirmar el usuario actualizado');
    }
    final activeRoles = getActiveRoles(refreshedUser).toSet();
    final matchesServer = desired.entries.every(
      (entry) => activeRoles.contains(entry.key) == entry.value,
    );
    if (!matchesServer) {
      throw Exception('El servidor no confirmó los roles seleccionados');
    }
    if (!mounted) return;
    setState(() => _usuarios = refreshedUsers);
  }

  void _asignarRolDialog(dynamic user) {
    final List<dynamic> userRoles = user['roles'] ?? [];
    bool isAdmin = userRoles.any((r) => r['rol']?['nombre'] == 'administrador' && r['estado'] == true);
    bool isSeller = userRoles.any((r) => r['rol']?['nombre'] == 'vendedor' && r['estado'] == true);
    bool isPartner = userRoles.any((r) => r['rol']?['nombre'] == 'socio' && r['estado'] == true);
    bool isSaving = false;
    String? saveError;

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: Text(
              'Asignar Roles a ${user['username']}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontWeight: FontWeight.bold),
            ),
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            content: SizedBox(
              width: math.min(420, MediaQuery.sizeOf(ctx).width - 64),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Administrador'),
                      value: isAdmin,
                      onChanged: isSaving ? null : (val) => setDialogState(() => isAdmin = val ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Vendedor'),
                      value: isSeller,
                      onChanged: isSaving ? null : (val) => setDialogState(() => isSeller = val ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Socio / Cliente'),
                      value: isPartner,
                      onChanged: isSaving ? null : (val) => setDialogState(() => isPartner = val ?? false),
                    ),
                    if (!_rolesLoaded)
                      const Text('Los roles todavía no están disponibles', style: TextStyle(color: Colors.red)),
                    if (saveError != null) ...[
                      const SizedBox(height: 8),
                      Text(saveError!, style: const TextStyle(color: Colors.red)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                onPressed: isSaving || !_rolesLoaded
                    ? null
                    : () async {
                        if (isSaving) return;
                        setDialogState(() {
                          isSaving = true;
                          saveError = null;
                        });
                        try {
                          await _guardarRoles(
                            user: user,
                            userRoles: userRoles,
                            isAdmin: isAdmin,
                            isSeller: isSeller,
                            isPartner: isPartner,
                          );
                          if (!mounted || !ctx.mounted) return;
                          Navigator.pop(ctx);
                          await AppDialog.show(
                            context,
                            title: 'Éxito',
                            message: 'Roles actualizados correctamente',
                            type: DialogType.success,
                          );
                        } catch (error) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            saveError = error.toString().replaceFirst('Exception: ', '');
                            isSaving = false;
                          });
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Guardar'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filteredUsuarios = filterUsuarios(_usuarios, _searchCtrl.text, _filtroRol);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _cargarDatosRoles,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: ModuleSearchFilterBar(
                    searchController: _searchCtrl,
                    searchHint: 'Buscar por nombres o username...',
                    onSearchChanged: (_) => setState(() {}),
                    onClearSearch: () {
                      _searchCtrl.clear();
                      setState(() {});
                    },
                    filterLabel: 'Rol actual',
                    selectedFilter: _filtroRol,
                    filterOptions: const ['Todos', 'Administrador', 'Vendedor', 'Socio'],
                    onFilterChanged: (val) {
                      if (val != null) setState(() => _filtroRol = val);
                    },
                  ),
                ),
                Expanded(
                  child: filteredUsuarios.isEmpty
                      ? const Center(child: Text('No se encontraron usuarios con los filtros seleccionados.'))
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: filteredUsuarios.length,
                          itemBuilder: (_, i) {
                            final u = filteredUsuarios[i] as Map<String, dynamic>;
                            final rolesStr = getActiveRoles(u as Map<String, dynamic>?).join(', ');
                            final persona = u['persona'] ?? {};
                            final nombrePersona = '${persona['nombres'] ?? ''} ${persona['apellidos'] ?? ''}'.trim();
                            final displaySubtitle = '${nombrePersona.isNotEmpty ? '$nombrePersona\n' : ''}Roles activos: ${rolesStr.isEmpty ? "Ninguno" : rolesStr}';
                return Card(
                  color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                    leading: const CircleAvatar(backgroundColor: Color(0xFF10B981), child: Icon(Icons.shield_outlined, color: Colors.white)),
                    title: Text('${u['username']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(displaySubtitle),
                    trailing: IconButton(
                      icon: const Icon(Icons.edit, color: Color(0xFF0284C7)),
                      onPressed: () => _asignarRolDialog(u),
                    ),
                  ),
                );
              },
            ),
                ),
              ],
            ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
// 3. MÓDULO INVENTARIO (PRODUCTOS ACUÍCOLAS)
// ════════════════════════════════════════════════════════════════
class InventarioModule extends StatefulWidget {
  final http.Client? httpClient;
  const InventarioModule({super.key, this.httpClient});

  @override
  State<InventarioModule> createState() => _InventarioModuleState();
}

class _InventarioModuleState extends State<InventarioModule> {
  List<dynamic> _productos = [];
  bool _isLoading = false;
  bool _canManage = false;

  static const List<String> _allowedExtensions = ['jpg', 'jpeg', 'png', 'webp'];

  late http.Client _client;
  bool _ownsClient = false;

  final _searchCtrl = TextEditingController();
  String _filtroTipo = 'Todos';

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.httpClient == null;
    _client = widget.httpClient ?? http.Client();
    _cargarProductos();
    _checkPermissions();
  }

  @override
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkPermissions() async {
    final roles = await AuthService().getRoles();
    if (mounted) {
      setState(() {
        _canManage = roles.contains('administrador');
      });
    }
  }

  Future<void> _cargarProductos() async {
    setState(() => _isLoading = true);
    try {
      final headers = await _getHeaders();
      final uri = Uri.parse('$_baseUrl/api/v1/productos/').replace(
        queryParameters: _filtroTipo == 'Todos' ? null : {'tipo': _filtroTipo.toLowerCase()},
      );
      final res = await _client.get(uri, headers: headers);
      if (res.statusCode == 200) {
        if (mounted) setState(() => _productos = jsonDecode(res.body));
      }
    } catch (_) {
      // Network error loading products
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Picks an image from gallery, validates size and extension.
  /// Returns the selected [XFile] or null if cancelled/invalid.
  /// [dialogContext] must be the context of the currently mounted dialog.
  Future<XFile?> _pickAndValidateImage(BuildContext dialogContext) async {
    try {
      final picker = ImagePicker();
      final XFile? image = await picker.pickImage(source: ImageSource.gallery);
      if (image == null) return null; // User cancelled

      if (!dialogContext.mounted) return null;

      // Validate extension
      final name = image.name.toLowerCase();
      final dotIndex = name.lastIndexOf('.');
      final ext = dotIndex >= 0 ? name.substring(dotIndex + 1) : '';
      if (!_allowedExtensions.contains(ext)) {
        if (dialogContext.mounted) {
          AppDialog.show(dialogContext,
              title: 'Formato no permitido',
              message: 'Solo se permiten imágenes JPG, PNG o WebP.',
              type: DialogType.error);
        }
        return null;
      }

      // Validate size
      final int bytes = await image.length();
      if (!dialogContext.mounted) return null;
      if (bytes > 5 * 1024 * 1024) {
        if (dialogContext.mounted) {
          AppDialog.show(dialogContext,
              title: 'Archivo muy grande',
              message: 'La imagen excede los 5 MB permitidos.',
              type: DialogType.error);
        }
        return null;
      }

      return image;
    } catch (_) {
      if (dialogContext.mounted) {
        AppDialog.show(dialogContext,
            title: 'Error',
            message: 'No se pudo acceder a la galería.',
            type: DialogType.error);
      }
      return null;
    }
  }

  void _crearProductoDialog() {
    String selectedTipo = 'balanceado';
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final stockCtrl = TextEditingController();
    final minStockCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: 'kg');

    // Balanceado
    final especieCtrl = TextEditingController(text: 'tilapia');
    final etapaCtrl = TextEditingController(text: 'engorde');

    // Insumo
    final insumoCtrl = TextEditingController(text: 'probiótico');
    final aplicacionCtrl = TextEditingController();

    // Medicamento
    final principioCtrl = TextEditingController();
    final dosisCtrl = TextEditingController();
    final registroCtrl = TextEditingController();

    // Equipo
    final marcaCtrl = TextEditingController();
    final modeloCtrl = TextEditingController();
    final garantiaCtrl = TextEditingController();

    XFile? selectedImage;
    bool isSaving = false;

    final screenContext = context;

    showDialog(
      context: screenContext,
      barrierDismissible: false,
      builder: (_) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
            return PopScope(
              canPop: !isSaving,
              child: AlertDialog(
                title: Text('Añadir Producto', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
                backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 8),
                      const Text('Imagen del producto (opcional)', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      ProductImagePreview(
                        localImage: selectedImage,
                        width: 120,
                        height: 120,
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.image),
                        label: const Text('Seleccionar imagen'),
                        onPressed: isSaving ? null : () async {
                          final image = await _pickAndValidateImage(dialogContext);
                          if (image != null && dialogContext.mounted) {
                            setDialogState(() => selectedImage = image);
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        value: selectedTipo,
                        decoration: const InputDecoration(labelText: 'Tipo de Producto'),
                        items: const [
                          DropdownMenuItem(value: 'balanceado', child: Text('Balanceado')),
                          DropdownMenuItem(value: 'insumo', child: Text('Insumo Acuícola')),
                          DropdownMenuItem(value: 'medicamento', child: Text('Medicamento')),
                          DropdownMenuItem(value: 'equipo', child: Text('Equipo')),
                        ],
                        onChanged: isSaving ? null : (val) => setDialogState(() => selectedTipo = val ?? 'balanceado'),
                      ),
                      TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nombre'), enabled: !isSaving),
                      TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Descripción'), enabled: !isSaving),
                      TextField(controller: priceCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Precio Unitario'), enabled: !isSaving),
                      TextField(controller: stockCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Stock Inicial'), enabled: !isSaving),
                      TextField(controller: minStockCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Stock Mínimo'), enabled: !isSaving),
                      TextField(controller: unitCtrl, decoration: const InputDecoration(labelText: 'Unidad de Medida'), enabled: !isSaving),

                      // Campos dinámicos según el Factory
                      if (selectedTipo == 'balanceado') ...[
                        TextField(controller: especieCtrl, decoration: const InputDecoration(labelText: 'Especie (tilapia/camarón)'), enabled: !isSaving),
                        TextField(controller: etapaCtrl, decoration: const InputDecoration(labelText: 'Etapa de Vida (iniciación/engorde)'), enabled: !isSaving),
                      ] else if (selectedTipo == 'insumo') ...[
                        TextField(controller: insumoCtrl, decoration: const InputDecoration(labelText: 'Tipo de Insumo'), enabled: !isSaving),
                        TextField(controller: aplicacionCtrl, decoration: const InputDecoration(labelText: 'Aplicación'), enabled: !isSaving),
                      ] else if (selectedTipo == 'medicamento') ...[
                        TextField(controller: principioCtrl, decoration: const InputDecoration(labelText: 'Principio Activo'), enabled: !isSaving),
                        TextField(controller: dosisCtrl, decoration: const InputDecoration(labelText: 'Dosis Recomendada'), enabled: !isSaving),
                        TextField(controller: registroCtrl, decoration: const InputDecoration(labelText: 'Registro Sanitario'), enabled: !isSaving),
                      ] else if (selectedTipo == 'equipo') ...[
                        TextField(controller: marcaCtrl, decoration: const InputDecoration(labelText: 'Marca'), enabled: !isSaving),
                        TextField(controller: modeloCtrl, decoration: const InputDecoration(labelText: 'Modelo'), enabled: !isSaving),
                        TextField(controller: garantiaCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Meses de Garantía'), enabled: !isSaving),
                      ]
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: isSaving ? null : () => Navigator.pop(dialogContext),
                    child: const Text('Cancelar'),
                  ),
                  ElevatedButton(
                    onPressed: isSaving ? null : () async {
                      if (nameCtrl.text.isEmpty || priceCtrl.text.isEmpty || stockCtrl.text.isEmpty) {
                        if (dialogContext.mounted) {
                          AppDialog.show(dialogContext, title: 'Campos vacíos', message: 'Por favor complete los campos obligatorios.', type: DialogType.error);
                        }
                        return;
                      }

                      setDialogState(() => isSaving = true);

                      final body = <String, dynamic>{
                        'nombre': nameCtrl.text.trim(),
                        'descripcion': descCtrl.text.trim(),
                        'precio_unitario': double.tryParse(priceCtrl.text) ?? 0,
                        'stock_actual': double.tryParse(stockCtrl.text) ?? 0,
                        'stock_minimo': double.tryParse(minStockCtrl.text.isEmpty ? '0' : minStockCtrl.text) ?? 0,
                        'unidad_medida': unitCtrl.text.trim(),
                        'tipo_producto': selectedTipo,
                        if (selectedTipo == 'balanceado') ...{
                          'tipo_especie': especieCtrl.text.trim(),
                          'etapa_vida': etapaCtrl.text.trim(),
                        },
                        if (selectedTipo == 'insumo') ...{
                          'tipo_insumo': insumoCtrl.text.trim(),
                          'aplicacion': aplicacionCtrl.text.trim(),
                        },
                        if (selectedTipo == 'medicamento') ...{
                          'principio_activo': principioCtrl.text.trim(),
                          'dosis_recomendada': dosisCtrl.text.trim(),
                          'registro_sanitario': registroCtrl.text.trim(),
                        },
                        if (selectedTipo == 'equipo') ...{
                          'marca': marcaCtrl.text.trim(),
                          'modelo': modeloCtrl.text.trim(),
                          'garantia_meses': int.tryParse(garantiaCtrl.text.isEmpty ? '0' : garantiaCtrl.text) ?? 0,
                        },
                      };

                      try {
                        final service = ProductMutationService();
                        final result = await service.createProduct(
                          tipoProducto: selectedTipo,
                          payload: body,
                          image: selectedImage,
                        );
                        service.dispose();

                        if (!dialogContext.mounted) return;
                        Navigator.pop(dialogContext);

                        if (mounted) {
                          final isSuccess = result.outcome == MutationOutcome.success ||
                              result.outcome == MutationOutcome.successWithImage;
                          AppDialog.show(screenContext,
                              title: isSuccess ? 'Éxito' : 'Aviso',
                              message: result.message,
                              type: isSuccess ? DialogType.success : DialogType.info);
                          _cargarProductos();
                        }
                      } on ProductMutationException catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() => isSaving = false);
                          AppDialog.show(dialogContext, title: 'Error', message: e.message, type: DialogType.error);
                        }
                      } catch (_) {
                        if (dialogContext.mounted) {
                          setDialogState(() => isSaving = false);
                          AppDialog.show(dialogContext,
                              title: 'Error',
                              message: 'No fue posible crear el producto. Revise los datos e inténtelo nuevamente.',
                              type: DialogType.error);
                        }
                      }
                    },
                    child: isSaving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Guardar'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _editarProductoDialog(dynamic p) {
    final nameCtrl = TextEditingController(text: p['nombre']);
    final descCtrl = TextEditingController(text: p['descripcion'] ?? '');
    final priceCtrl = TextEditingController(text: p['precio_unitario'].toString());
    final stockCtrl = TextEditingController(text: p['stock_actual'].toString());
    final minStockCtrl = TextEditingController(text: p['stock_minimo'].toString());
    final unitCtrl = TextEditingController(text: p['unidad_medida']);
    bool active = p['estado'] ?? true;

    XFile? selectedImage;
    bool isSaving = false;
    final String? currentImageUrl = p['imagen_url'] is String ? p['imagen_url'] as String : null;
    final String productId = p['id_producto'].toString();

    final screenContext = context;

    showDialog(
      context: screenContext,
      barrierDismissible: false,
      builder: (_) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
            return PopScope(
              canPop: !isSaving,
              child: AlertDialog(
                title: Text('Editar Producto', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
                backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 8),
                      const Text('Imagen del producto', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      ProductImagePreview(
                        localImage: selectedImage,
                        remoteUrl: currentImageUrl,
                        width: 120,
                        height: 120,
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.image),
                        label: const Text('Cambiar imagen'),
                        onPressed: isSaving ? null : () async {
                          final image = await _pickAndValidateImage(dialogContext);
                          if (image != null && dialogContext.mounted) {
                            setDialogState(() => selectedImage = image);
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nombre'), enabled: !isSaving),
                      TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Descripción'), enabled: !isSaving),
                      TextField(controller: priceCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Precio Unitario'), enabled: !isSaving),
                      TextField(controller: stockCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Stock Actual'), enabled: !isSaving),
                      TextField(controller: minStockCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Stock Mínimo'), enabled: !isSaving),
                      TextField(controller: unitCtrl, decoration: const InputDecoration(labelText: 'Unidad de Medida'), enabled: !isSaving),
                      CheckboxListTile(
                        title: const Text('Activo'),
                        value: active,
                        onChanged: isSaving ? null : (val) => setDialogState(() => active = val ?? true),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: isSaving ? null : () => Navigator.pop(dialogContext),
                    child: const Text('Cancelar'),
                  ),
                  ElevatedButton(
                    onPressed: isSaving ? null : () async {
                      if (nameCtrl.text.isEmpty || priceCtrl.text.isEmpty || stockCtrl.text.isEmpty) {
                        if (dialogContext.mounted) {
                          AppDialog.show(dialogContext, title: 'Campos vacíos', message: 'Por favor complete los campos obligatorios.', type: DialogType.error);
                        }
                        return;
                      }

                      setDialogState(() => isSaving = true);

                      final body = <String, dynamic>{
                        'nombre': nameCtrl.text.trim(),
                        'descripcion': descCtrl.text.trim(),
                        'precio_unitario': double.tryParse(priceCtrl.text) ?? 0,
                        'stock_actual': double.tryParse(stockCtrl.text) ?? 0,
                        'stock_minimo': double.tryParse(minStockCtrl.text.isEmpty ? '0' : minStockCtrl.text) ?? 0,
                        'unidad_medida': unitCtrl.text.trim(),
                        'estado': active,
                      };

                      try {
                        final service = ProductMutationService();
                        final result = await service.updateProduct(
                          productId: productId,
                          payload: body,
                          image: selectedImage,
                        );
                        service.dispose();

                        if (!dialogContext.mounted) return;
                        Navigator.pop(dialogContext);

                        if (mounted) {
                          final isSuccess = result.outcome == MutationOutcome.success ||
                              result.outcome == MutationOutcome.successWithImage;
                          AppDialog.show(screenContext,
                              title: isSuccess ? 'Éxito' : 'Aviso',
                              message: result.message,
                              type: isSuccess ? DialogType.success : DialogType.info);
                          _cargarProductos();
                        }
                      } on ProductMutationException catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() => isSaving = false);
                          AppDialog.show(dialogContext, title: 'Error', message: e.message, type: DialogType.error);
                        }
                      } catch (_) {
                        if (dialogContext.mounted) {
                          setDialogState(() => isSaving = false);
                          AppDialog.show(dialogContext,
                              title: 'Error',
                              message: 'No fue posible actualizar el producto.',
                              type: DialogType.error);
                        }
                      }
                    },
                    child: isSaving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Guardar'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredProductos = filterProductos(_productos, _searchCtrl.text);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: ModuleSearchFilterBar(
                    searchController: _searchCtrl,
                    searchHint: 'Buscar producto por nombre...',
                    onSearchChanged: (_) => setState(() {}),
                    onClearSearch: () {
                      _searchCtrl.clear();
                      setState(() {});
                    },
                    filterLabel: 'Tipo de producto',
                    selectedFilter: _filtroTipo,
                    filterOptions: const ['Todos', 'Balanceado', 'Insumo', 'Medicamento', 'Equipo'],
                    onFilterChanged: (val) {
                      if (val != null && val != _filtroTipo) {
                        setState(() => _filtroTipo = val);
                        _cargarProductos();
                      }
                    },
                  ),
                ),
                Expanded(
                  child: filteredProductos.isEmpty
                      ? const Center(child: Text('No se encontraron productos.'))
                      : ListView.builder(
                          padding: const EdgeInsets.only(left: 16, right: 16, bottom: 96),
                          itemCount: filteredProductos.length,
                          itemBuilder: (_, i) {
                            final p = filteredProductos[i] as Map<String, dynamic>;
                return ProductInventoryCard(
                  product: p,
                  canManage: _canManage,
                  onEdit: () => _editarProductoDialog(p),
                );
              },
            ),
                ),
              ],
            ),
      floatingActionButton: _canManage
          ? FloatingActionButton(
              backgroundColor: const Color(0xFF0284C7),
              onPressed: _crearProductoDialog,
              child: const Icon(Icons.add, color: Colors.white),
            )
          : null,
    );
  }
}


// ════════════════════════════════════════════════════════════════
// 4. MÓDULO PROVEEDORES
// ════════════════════════════════════════════════════════════════
class ProveedoresModule extends StatefulWidget {
  const ProveedoresModule({super.key});

  @override
  State<ProveedoresModule> createState() => _ProveedoresModuleState();
}

class _ProveedoresModuleState extends State<ProveedoresModule> {
  List<dynamic> _proveedores = [];
  bool _isLoading = false;
  bool _canManage = false;

  @override
  void initState() {
    super.initState();
    _cargarProveedores();
    _checkPermissions();
  }

  Future<void> _checkPermissions() async {
    final roles = await AuthService().getRoles();
    if (mounted) {
      setState(() {
        _canManage = roles.contains('administrador');
      });
    }
  }

  Future<void> _cargarProveedores() async {
    setState(() => _isLoading = true);
    try {
      final headers = await _getHeaders();
      final res = await http.get(Uri.parse('$_baseUrl/api/v1/proveedores/'), headers: headers);
      if (res.statusCode == 200) {
        setState(() => _proveedores = jsonDecode(res.body));
      }
    } catch (e) {
      // ignore
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _crearProveedorDialog() {
    String selectedTipo = 'natural';
    final razonSocialCtrl = TextEditingController();
    final correoCtrl = TextEditingController();
    final telefonoCtrl = TextEditingController();
    final direccionCtrl = TextEditingController();

    // Natural
    final nombresCtrl = TextEditingController();
    final apellidosCtrl = TextEditingController();
    final cedulaCtrl = TextEditingController();

    // Juridico
    final rucCtrl = TextEditingController();
    final nombreComercialCtrl = TextEditingController();
    final representanteLegalCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          title: Text('Añadir Proveedor', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          content: StatefulBuilder(
            builder: (context, setDialogState) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: selectedTipo,
                      decoration: const InputDecoration(labelText: 'Tipo de Proveedor'),
                      items: const [
                        DropdownMenuItem(value: 'natural', child: Text('Persona Natural')),
                        DropdownMenuItem(value: 'juridico', child: Text('Persona Jurídica')),
                      ],
                      onChanged: (val) => setDialogState(() => selectedTipo = val ?? 'natural'),
                    ),
                    TextField(controller: razonSocialCtrl, decoration: const InputDecoration(labelText: 'Razón Social / Nombre Comercial')),
                    TextField(controller: correoCtrl, decoration: const InputDecoration(labelText: 'Correo')),
                    TextField(controller: telefonoCtrl, decoration: const InputDecoration(labelText: 'Teléfono')),
                    TextField(controller: direccionCtrl, decoration: const InputDecoration(labelText: 'Dirección')),

                    if (selectedTipo == 'natural') ...[
                      TextField(controller: nombresCtrl, decoration: const InputDecoration(labelText: 'Nombres')),
                      TextField(controller: apellidosCtrl, decoration: const InputDecoration(labelText: 'Apellidos')),
                      TextField(controller: cedulaCtrl, decoration: const InputDecoration(labelText: 'Cédula')),
                    ] else ...[
                      TextField(controller: rucCtrl, decoration: const InputDecoration(labelText: 'RUC')),
                      TextField(controller: nombreComercialCtrl, decoration: const InputDecoration(labelText: 'Nombre Comercial')),
                      TextField(controller: representanteLegalCtrl, decoration: const InputDecoration(labelText: 'Representante Legal')),
                    ]
                  ],
                ),
              );
            },
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () async {
                if (razonSocialCtrl.text.isEmpty) {
                  if (!mounted) return; AppDialog.show(context, title: 'Campos vacíos', message: 'La Razón Social es requerida.', type: DialogType.error);
                  return;
                }
                if (selectedTipo == 'natural' && (nombresCtrl.text.isEmpty || apellidosCtrl.text.isEmpty)) {
                  if (!mounted) return; AppDialog.show(context, title: 'Campos vacíos', message: 'Nombres y Apellidos son requeridos para personas naturales.', type: DialogType.error);
                  return;
                }
                Navigator.pop(ctx);
                setState(() => _isLoading = true);
                try {
                  final headers = await _getHeaders();
                  final endpoint = selectedTipo == 'natural' ? 'natural' : 'juridico';

                  final body = {
                    'razon_social': razonSocialCtrl.text.trim(),
                    'correo': correoCtrl.text.trim().isEmpty ? null : correoCtrl.text.trim(),
                    'telefono': telefonoCtrl.text.trim().isEmpty ? null : telefonoCtrl.text.trim(),
                    'direccion': direccionCtrl.text.trim().isEmpty ? null : direccionCtrl.text.trim(),
                    'estado': true,
                    'tipo_proveedor': selectedTipo,
                    if (selectedTipo == 'natural') ...{
                      'nombres': nombresCtrl.text.trim(),
                      'apellidos': apellidosCtrl.text.trim(),
                      'cedula': cedulaCtrl.text.trim().isEmpty ? null : cedulaCtrl.text.trim(),
                    } else ...{
                      'ruc': rucCtrl.text.trim().isEmpty ? null : rucCtrl.text.trim(),
                      'nombre_comercial': nombreComercialCtrl.text.trim().isEmpty ? null : nombreComercialCtrl.text.trim(),
                      'representante_legal': representanteLegalCtrl.text.trim().isEmpty ? null : representanteLegalCtrl.text.trim(),
                    }
                  };

                  final res = await http.post(
                    Uri.parse('$_baseUrl/api/v1/proveedores/$endpoint'),
                    headers: headers,
                    body: jsonEncode(body),
                  );

                  if (res.statusCode == 201) {
                    if (!mounted) return; AppDialog.show(context, title: 'Éxito', message: 'Proveedor creado correctamente', type: DialogType.success);
                    _cargarProveedores();
                  } else {
                    final err = jsonDecode(res.body)['detail'];
                    if (!mounted) return; AppDialog.show(context, title: 'Error', message: err ?? 'No se pudo crear', type: DialogType.error);
                  }
                } catch (e) {
                  // ignore
                } finally {
                  setState(() => _isLoading = false);
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    );
  }

  void _editarProveedorDialog(dynamic prov) {
    final razonSocialCtrl = TextEditingController(text: prov['razon_social']);
    final correoCtrl = TextEditingController(text: prov['correo'] ?? '');
    final telefonoCtrl = TextEditingController(text: prov['telefono'] ?? '');
    final direccionCtrl = TextEditingController(text: prov['direccion'] ?? '');
    bool active = prov['estado'] ?? true;
    final tipo = prov['tipo_proveedor'];

    // Natural
    final nombresCtrl = TextEditingController(text: prov['nombres'] ?? '');
    final apellidosCtrl = TextEditingController(text: prov['apellidos'] ?? '');
    final cedulaCtrl = TextEditingController(text: prov['cedula'] ?? '');

    // Juridico
    final rucCtrl = TextEditingController(text: prov['ruc'] ?? '');
    final nombreComercialCtrl = TextEditingController(text: prov['nombre_comercial'] ?? '');
    final representanteLegalCtrl = TextEditingController(text: prov['representante_legal'] ?? '');

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          title: Text('Editar Proveedor', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          content: StatefulBuilder(
            builder: (context, setDialogState) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: razonSocialCtrl, decoration: const InputDecoration(labelText: 'Razón Social / Nombre Comercial')),
                    TextField(controller: correoCtrl, decoration: const InputDecoration(labelText: 'Correo')),
                    TextField(controller: telefonoCtrl, decoration: const InputDecoration(labelText: 'Teléfono')),
                    TextField(controller: direccionCtrl, decoration: const InputDecoration(labelText: 'Dirección')),
                    CheckboxListTile(
                      title: const Text('Activo'),
                      value: active,
                      onChanged: (val) => setDialogState(() => active = val ?? true),
                    ),

                    if (tipo == 'natural') ...[
                      TextField(controller: nombresCtrl, decoration: const InputDecoration(labelText: 'Nombres')),
                      TextField(controller: apellidosCtrl, decoration: const InputDecoration(labelText: 'Apellidos')),
                      TextField(controller: cedulaCtrl, decoration: const InputDecoration(labelText: 'Cédula')),
                    ] else ...[
                      TextField(controller: rucCtrl, decoration: const InputDecoration(labelText: 'RUC')),
                      TextField(controller: nombreComercialCtrl, decoration: const InputDecoration(labelText: 'Nombre Comercial')),
                      TextField(controller: representanteLegalCtrl, decoration: const InputDecoration(labelText: 'Representante Legal')),
                    ]
                  ],
                ),
              );
            },
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () async {
                if (razonSocialCtrl.text.isEmpty) {
                  if (!mounted) return; AppDialog.show(context, title: 'Campos vacíos', message: 'La Razón Social es requerida.', type: DialogType.error);
                  return;
                }
                Navigator.pop(ctx);
                setState(() => _isLoading = true);
                try {
                  final headers = await _getHeaders();
                  final body = {
                    'razon_social': razonSocialCtrl.text.trim(),
                    'correo': correoCtrl.text.trim().isEmpty ? null : correoCtrl.text.trim(),
                    'telefono': telefonoCtrl.text.trim().isEmpty ? null : telefonoCtrl.text.trim(),
                    'direccion': direccionCtrl.text.trim().isEmpty ? null : direccionCtrl.text.trim(),
                    'estado': active,
                    'tipo_proveedor': tipo,
                    if (tipo == 'natural') ...{
                      'nombres': nombresCtrl.text.trim(),
                      'apellidos': apellidosCtrl.text.trim(),
                      'cedula': cedulaCtrl.text.trim().isEmpty ? null : cedulaCtrl.text.trim(),
                    } else ...{
                      'ruc': rucCtrl.text.trim().isEmpty ? null : rucCtrl.text.trim(),
                      'nombre_comercial': nombreComercialCtrl.text.trim().isEmpty ? null : nombreComercialCtrl.text.trim(),
                      'representante_legal': representanteLegalCtrl.text.trim().isEmpty ? null : representanteLegalCtrl.text.trim(),
                    }
                  };

                  final res = await http.put(
                    Uri.parse('$_baseUrl/api/v1/proveedores/${prov['id_proveedor']}'),
                    headers: headers,
                    body: jsonEncode(body),
                  );

                  if (res.statusCode == 200) {
                    if (!mounted) return; AppDialog.show(context, title: 'Éxito', message: 'Proveedor actualizado correctamente', type: DialogType.success);
                    _cargarProveedores();
                  } else {
                    final err = jsonDecode(res.body)['detail'];
                    if (!mounted) return; AppDialog.show(context, title: 'Error', message: err ?? 'No se pudo actualizar', type: DialogType.error);
                  }
                } catch (e) {
                  // ignore
                } finally {
                  setState(() => _isLoading = false);
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _proveedores.length,
              itemBuilder: (_, i) {
                final prov = _proveedores[i];
                final tipo = prov['tipo_proveedor'] == 'natural' ? 'Persona Natural' : 'Persona Jurídica';
                final doc = prov['tipo_proveedor'] == 'natural'
                    ? 'Cédula: ${prov['cedula'] ?? "N/A"}'
                    : 'RUC: ${prov['ruc'] ?? "N/A"}';

                return Card(
                  color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                    leading: const CircleAvatar(backgroundColor: Color(0xFFF59E0B), child: Icon(Icons.local_shipping_outlined, color: Colors.white)),
                    title: Text('${prov['razon_social']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('Tipo: $tipo\n$doc\nCorreo: ${prov['correo'] ?? "Sin correo"}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_canManage) ...[
                          IconButton(
                            icon: const Icon(Icons.edit, color: Color(0xFF0284C7)),
                            onPressed: () => _editarProveedorDialog(prov),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Icon(prov['estado'] ? Icons.check_circle : Icons.cancel, color: prov['estado'] ? Colors.green : Colors.red),
                      ],
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: _canManage
          ? FloatingActionButton(
              backgroundColor: const Color(0xFF0284C7),
              onPressed: _crearProveedorDialog,
              child: const Icon(Icons.add, color: Colors.white),
            )
          : null,
    );
  }
}

// ════════════════════════════════════════════════════════════════
// 5. MÓDULO PEDIDOS (CARRITO DE COMPRAS)
// ════════════════════════════════════════════════════════════════
class PedidosModule extends StatefulWidget {
  final http.Client? httpClient;
  const PedidosModule({super.key, this.httpClient});

  @override
  State<PedidosModule> createState() => _PedidosModuleState();
}

class _PedidosModuleState extends State<PedidosModule> {
  List<dynamic> _productos = [];
  final Map<String, int> _carrito = {}; // id_producto -> cantidad
  bool _isLoading = false;

  int? _cantidadUmbral;
  double? _porcentajeDescuento;
  bool _configuracionActiva = false;
  bool _cargandoConfiguracion = false;
  String? _errorConfiguracion;
  bool _guardandoConfiguracion = false;
  bool _isAdmin = false;
  bool _detallesDescuentoExpandidos = false;

  final TextEditingController _searchCtrl = TextEditingController();
  String _filtroTipo = 'Todos';

  late final http.Client _client;
  late final bool _ownsClient;

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.httpClient == null;
    _client = widget.httpClient ?? http.Client();
    _cargarDatosIniciales();
  }

  Future<void> _cargarDatosIniciales() async {
    await _cargarRoles();
    await _cargarProductos();
    final configuracionCargada = await _cargarConfiguracion();
    if (!configuracionCargada) {
      await _cargarConfiguracion();
    }
  }

  Future<void> _cargarRoles() async {
    final roles = await AuthService().getRoles();
    if (mounted) {
      setState(() {
        _isAdmin = roles.contains('administrador');
      });
    }
  }

  Future<bool> _cargarConfiguracion() async {
    if (!mounted) return false;
    setState(() {
      _cargandoConfiguracion = true;
      _errorConfiguracion = null;
    });
    try {
      final headers = await _getHeaders();
      final res = await _client.get(
        Uri.parse('$_baseUrl/api/v1/configuracion/descuento-volumen'),
        headers: headers,
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final cantidadUmbral = int.parse(data['cantidad_umbral'].toString());
        final porcentajeDescuento =
            double.parse(data['porcentaje_descuento'].toString());
        final configuracionActiva = data['activo'] as bool;
        if (!mounted) return false;
        setState(() {
          _cantidadUmbral = cantidadUmbral;
          _porcentajeDescuento = porcentajeDescuento;
          _configuracionActiva = configuracionActiva;
          _errorConfiguracion = null;
        });
        return true;
      } else {
        if (!mounted) return false;
        setState(() {
          _errorConfiguracion = 'La política será calculada por el servidor al crear el pedido.';
        });
      }
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _errorConfiguracion = 'La política será calculada por el servidor al crear el pedido.';
      });
    } finally {
      if (mounted) setState(() => _cargandoConfiguracion = false);
    }
    return false;
  }

  Future<void> _configurarDescuentoDialog() async {
    double tempPorcentaje = _porcentajeDescuento ?? 5.0;
    final ctrl = TextEditingController(text: tempPorcentaje.toStringAsFixed(2));
    String? localError;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Política de descuento por volumen'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Se aplica cuando la cantidad total supera 30 unidades'),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove),
                        onPressed: () {
                          setDialogState(() {
                            if (tempPorcentaje >= 1) {
                              tempPorcentaje -= 1;
                            } else {
                              tempPorcentaje = 0;
                            }
                            ctrl.text = tempPorcentaje.toStringAsFixed(2);
                          });
                        },
                      ),
                      SizedBox(
                        width: 80,
                        child: TextField(
                          controller: ctrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          textAlign: TextAlign.center,
                          onChanged: (val) {
                            final p = double.tryParse(val);
                            if (p != null) tempPorcentaje = p;
                          },
                        ),
                      ),
                      const Text('%', style: TextStyle(fontSize: 16)),
                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: () {
                          setDialogState(() {
                            if (tempPorcentaje <= 99) {
                              tempPorcentaje += 1;
                            } else {
                              tempPorcentaje = 100;
                            }
                            ctrl.text = tempPorcentaje.toStringAsFixed(2);
                          });
                        },
                      ),
                    ],
                  ),
                  if (localError != null)
                     Padding(
                       padding: const EdgeInsets.only(top: 8),
                       child: Text(localError!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                     ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: _guardandoConfiguracion ? null : () => Navigator.pop(ctx),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  onPressed: _guardandoConfiguracion
                      ? null
                      : () async {
                          if (tempPorcentaje < 0 || tempPorcentaje > 100) {
                            setDialogState(() {
                              localError =
                                  'El porcentaje debe estar entre 0 y 100.';
                            });
                            return;
                          }
                          setDialogState(() => _guardandoConfiguracion = true);
                          var guardadoExitoso = false;
                          try {
                            final headers = await _getHeaders();
                            final res = await _client.put(
                              Uri.parse('$_baseUrl/api/v1/configuracion/descuento-volumen'),
                              headers: headers,
                              body: jsonEncode({'porcentaje_descuento': tempPorcentaje}),
                            );
                            if (res.statusCode == 200) {
                              final data = jsonDecode(res.body);
                              setState(() {
                                _porcentajeDescuento = double.parse(data['porcentaje_descuento'].toString());
                                _errorConfiguracion = null;
                              });
                              guardadoExitoso = true;
                              _guardandoConfiguracion = false;
                              if (ctx.mounted) Navigator.pop(ctx);
                            } else {
                              final err = jsonDecode(res.body)['detail'];
                              setDialogState(() => localError = err ?? 'Error al guardar');
                            }
                          } catch (e) {
                            setDialogState(() => localError = 'Error de conexión');
                          } finally {
                            if (!guardadoExitoso && ctx.mounted) {
                              setDialogState(
                                () => _guardandoConfiguracion = false,
                              );
                            }
                          }
                        },
                  child: _guardandoConfiguracion
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Guardar'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarProductos() async {
    setState(() => _isLoading = true);
    try {
      final headers = await _getHeaders();
      final res = await _client.get(Uri.parse('$_baseUrl/api/v1/productos/'),
          headers: headers);
      if (res.statusCode == 200) {
        setState(() => _productos = jsonDecode(res.body));
      }
    } catch (e) {
      // ignore
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  int get _cantidadTotal {
    int total = 0;
    for (final cant in _carrito.values) {
      total += cant;
    }
    return total;
  }

  double get _subtotal {
    double sub = 0.0;
    _carrito.forEach((pId, cant) {
      final p = _productos.firstWhere((prod) => prod['id_producto'] == pId,
          orElse: () => null);
      if (p != null) {
        sub += double.parse(p['precio_unitario'].toString()) * cant;
      }
    });
    return sub;
  }

  double get _descuentoEstimado {
    if (_cantidadUmbral == null || _porcentajeDescuento == null || !_configuracionActiva) {
      return 0.0;
    }
    if (_cantidadTotal > _cantidadUmbral!) {
      return _subtotal * (_porcentajeDescuento! / 100);
    }
    return 0.0;
  }

  double get _totalEstimado =>
      _subtotal - _descuentoEstimado > 0 ? _subtotal - _descuentoEstimado : 0.0;

  bool get _configuracionDescuentoDisponible =>
      !_cargandoConfiguracion &&
      _errorConfiguracion == null &&
      _cantidadUmbral != null &&
      _porcentajeDescuento != null;

  String get _resumenPoliticaDescuento {
    if (!_configuracionDescuentoDisponible) {
      return 'Descuento · cálculo al crear pedido';
    }
    final porcentaje = _porcentajeDescuento!.toStringAsFixed(0);
    final objetivo = _cantidadUmbral! + 1;
    if (_cantidadTotal == 0) {
      return 'Descuento $porcentaje% desde $objetivo u.';
    }
    if (_descuentoEstimado > 0) {
      return 'Descuento $porcentaje% · $_cantidadTotal u. · '
          '-\$${_descuentoEstimado.toStringAsFixed(2)}';
    }
    return 'Descuento $porcentaje% · $_cantidadTotal/$objetivo u.';
  }

  String get _detallePoliticaDescuento {
    if (_cargandoConfiguracion) {
      return 'Consultando la política configurada en el servidor.';
    }
    if (_errorConfiguracion != null) return _errorConfiguracion!;
    if (!_configuracionActiva) {
      return 'Descuento por volumen temporalmente inactivo.';
    }
    return 'Regla: ${_porcentajeDescuento?.toStringAsFixed(0)}% al superar '
        '${_cantidadUmbral ?? 30} unidades.\n'
        'Unidades actuales: $_cantidadTotal.\n'
        'El backend determina el subtotal, descuento y total definitivos '
        'al crear el pedido.';
  }

  Future<void> _crearPedido() async {
    if (_carrito.isEmpty) {
      if (!mounted) return; AppDialog.show(context,
          title: 'Carrito Vacío',
          message: 'Por favor añada al menos un producto.',
          type: DialogType.error);
      return;
    }
    setState(() => _isLoading = true);
    try {
      final headers = await _getHeaders();
      final detalles = _carrito.entries
          .map((e) => {'id_producto': e.key, 'cantidad': e.value.toDouble()})
          .toList();

      final res = await _client.post(
        Uri.parse('$_baseUrl/api/v1/pedidos/'),
        headers: headers,
        body: jsonEncode({
          'detalles': detalles,
        }),
      );

      if (!mounted) return;

      if (res.statusCode == 201) {
        final data = jsonDecode(res.body);
        final tSubtotal = double.parse(data['subtotal'].toString());
        final tDescuento = double.parse(data['descuento'].toString());
        final tTotal = double.parse(data['total'].toString());
        final tPorcentaje = data['porcentaje_descuento_aplicado'] != null ? double.parse(data['porcentaje_descuento_aplicado'].toString()) : 0.0;

        String msg = 'Pedido creado exitosamente en estado Borrador.\nSubtotal: \$${tSubtotal.toStringAsFixed(2)}\nTotal: \$${tTotal.toStringAsFixed(2)}';
        if (tPorcentaje > 0) {
          msg += '\nDescuento por volumen aplicado: ${tPorcentaje.toStringAsFixed(0)}% (-\$${tDescuento.toStringAsFixed(2)})';
        }

        if (!mounted) return; AppDialog.show(context,
            title: 'Éxito',
            message: msg,
            type: DialogType.success);
        setState(() {
          _carrito.clear();
        });
      } else {
        final err = jsonDecode(res.body)['detail'];
        if (!mounted) return; AppDialog.show(context,
            title: 'Error',
            message: err ?? 'No se pudo crear el pedido.',
            type: DialogType.error);
      }
    } catch (e) {
      // ignore
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final productosFiltrados = filterProductos(_productos, _searchCtrl.text, tipoProducto: _filtroTipo);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 8.0),
                  child: ModuleSearchFilterBar(
                    searchController: _searchCtrl,
                    searchHint: 'Buscar por nombre...',
                    onSearchChanged: (_) => setState(() {}),
                    onClearSearch: () {
                      _searchCtrl.clear();
                      setState(() {});
                    },
                    filterLabel: 'Tipo',
                    selectedFilter: _filtroTipo,
                    filterOptions: const ['Todos', 'Balanceado', 'Insumo', 'Medicamento', 'Equipo'],
                    onFilterChanged: (val) {
                      if (val != null) setState(() => _filtroTipo = val);
                    },
                  ),
                ),
                // Catálogo de Productos
                Expanded(
                  flex: 3,
                  child: productosFiltrados.isEmpty
                      ? const Center(child: Text('No se encontraron productos.'))
                      : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: productosFiltrados.length,
                    itemBuilder: (_, i) {
                      final p = productosFiltrados[i];
                      final pId = p['id_producto'];
                      final cant = _carrito[pId] ?? 0;
                      return Card(
                        color: isDark
                            ? Colors.white.withOpacity(0.04)
                            : Colors.white,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final isNarrow = constraints.maxWidth < 400;

                            final imageWidget = ProductImagePreview(
                              remoteUrl: p['imagen_url']?.toString(),
                              width: 64,
                              height: 64,
                            );

                            final infoWidget = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${p['nombre']}',
                                    softWrap: true,
                                    maxLines: 3,
                                    style: const TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 4),
                                Text(
                                    'Precio: \$${p['precio_unitario']} | Stock: ${p['stock_actual']}${double.parse(p['stock_actual'].toString()) <= 0 ? ' (Sin stock)' : ''}'),
                              ],
                            );

                            final controlsWidget = Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                                  onPressed: () {
                                    if (cant > 0) {
                                      setState(() {
                                        if (cant == 1) {
                                          _carrito.remove(pId);
                                        } else {
                                          _carrito[pId] = cant - 1;
                                        }
                                      });
                                    }
                                  },
                                ),
                                Text('$cant',
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                IconButton(
                                  icon: Icon(Icons.add_circle_outline,
                                      color: (double.parse(p['stock_actual'].toString()) <= 0 ||
                                              cant >= double.parse(p['stock_actual'].toString()))
                                          ? Colors.grey
                                          : Colors.green),
                                  onPressed: (double.parse(p['stock_actual'].toString()) <= 0 ||
                                          cant >= double.parse(p['stock_actual'].toString()))
                                      ? null
                                      : () {
                                          setState(() => _carrito[pId] = cant + 1);
                                        },
                                ),
                              ],
                            );

                            if (isNarrow) {
                              return Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        imageWidget,
                                        const SizedBox(width: 12),
                                        Expanded(child: infoWidget),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: controlsWidget,
                                    ),
                                  ],
                                ),
                              );
                            }

                            return Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  imageWidget,
                                  const SizedBox(width: 12),
                                  Expanded(child: infoWidget),
                                  const SizedBox(width: 8),
                                  controlsWidget,
                                ],
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
                // Panel de checkout
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(24),
                        topRight: Radius.circular(24)),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withOpacity(0.05),
                          blurRadius: 10,
                          spreadRadius: 2)
                    ],
                  ),
                  child: Column(
                    children: [
                      // Política de descuento por volumen
                      Container(
                        key: const Key('volumeDiscountCard'),
                        constraints: const BoxConstraints(minHeight: 48),
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withOpacity(0.04)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? Colors.white12
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() {
                              _detallesDescuentoExpandidos =
                                  !_detallesDescuentoExpandidos;
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _resumenPoliticaDescuento,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (_cargandoConfiguracion)
                                        const Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          child: SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                        ),
                                      if (_isAdmin)
                                        SizedBox(
                                          width: 36,
                                          height: 36,
                                          child: IconButton(
                                            icon: const Icon(Icons.settings),
                                            iconSize: 20,
                                            tooltip: 'Configurar descuento',
                                            onPressed:
                                                _configurarDescuentoDialog,
                                            padding: EdgeInsets.zero,
                                          ),
                                        ),
                                      Icon(
                                        _detallesDescuentoExpandidos
                                            ? Icons.expand_less
                                            : Icons.expand_more,
                                        size: 22,
                                      ),
                                    ],
                                  ),
                                  if (_detallesDescuentoExpandidos) ...[
                                    const Divider(height: 10),
                                    Text(
                                      _detallePoliticaDescuento,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: _errorConfiguracion != null
                                            ? Colors.red
                                            : (isDark
                                                ? Colors.white70
                                                : Colors.black54),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Subtotal:', style: TextStyle(fontSize: 16)),
                          Text('\$${_subtotal.toStringAsFixed(2)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const Divider(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Total:', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          Text('\$${_totalEstimado.toStringAsFixed(2)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF0284C7))),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _crearPedido,
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              foregroundColor: Colors.white),
                          child: const Text('Crear Pedido Borrador', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                )
              ],
            ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
// 6. MÓDULO VENTAS (COBROS Y PROFORMA DIGITAL)
// ════════════════════════════════════════════════════════════════
class VentasModule extends StatefulWidget {
  final http.Client? httpClient;
  final PaymentEvidencePicker? evidencePicker;
  const VentasModule({super.key, this.httpClient, this.evidencePicker});

  @override
  State<VentasModule> createState() => _VentasModuleState();
}

class _VentasModuleState extends State<VentasModule> {
  List<dynamic> _pedidos = [];
  bool _isLoading = false;

  late final http.Client _client;
  late final bool _ownsClient;
  late final PaymentEvidencePicker _evidencePicker;

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.httpClient == null;
    _client = widget.httpClient ?? http.Client();
    _evidencePicker =
        widget.evidencePicker ?? GalleryPaymentEvidencePicker();
    _cargarPedidos();
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
    super.dispose();
  }

  Future<void> _cargarPedidos() async {
    setState(() => _isLoading = true);
    try {
      final headers = await _getHeaders();
      final res = await _client.get(
          Uri.parse('$_baseUrl/api/v1/pedidos/?estado=borrador'),
          headers: headers);
      if (res.statusCode == 200) {
        setState(() => _pedidos = jsonDecode(res.body));
      }
    } catch (e) {
      // ignore
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _cobrarDialog(dynamic pedido) async {
    String selectedMetodo = 'efectivo';
    String amountValue = pedido['total'].toString();
    XFile? selectedEvidence;
    String? selectedEvidenceName;
    Uint8List? evidencePreview;
    int evidenceSize = 0;
    String? validationError;
    bool submitting = false;

    final venta = await showDialog<dynamic>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (context, setDialogState) {
              final List<dynamic> detalles = pedido['detalles'] ?? [];
              final subtotal =
                  double.tryParse(pedido['subtotal']?.toString() ?? '') ?? 0;
              final descuento =
                  double.tryParse(pedido['descuento']?.toString() ?? '') ?? 0;
              final total =
                  double.tryParse(pedido['total']?.toString() ?? '') ?? 0;

              Future<void> pickEvidence() async {
                try {
                  final picked = await _evidencePicker.pickFromGallery();
                  if (!ctx.mounted) return;
                  if (picked == null) return;
                  final length = await picked.length();
                  final bytes = await picked.readAsBytes();
                  if (!ctx.mounted) return;
                  if (length == 0 || bytes.isEmpty) {
                    setDialogState(() => validationError =
                        'La evidencia seleccionada está vacía');
                    return;
                  }
                  if (length > 5 * 1024 * 1024 ||
                      bytes.length > 5 * 1024 * 1024) {
                    setDialogState(() => validationError =
                        'La evidencia no puede superar 5 MB');
                    return;
                  }
                  setDialogState(() {
                    selectedEvidence = picked;
                    selectedEvidenceName =
                        normalizePaymentEvidenceFilename(picked.name);
                    evidencePreview = bytes;
                    evidenceSize = length;
                    validationError = null;
                  });
                } catch (_) {
                  if (ctx.mounted) {
                    setDialogState(() => validationError =
                        'No se pudo leer la evidencia seleccionada');
                  }
                }
              }

              Future<void> submit() async {
                if (submitting) return;
                var completed = false;
                final recibido = double.tryParse(amountValue) ?? 0;
                if (recibido < total) {
                  setDialogState(() => validationError =
                      'El monto pagado debe ser mayor o igual al total');
                  return;
                }
                if (selectedMetodo == 'transferencia' &&
                    selectedEvidence == null) {
                  setDialogState(() => validationError =
                      'Selecciona la evidencia de transferencia');
                  return;
                }
                setDialogState(() {
                  submitting = true;
                  validationError = null;
                });
                try {
                  final request = http.MultipartRequest(
                    'POST',
                    Uri.parse(
                        '$_baseUrl/api/v1/ventas/pagar/${pedido['id_pedido']}'),
                  );
                  final headers = await _getHeaders();
                  headers.forEach((key, value) {
                    if (key.toLowerCase() != 'content-type') {
                      request.headers[key] = value;
                    }
                  });
                  request.fields['metodo_pago'] = selectedMetodo;
                  request.fields['monto_pagado'] = recibido.toString();
                  if (selectedMetodo == 'transferencia' &&
                      selectedEvidence != null) {
                    final bytes = await selectedEvidence!.readAsBytes();
                    request.files.add(http.MultipartFile.fromBytes(
                      'evidencia',
                      bytes,
                      filename: selectedEvidenceName!,
                    ));
                  }
                  final streamed = await _client.send(request);
                  final response = await http.Response.fromStream(streamed);
                  if (!ctx.mounted) return;
                  if (response.statusCode == 201) {
                    completed = true;
                    Navigator.of(ctx).pop(jsonDecode(response.body));
                    return;
                  }
                  String message = 'No se pudo registrar la venta.';
                  try {
                    final decoded = jsonDecode(response.body);
                    if (decoded is Map && decoded['detail'] != null) {
                      message = decoded['detail'].toString();
                    }
                  } catch (_) {}
                  setDialogState(() => validationError = message);
                } catch (_) {
                  if (ctx.mounted) {
                    setDialogState(() => validationError =
                        'No se pudo registrar la venta.');
                  }
                } finally {
                  if (ctx.mounted && !completed) {
                    setDialogState(() => submitting = false);
                  }
                }
              }

              return AlertDialog(
                title: Text('Procesar Cobro',
                    style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
                backgroundColor:
                    isDark ? const Color(0xFF1E293B) : Colors.white,
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                    Text('Pedido ID: ${pedido['id_pedido'].substring(0, 8)}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    // Lista de productos
                    ...detalles.map<Widget>((d) {
                      return OrderProductLine(
                        producto: d['producto'],
                        cantidad: d['cantidad'] ?? 0,
                        precioUnitario: d['precio_unitario'] ?? 0,
                        subtotal: d['subtotal'] ?? 0,
                        compact: true,
                      );
                    }),
                    const Divider(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Subtotal:'),
                        Text('\$${subtotal.toStringAsFixed(2)}'),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Descuento:'),
                        Text('\$${descuento.toStringAsFixed(2)}'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total a pagar:',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        Text('\$${total.toStringAsFixed(2)}',
                            style: const TextStyle(
                                fontSize: 16,
                                color: Color(0xFF0284C7),
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      value: selectedMetodo,
                      decoration:
                          const InputDecoration(labelText: 'Método de Pago'),
                      items: const [
                        DropdownMenuItem(
                            value: 'efectivo', child: Text('Efectivo')),
                        DropdownMenuItem(
                            value: 'transferencia',
                            child: Text('Transferencia Bancaria')),
                      ],
                      onChanged: submitting
                          ? null
                          : (val) => setDialogState(() {
                                selectedMetodo = val ?? 'efectivo';
                                validationError = null;
                                if (selectedMetodo == 'efectivo') {
                                  selectedEvidence = null;
                                  selectedEvidenceName = null;
                                  evidencePreview = null;
                                  evidenceSize = 0;
                                }
                              }),
                    ),
                    TextFormField(
                      initialValue: amountValue,
                      enabled: !submitting,
                      keyboardType: TextInputType.number,
                      onChanged: (value) => amountValue = value,
                      decoration:
                          const InputDecoration(labelText: 'Monto Recibido'),
                    ),
                    if (selectedMetodo == 'transferencia') ...[
                      const SizedBox(height: 16),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Evidencia de transferencia *',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'JPG, JPEG, PNG o WEBP · máximo 5 MB',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: submitting ? null : pickEvidence,
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: Text(selectedEvidence == null
                            ? 'Seleccionar imagen'
                            : 'Reemplazar imagen'),
                      ),
                      if (selectedEvidence != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 64,
                              height: 64,
                              child: Image.memory(
                                evidencePreview!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(
                                    Icons.insert_drive_file_outlined),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(selectedEvidenceName!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                  Text(
                                      '${(evidenceSize / 1024).toStringAsFixed(1)} KB'),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Quitar evidencia',
                              onPressed: submitting
                                  ? null
                                  : () => setDialogState(() {
                                        selectedEvidence = null;
                                        selectedEvidenceName = null;
                                        evidencePreview = null;
                                        evidenceSize = 0;
                                      }),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ],
                    ],
                    if (validationError != null) ...[
                      const SizedBox(height: 12),
                      Text(validationError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.red)),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed:
                        submitting ? null : () => Navigator.pop(ctx),
                    child: const Text('Cancelar')),
                ElevatedButton(
                  onPressed: submitting ? null : submit,
                  child: submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Completar Transacción'),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted || venta == null) return;
    await _cargarPedidos();
    if (mounted) {
      _mostrarProformaDigital(venta);
    }
  }

  void _mostrarProformaDigital(dynamic venta) {
    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final ped = venta['pedido'] ?? {};
        final List<dynamic> detalles = ped['detalles'] ?? [];

        return Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('PROFORMA DIGITAL',
                          style: GoogleFonts.inter(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                              color: const Color(0xFF0284C7))),
                      const Icon(Icons.receipt_long,
                          color: Color(0xFF0284C7), size: 28),
                    ],
                  ),
                  const Divider(height: 24),
                  Text('Venta ID: ${venta['id_venta']}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  Text(
                      'Fecha: ${venta['fecha_venta']?.substring(0, 19).replaceFirst('T', ' ')}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 12),
                  const Text('Detalle de Productos:',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...detalles.map((d) {
                    return OrderProductLine(
                      producto: d['producto'],
                      cantidad: d['cantidad'] ?? 0,
                      precioUnitario: d['precio_unitario'] ?? 0,
                      subtotal: d['subtotal'] ?? 0,
                      compact: false,
                    );
                  }),
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Subtotal:'),
                      Text('\$${ped['subtotal']}'),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Descuento:'),
                      Text('\$${ped['descuento']}'),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total Pagado:',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      Text('\$${ped['total']}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: Color(0xFF0284C7))),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                      'Método de Pago: ${venta['metodo_pago']?.toString().toUpperCase()}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white),
                    child: const Text('Listo'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _pedidos.isEmpty
              ? const Center(child: Text('No hay pedidos pendientes de cobro.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _pedidos.length,
                  itemBuilder: (_, i) {
                    final ped = _pedidos[i];
                    return Card(
                      color: isDark
                          ? Colors.white.withOpacity(0.04)
                          : Colors.white,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                      child: ListTile(
                        title: Text(
                            'Pedido #${ped['id_pedido'].substring(0, 8)}',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                            'Fecha: ${ped['fecha_pedido']?.substring(0, 10)}\nProductos: ${(ped['detalles'] as List?)?.length ?? 0}\nTotal: \$${ped['total']}'),
                        trailing: ElevatedButton(
                          onPressed: () => _cobrarDialog(ped),
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white),
                          child: const Text('Cobrar'),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
// 7. MÓDULO REPORTES (KPI DASHBOARD)
// ════════════════════════════════════════════════════════════════
class ReportesModule extends StatefulWidget {
  final http.Client? httpClient;
  const ReportesModule({super.key, this.httpClient});

  @override
  State<ReportesModule> createState() => _ReportesModuleState();
}

class _ReportesModuleState extends State<ReportesModule> {
  final _searchCtrl = TextEditingController();
  String _filtroUsuario = 'Todos';
  int _selectedTab = 0;

  List<dynamic> _ventas = [];
  List<dynamic> _pedidos = [];
  List<dynamic> _usuarios = [];
  List<dynamic> _productosEnAlerta = [];
  bool _isLoading = false;
  String? _loadError;

  late http.Client _client;
  bool _ownsClient = false;
  final _baseUrl = 'https://amazonfish-backend.onrender.com';
  final _authService = AuthService();

  Future<Map<String, String>> _getHeaders() async {
    final token = await _authService.getToken();
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.httpClient == null;
    _client = widget.httpClient ?? http.Client();
    _cargarReportes();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    if (_ownsClient) _client.close();
    super.dispose();
  }

  Future<void> _cargarReportes() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final headers = await _getHeaders();
      List<dynamic>? ventasCargadas;
      List<dynamic>? pedidosCargados;
      List<dynamic>? usuariosCargados;
      List<dynamic>? productosCargados;

      // GET Ventas
      try {
        final resV = await _client.get(Uri.parse('$_baseUrl/api/v1/ventas/'), headers: headers);
        if (resV.statusCode == 200) {
          final decoded = jsonDecode(resV.body);
          if (decoded is List) ventasCargadas = decoded;
        } else {
          debugPrint('Ventas error: ${resV.statusCode}');
        }
      } catch (e) {
        debugPrint('Ventas exception');
      }

      // GET Pedidos
      try {
        final resP = await _client.get(Uri.parse('$_baseUrl/api/v1/pedidos/'), headers: headers);
        if (resP.statusCode == 200) {
          final decoded = jsonDecode(resP.body);
          if (decoded is List) pedidosCargados = decoded;
        } else {
          debugPrint('Pedidos error: ${resP.statusCode}');
        }
      } catch (e) {
        debugPrint('Pedidos exception');
      }

      // GET Usuarios
      try {
        final resU = await _client.get(Uri.parse('$_baseUrl/api/v1/usuarios/'), headers: headers);
        if (resU.statusCode == 200) {
          final decoded = jsonDecode(resU.body);
          if (decoded is List) usuariosCargados = decoded;
        } else {
          debugPrint('Usuarios error: ${resU.statusCode}');
        }
      } catch (e) {
        debugPrint('Usuarios exception');
      }

      // GET Productos
      try {
        final resPr = await _client.get(Uri.parse('$_baseUrl/api/v1/productos/'), headers: headers);
        if (resPr.statusCode == 200) {
          final decoded = jsonDecode(resPr.body);
          if (decoded is List) productosCargados = decoded;
        } else {
          debugPrint('Productos error: ${resPr.statusCode}');
        }
      } catch (e) {
        debugPrint('Productos exception');
      }

      if (!mounted) return;

      setState(() {
        if (ventasCargadas != null) _ventas = ventasCargadas;
        if (pedidosCargados != null) _pedidos = pedidosCargados;
        if (usuariosCargados != null) _usuarios = usuariosCargados;
        if (productosCargados != null) {
          final alertas = productosCargados.where((p) {
            if (p is! Map) return false;
            final stock = double.tryParse(p['stock_actual']?.toString() ?? '');
            final minimo = double.tryParse(p['stock_minimo']?.toString() ?? '');
            return stock != null && minimo != null && stock < minimo;
          }).toList(growable: false);
          alertas.sort((a, b) {
            final faltanteA = _cantidadFaltante(a as Map);
            final faltanteB = _cantidadFaltante(b as Map);
            final porFaltante = faltanteB.compareTo(faltanteA);
            if (porFaltante != 0) return porFaltante;
            return (a['nombre']?.toString() ?? '').toLowerCase().compareTo(
                  (b['nombre']?.toString() ?? '').toLowerCase(),
                );
          });
          _productosEnAlerta = alertas;
        }

        if (ventasCargadas == null || pedidosCargados == null || usuariosCargados == null) {
          _loadError = 'Error parcial al cargar datos.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = 'Error de conexión.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  double get _totalRecaudado {
    double total = 0.0;
    for (var v in _ventas) {
      total += double.tryParse(v['monto_pagado']?.toString() ?? '0') ?? 0;
    }
    return total;
  }

  double _cantidadFaltante(Map producto) {
    final stock = double.tryParse(producto['stock_actual']?.toString() ?? '') ?? 0;
    final minimo = double.tryParse(producto['stock_minimo']?.toString() ?? '') ?? 0;
    return math.max(minimo - stock, 0).toDouble();
  }

  String _numeroStock(dynamic value) {
    final number = double.tryParse(value?.toString() ?? '') ?? 0;
    return number == number.roundToDouble()
        ? number.toInt().toString()
        : number.toStringAsFixed(2);
  }

  void _mostrarProductosEnAlerta() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: Text('Productos en alerta (${_productosEnAlerta.length})'),
        content: SizedBox(
          width: 520,
          height: _productosEnAlerta.isEmpty
              ? 48
              : math.min(_productosEnAlerta.length * 150, 500).toDouble(),
          child: _productosEnAlerta.isEmpty
              ? const Text('No hay productos con stock bajo')
              : ListView.separated(
                  itemCount: _productosEnAlerta.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (_, index) {
                    final producto = _productosEnAlerta[index] as Map;
                    final unidad = producto['unidad_medida']?.toString() ?? '';
                    final imageUrl = producto['imagen_url']?.toString() ?? '';
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 52,
                          height: 52,
                          child: imageUrl.isEmpty
                              ? const Icon(Icons.inventory_2_outlined)
                              : Image.network(
                                  imageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      const Icon(Icons.inventory_2_outlined),
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                producto['nombre']?.toString() ??
                                    'Producto sin nombre',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                              Text(
                                  'Código: ${producto['codigo_producto'] ?? 'N/A'}'),
                              Text(
                                  'Tipo: ${producto['tipo_producto'] ?? 'N/A'}'),
                              Text(
                                  'Stock actual: ${_numeroStock(producto['stock_actual'])} $unidad'),
                              Text(
                                  'Mínimo: ${_numeroStock(producto['stock_minimo'])} $unidad'),
                              Text(
                                'Faltan: ${_numeroStock(_cantidadFaltante(producto))} $unidad',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.orange),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  String _getOptionForUser(String id) {
    final u = resolverUsuario(id, _usuarios);
    if (u == null) return '';
    final username = u['username'];
    final fullName = getNombreCompletoUsuario(u);
    if (fullName.isEmpty) return '@$username';
    return '$fullName (@$username)';
  }

  void _abrirDetalle(Map<String, dynamic> pedido, Map<String, dynamic>? ventaAsociada) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        final u = resolverUsuario(pedido['id_usuario']?.toString(), _usuarios);
        final username = u != null ? u['username'] : 'No disponible';
        final fullName = u != null ? getNombreCompletoUsuario(u) : 'No disponible';

        final detalles = pedido['detalles'] as List? ?? [];

        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 500, maxHeight: 700),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Detalle del Pedido #${pedido['id_pedido']?.toString().substring(0, 8) ?? ''}',
                        style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                    ),
                  ],
                ),
                const Divider(),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Persona: $fullName', style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text('Usuario: @$username'),
                        Text('Fecha: ${pedido['fecha_pedido']?.toString().substring(0, 10) ?? 'N/A'}'),
                        Text('Estado: ${pedido['estado'] ?? 'N/A'}'),
                        Text('ID: ${pedido['id_pedido'] ?? 'N/A'}'),

                        if (ventaAsociada != null) ...[
                          const SizedBox(height: 16),
                          Text('Información de Pago', style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 16)),
                          Text('Venta #${ventaAsociada['id_venta']?.toString().substring(0, 8) ?? 'N/A'}'),
                          Text('Fecha: ${ventaAsociada['fecha_venta']?.toString().substring(0, 10) ?? 'N/A'}'),
                          Text('Método de pago: ${ventaAsociada['metodo_pago'] ?? 'N/A'}'),
                          Text('Monto pagado: \$${ventaAsociada['monto_pagado'] ?? '0.0'}'),
                          if (ventaAsociada['tiene_evidencia'] == true)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () => showPrivateEvidenceDialog(
                                  context: dialogContext,
                                  client: _client,
                                  baseUrl: _baseUrl,
                                  idVenta: ventaAsociada['id_venta'].toString(),
                                  headersProvider: _getHeaders,
                                ),
                                icon: const Icon(Icons.image_outlined),
                                label: const Text('Mostrar evidencia'),
                              ),
                            ),
                        ],

                        const SizedBox(height: 16),
                        Text('Productos', style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 8),

                        ...detalles.map((d) {
                          if (d is! Map) return const SizedBox.shrink();

                          return OrderProductLine(
                            producto: d['producto'] ?? {'nombre': 'Producto no disponible'},
                            cantidad: double.tryParse(d['cantidad']?.toString() ?? '0') ?? 0,
                            precioUnitario: double.tryParse(d['precio_unitario']?.toString() ?? '0') ?? 0,
                            subtotal: double.tryParse(d['subtotal']?.toString() ?? '0') ?? 0,
                            compact: true,
                          );
                        }),

                        const SizedBox(height: 16),
                        const Divider(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(child: Text('Subtotal:')),
                            Text('\$${pedido['subtotal'] ?? '0.0'}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(child: Text('Descuento:')),
                            Text('\$${pedido['descuento'] ?? '0.0'}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(child: Text('Total:', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                            Text('\$${pedido['total'] ?? '0.0'}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.lightBlue)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final pedidosFiltrados = filterPedidosPorUsuario(_pedidos, _usuarios, _searchCtrl.text, _filtroUsuario);
    final ventasFiltradas = filterVentasPorUsuario(_ventas, _usuarios, _searchCtrl.text, _filtroUsuario);

    final Set<String> dropdownOptions = {'Todos'};
    for (var u in _usuarios) {
      final name = _getOptionForUser(u['id_usuario']?.toString() ?? '');
      if (name.isNotEmpty) dropdownOptions.add(name);
    }

    String idFromOption(String opt) {
      if (opt == 'Todos') return 'Todos';
      for (var u in _usuarios) {
        final uId = u['id_usuario']?.toString() ?? '';
        if (_getOptionForUser(uId) == opt) return uId;
      }
      return 'Todos';
    }

    String optionFromId(String id) {
      if (id == 'Todos') return 'Todos';
      final name = _getOptionForUser(id);
      if (name.isEmpty) return 'Todos';
      return name;
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          if (_loadError != null)
            Container(
              padding: const EdgeInsets.all(8),
              margin: const EdgeInsets.only(bottom: 16),
              color: Colors.red.withOpacity(0.1),
              child: Row(
                children: [
                  const Icon(Icons.error, color: Colors.red),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_loadError!, style: const TextStyle(color: Colors.red))),
                  TextButton(
                    onPressed: _cargarReportes,
                    child: const Text('Reintentar', style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text('Resumen Comercial', style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final kpi1 = _kpiCard(title: 'Total Recaudado', value: '\$${_totalRecaudado.toStringAsFixed(2)}', color: Colors.green, icon: Icons.payments, isDark: isDark);
                    final kpi2 = _kpiCard(title: 'Ventas Realizadas', value: '${_ventas.length}', color: Colors.blue, icon: Icons.shopping_cart, isDark: isDark);
                    final kpi3 = _kpiCard(
                      title: 'Productos en Alerta',
                      value: '${_productosEnAlerta.length}',
                      color: Colors.orange,
                      icon: Icons.warning,
                      isDark: isDark,
                      actionLabel: 'Ver productos',
                      onTap: _mostrarProductosEnAlerta,
                    );

                    if (constraints.maxWidth < 360) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          kpi1, const SizedBox(height: 12),
                          kpi2, const SizedBox(height: 12),
                          kpi3,
                        ],
                      );
                    } else if (constraints.maxWidth < 600) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(child: kpi1),
                              const SizedBox(width: 12),
                              Expanded(child: kpi2),
                            ],
                          ),
                          const SizedBox(height: 12),
                          kpi3,
                        ],
                      );
                    } else {
                      return Row(
                        children: [
                          Expanded(child: kpi1),
                          const SizedBox(width: 12),
                          Expanded(child: kpi2),
                          const SizedBox(width: 12),
                          Expanded(child: kpi3),
                        ],
                      );
                    }
                  },
                ),

                const SizedBox(height: 24),
                ModuleSearchFilterBar(
                  searchController: _searchCtrl,
                  searchHint: 'Buscar por persona, usuario o ID...',
                  onSearchChanged: (val) {
                    setState(() {});
                  },
                  onClearSearch: () {
                    _searchCtrl.clear();
                    setState(() {});
                  },
                  filterLabel: 'Filtrar por Usuario',
                  selectedFilter: optionFromId(_filtroUsuario),
                  filterOptions: dropdownOptions.toList(),
                  onFilterChanged: (val) {
                    if (val != null) {
                      setState(() => _filtroUsuario = idFromOption(val));
                    }
                  },
                ),

                const SizedBox(height: 24),
                Container(
                  height: 48,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white.withOpacity(0.1) : Colors.grey[200],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedTab = 0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: _selectedTab == 0 ? (isDark ? Colors.grey[800] : Colors.white) : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: _selectedTab == 0 ? [const BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2))] : [],
                            ),
                            alignment: Alignment.center,
                            child: Text('Historial de Pedidos', style: GoogleFonts.inter(fontWeight: _selectedTab == 0 ? FontWeight.bold : FontWeight.normal, color: _selectedTab == 0 ? (isDark ? Colors.white : Colors.black) : (isDark ? Colors.white54 : Colors.black54))),
                          ),
                        ),
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedTab = 1),
                          child: Container(
                            decoration: BoxDecoration(
                              color: _selectedTab == 1 ? (isDark ? Colors.grey[800] : Colors.white) : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: _selectedTab == 1 ? [const BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2))] : [],
                            ),
                            alignment: Alignment.center,
                            child: Text('Últimas Transacciones', style: GoogleFonts.inter(fontWeight: _selectedTab == 1 ? FontWeight.bold : FontWeight.normal, color: _selectedTab == 1 ? (isDark ? Colors.white : Colors.black) : (isDark ? Colors.white54 : Colors.black54))),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                if (_selectedTab == 0) ...[
                  if (pedidosFiltrados.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: Text('No se encontraron pedidos para los filtros seleccionados.')),
                    )
                  else
                    ...pedidosFiltrados.map((p) {
                      final idUsuario = p['id_usuario']?.toString();
                      final u = resolverUsuario(idUsuario, _usuarios);
                      final fullName = u != null ? getNombreCompletoUsuario(u) : 'Usuario no disponible';
                      final username = u != null ? '@${u['username']}' : '';
                      final detalles = p['detalles'] as List? ?? [];
                      final estado = p['estado']?.toString().toLowerCase() ?? '';

                      IconData iconoEstado;
                      Color colorEstado;
                      if (estado == 'borrador') {
                        iconoEstado = Icons.edit_document;
                        colorEstado = Colors.grey;
                      } else if (estado == 'pagado') {
                        iconoEstado = Icons.check_circle;
                        colorEstado = Colors.green;
                      } else if (estado == 'enviado') {
                        iconoEstado = Icons.local_shipping;
                        colorEstado = Colors.blue;
                      } else if (estado == 'pendiente') {
                        iconoEstado = Icons.hourglass_empty;
                        colorEstado = Colors.orange;
                      } else if (estado == 'entregado') {
                        iconoEstado = Icons.inventory;
                        colorEstado = Colors.teal;
                      } else {
                        iconoEstado = Icons.receipt;
                        colorEstado = Colors.grey;
                      }

                      return Card(
                        color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            Map<String, dynamic>? ventaAsociada;
                            if (estado == 'pagado') {
                              ventaAsociada = _ventas.firstWhere((v) {
                                final vPed = v['pedido'];
                                return vPed is Map && vPed['id_pedido'] == p['id_pedido'];
                              }, orElse: () => null);
                            }
                            _abrirDetalle(p, ventaAsociada);
                          },
                          child: ListTile(
                            leading: Icon(iconoEstado, color: colorEstado, size: 32),
                            title: Text('Pedido #${p['id_pedido']?.toString().substring(0, 8) ?? 'N/A'} - $fullName $username', style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${p['fecha_pedido']?.toString().substring(0, 10) ?? 'N/A'} | Estado: $estado | Prods: ${detalles.length}'),
                            trailing: Text('\$${p['total'] ?? '0.0'}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                      );
                    })
                ] else ...[
                  if (ventasFiltradas.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: Text('No se encontraron transacciones.')),
                    )
                  else
                    ...ventasFiltradas.take(5).map((v) {
                      final vPed = v['pedido'];
                      final idUsuario = vPed is Map ? vPed['id_usuario']?.toString() : null;
                      final u = resolverUsuario(idUsuario, _usuarios);
                      final fullName = u != null ? getNombreCompletoUsuario(u) : 'Usuario no disponible';
                      final username = u != null ? '@${u['username']}' : '';

                      final tieneEvidencia = v['tiene_evidencia'] == true;
                      return Card(
                        color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  Map<String, dynamic>? pedidoCompleto;
                                  if (vPed is Map && vPed.containsKey('detalles')) {
                                    pedidoCompleto = vPed as Map<String, dynamic>;
                                  } else if (vPed is Map) {
                                    pedidoCompleto = resolverPedido(vPed['id_pedido']?.toString(), _pedidos);
                                  }
                                  if (pedidoCompleto != null) {
                                    _abrirDetalle(pedidoCompleto, v);
                                  }
                                },
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.payment, color: Color(0xFF10B981), size: 32),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('Transacción #${v['id_venta']?.toString().substring(0, 8) ?? 'N/A'} - $fullName $username', style: const TextStyle(fontWeight: FontWeight.bold)),
                                          Text('Fecha: ${v['fecha_venta']?.toString().substring(0, 10) ?? 'N/A'}'),
                                          Text('Método: ${v['metodo_pago'] ?? 'N/A'}'),
                                          Text('\$${v['monto_pagado'] ?? '0.0'}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (tieneEvidencia)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: () => showPrivateEvidenceDialog(
                                      context: context,
                                      client: _client,
                                      baseUrl: _baseUrl,
                                      idVenta: v['id_venta'].toString(),
                                      headersProvider: _getHeaders,
                                    ),
                                    icon: const Icon(Icons.image_outlined),
                                    label: const Text('Mostrar evidencia'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    })
                ]
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required Color color,
    required IconData icon,
    required bool isDark,
    String? actionLabel,
    VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withOpacity(0.3)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withOpacity(0.12), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: isDark ? Colors.white70 : Colors.black54),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: 4),
            Text(actionLabel, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
          ],
            ],
          ),
        ),
      ),
    );
  }
}
