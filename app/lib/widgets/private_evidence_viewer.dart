import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

typedef EvidenceHeadersProvider = Future<Map<String, String>> Function();

Future<void> showPrivateEvidenceDialog({
  required BuildContext context,
  required http.Client client,
  required String baseUrl,
  required String idVenta,
  required EvidenceHeadersProvider headersProvider,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => PrivateEvidenceViewer(
      client: client,
      baseUrl: baseUrl,
      idVenta: idVenta,
      headersProvider: headersProvider,
    ),
  );
}

class PrivateEvidenceViewer extends StatefulWidget {
  const PrivateEvidenceViewer({
    super.key,
    required this.client,
    required this.baseUrl,
    required this.idVenta,
    required this.headersProvider,
  });

  final http.Client client;
  final String baseUrl;
  final String idVenta;
  final EvidenceHeadersProvider headersProvider;

  @override
  State<PrivateEvidenceViewer> createState() => _PrivateEvidenceViewerState();
}

class _PrivateEvidenceViewerState extends State<PrivateEvidenceViewer> {
  Uint8List? _bytes;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _bytes = null;
    });
    try {
      final response = await widget.client.get(
        Uri.parse(
          '${widget.baseUrl}/api/v1/ventas/${widget.idVenta}/evidencia',
        ),
        headers: await widget.headersProvider(),
      );
      if (!mounted) return;
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        setState(() => _bytes = response.bodyBytes);
      } else if (response.statusCode == 403) {
        setState(() => _error =
            'No tienes permiso para consultar esta evidencia');
      } else if (response.statusCode == 404) {
        setState(() =>
            _error = 'La venta no tiene una evidencia disponible');
      } else {
        setState(() => _error = 'No se pudo cargar la evidencia');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo cargar la evidencia');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Evidencia de transferencia',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const Divider(),
              Flexible(
                child: Center(
                  child: _loading
                      ? const CircularProgressIndicator()
                      : _error != null
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.broken_image_outlined,
                                    size: 42),
                                const SizedBox(height: 12),
                                Text(_error!, textAlign: TextAlign.center),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _load,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Reintentar'),
                                ),
                              ],
                            )
                          : InteractiveViewer(
                              minScale: 0.8,
                              maxScale: 4,
                              child: Image.memory(
                                _bytes!,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Text(
                                  'No se pudo cargar la evidencia',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
