import 'package:flutter/material.dart';
import 'product_image_preview.dart';

class OrderProductLine extends StatelessWidget {
  final dynamic producto;
  final num cantidad;
  final num precioUnitario;
  final num subtotal;
  final bool compact;

  const OrderProductLine({
    super.key,
    required this.producto,
    required this.cantidad,
    required this.precioUnitario,
    required this.subtotal,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> prod =
        (producto is Map) ? Map<String, dynamic>.from(producto as Map) : {};
    final String nombre = prod['nombre']?.toString() ?? 'Producto Desconocido';
    final String unidad = prod['unidad_medida']?.toString() ?? 'unidades';
    final String? imagenUrl = prod['imagen_url']?.toString();

    final double imageSize = compact ? 48.0 : 64.0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 4.0 : 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Imagen
          ProductImagePreview(
            remoteUrl: imagenUrl,
            width: imageSize,
            height: imageSize,
          ),
          const SizedBox(width: 12),

          // Detalles
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nombre,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: compact ? 14 : 16,
                  ),
                  maxLines: compact ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  '$cantidad $unidad',
                  style: TextStyle(
                    fontSize: compact ? 12 : 14,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),

          const SizedBox(width: 8),

          // Precios
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '\$${precioUnitario.toStringAsFixed(2)} / $unidad',
                style: TextStyle(
                  fontSize: compact ? 11 : 12,
                  color: Colors.grey,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                '\$${subtotal.toStringAsFixed(2)}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: compact ? 14 : 16,
                  color: const Color(0xFF0284C7),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
