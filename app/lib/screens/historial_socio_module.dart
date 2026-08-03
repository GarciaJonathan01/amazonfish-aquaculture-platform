import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/auth_service.dart';
import '../widgets/order_product_line.dart';
import '../widgets/private_evidence_viewer.dart';

const String _historyBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://amazonfish-backend.onrender.com',
);

class HistorialSocioModule extends StatefulWidget {
  const HistorialSocioModule({super.key, this.httpClient});

  final http.Client? httpClient;

  @override
  State<HistorialSocioModule> createState() => _HistorialSocioModuleState();
}

class _HistorialSocioModuleState extends State<HistorialSocioModule> {
  late final http.Client _client;
  late final bool _ownsClient;
  List<dynamic> _pedidos = [];
  List<dynamic> _compras = [];
  bool _loadingPedidos = true;
  bool _loadingCompras = true;
  String? _errorPedidos;
  String? _errorCompras;

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.httpClient == null;
    _client = widget.httpClient ?? http.Client();
    _loadPedidos();
    _loadCompras();
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
    super.dispose();
  }

  Future<Map<String, String>> _headers() async {
    final token = await AuthService().getToken();
    return {
      if (token != null) 'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    };
  }

  Future<void> _loadPedidos() async {
    setState(() {
      _loadingPedidos = true;
      _errorPedidos = null;
    });
    try {
      final response = await _client.get(
        Uri.parse('$_historyBaseUrl/api/v1/pedidos/'),
        headers: await _headers(),
      );
      if (response.statusCode != 200) throw StateError('pedidos');
      final decoded = jsonDecode(response.body);
      if (decoded is! List) throw const FormatException();
      if (mounted) setState(() => _pedidos = decoded);
    } catch (_) {
      if (mounted) setState(() => _errorPedidos = 'No se pudieron cargar tus pedidos');
    } finally {
      if (mounted) setState(() => _loadingPedidos = false);
    }
  }

  Future<void> _loadCompras() async {
    setState(() {
      _loadingCompras = true;
      _errorCompras = null;
    });
    try {
      final response = await _client.get(
        Uri.parse('$_historyBaseUrl/api/v1/ventas/mis-compras'),
        headers: await _headers(),
      );
      if (response.statusCode != 200) throw StateError('compras');
      final decoded = jsonDecode(response.body);
      if (decoded is! List) throw const FormatException();
      if (mounted) setState(() => _compras = decoded);
    } catch (_) {
      if (mounted) setState(() => _errorCompras = 'No se pudieron cargar tus compras');
    } finally {
      if (mounted) setState(() => _loadingCompras = false);
    }
  }

  String _short(dynamic value) {
    final text = value?.toString() ?? '';
    return text.length <= 8 ? text : text.substring(0, 8);
  }

  String _date(dynamic value) {
    final text = value?.toString() ?? '';
    return text.length >= 10 ? text.substring(0, 10) : 'N/A';
  }

  double _number(dynamic value) =>
      double.tryParse(value?.toString() ?? '') ?? 0;

  String _money(dynamic value) => _number(value).toStringAsFixed(2);

  void _showOrderDetail(Map<String, dynamic> pedido, {Map<String, dynamic>? venta}) {
    final detalles = pedido['detalles'] is List
        ? pedido['detalles'] as List<dynamic>
        : <dynamic>[];
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 700),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        venta == null
                            ? 'Pedido #${_short(pedido['id_pedido'])}'
                            : 'Compra #${_short(venta['id_venta'])}',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const Divider(),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Fecha: ${_date(pedido['fecha_pedido'])}'),
                        Text('Estado: ${pedido['estado'] ?? 'N/A'}'),
                        if (venta != null) ...[
                          Text('Método de pago: ${venta['metodo_pago'] ?? 'N/A'}'),
                          Text('Monto pagado: \$${_money(venta['monto_pagado'])}'),
                        ],
                        const SizedBox(height: 16),
                        const Text('Productos',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        ...detalles.map((detail) {
                          final map = detail is Map ? detail : const {};
                          return OrderProductLine(
                            producto: map['producto'] ??
                                const {'nombre': 'Producto no disponible'},
                            cantidad: _number(map['cantidad']),
                            precioUnitario: _number(map['precio_unitario']),
                            subtotal: _number(map['subtotal']),
                            compact: true,
                          );
                        }),
                        const Divider(),
                        _totalRow('Subtotal', pedido['subtotal']),
                        _totalRow('Descuento', pedido['descuento']),
                        _totalRow('Total', pedido['total'], bold: true),
                        if (venta?['tiene_evidencia'] == true) ...[
                          const SizedBox(height: 16),
                          OutlinedButton.icon(
                            onPressed: () => showPrivateEvidenceDialog(
                              context: dialogContext,
                              client: _client,
                              baseUrl: _historyBaseUrl,
                              idVenta: venta!['id_venta'].toString(),
                              headersProvider: _headers,
                            ),
                            icon: const Icon(Icons.image_search),
                            label: const Text('Mostrar evidencia'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _totalRow(String label, dynamic value, {bool bold = false}) {
    return Row(
      children: [
        Expanded(
          child: Text(label,
              style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
        ),
        Text('\$${_money(value)}',
            style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
      ],
    );
  }

  Widget _state({
    required bool loading,
    required String? error,
    required VoidCallback retry,
    required List<dynamic> items,
    required String empty,
    required Widget Function(dynamic) itemBuilder,
  }) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }
    if (items.isEmpty) return Center(child: Text(empty));
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (_, index) => itemBuilder(items[index]),
    );
  }

  Widget _orderCard(dynamic item) {
    final pedido = item is Map<String, dynamic>
        ? item
        : Map<String, dynamic>.from(item as Map);
    final detalles = pedido['detalles'] is List ? pedido['detalles'] as List : const [];
    final borrador = pedido['estado']?.toString().toLowerCase() == 'borrador';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _showOrderDetail(pedido),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text('Pedido #${_short(pedido['id_pedido'])}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Chip(label: Text(pedido['estado']?.toString() ?? 'N/A')),
                ],
              ),
              Text('Fecha: ${_date(pedido['fecha_pedido'])}'),
              Text('Productos: ${detalles.length}'),
              if (borrador)
                const Text('Pendiente de cobro',
                    style: TextStyle(color: Colors.orange)),
              const SizedBox(height: 8),
              _totalRow('Subtotal', pedido['subtotal']),
              _totalRow('Descuento', pedido['descuento']),
              _totalRow('Total', pedido['total'], bold: true),
            ],
          ),
        ),
      ),
    );
  }

  Widget _purchaseCard(dynamic item) {
    final venta = item is Map<String, dynamic>
        ? item
        : Map<String, dynamic>.from(item as Map);
    final pedido = venta['pedido'] is Map
        ? Map<String, dynamic>.from(venta['pedido'] as Map)
        : <String, dynamic>{};
    final hasEvidence = venta['tiene_evidencia'] == true;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _showOrderDetail(pedido, venta: venta),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runSpacing: 6,
                children: [
                  Text('Compra #${_short(venta['id_venta'])}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('\$${_money(venta['monto_pagado'])}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              Text('Fecha: ${_date(venta['fecha_venta'])}'),
              Text('Método: ${venta['metodo_pago'] ?? 'N/A'}'),
              Text('Pedido #${_short(venta['id_pedido'] ?? pedido['id_pedido'])}'),
              Text('Total: \$${_money(pedido['total'])}'),
              if (hasEvidence) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => showPrivateEvidenceDialog(
                      context: context,
                      client: _client,
                      baseUrl: _historyBaseUrl,
                      idVenta: venta['id_venta'].toString(),
                      headersProvider: _headers,
                    ),
                    icon: const Icon(Icons.image_search),
                    label: const Text('Mostrar evidencia'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: const TabBar(
          tabs: [
            Tab(text: 'Pedidos', icon: Icon(Icons.receipt_long)),
            Tab(text: 'Compras', icon: Icon(Icons.shopping_bag)),
          ],
        ),
        body: TabBarView(
          children: [
            _state(
              loading: _loadingPedidos,
              error: _errorPedidos,
              retry: _loadPedidos,
              items: _pedidos,
              empty: 'Todavía no tienes pedidos registrados',
              itemBuilder: _orderCard,
            ),
            _state(
              loading: _loadingCompras,
              error: _errorCompras,
              retry: _loadCompras,
              items: _compras,
              empty: 'Todavía no tienes compras registradas',
              itemBuilder: _purchaseCard,
            ),
          ],
        ),
      ),
    );
  }
}
