import 'package:flutter/material.dart';
import 'product_image_preview.dart';

/// A reusable card widget for displaying a product in the inventory list.
///
/// Does not contain any HTTP calls. Receives all data via constructor.
class ProductInventoryCard extends StatelessWidget {
  final Map<String, dynamic> product;
  final bool canManage;
  final VoidCallback? onEdit;

  const ProductInventoryCard({
    super.key,
    required this.product,
    required this.canManage,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stock = _parseDouble(product['stock_actual']);
    final minStock = _parseDouble(product['stock_minimo']);
    final underStock = stock < minStock;
    final nombre = _safeString(product['nombre']);
    final codigo = _safeString(product['codigo_producto']);
    final unidad = _safeString(product['unidad_medida']);
    final precio = _safeString(product['precio_unitario']);
    final imageUrl = product['imagen_url'];

    return Card(
      color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ProductImagePreview(
              remoteUrl: imageUrl is String ? imageUrl : null,
              width: 70,
              height: 70,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nombre,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Código: $codigo',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Stock: $stock $unidad',
                    style: TextStyle(
                      color: underStock
                          ? Colors.red
                          : (isDark ? Colors.white70 : Colors.black87),
                      fontWeight:
                          underStock ? FontWeight.bold : FontWeight.normal,
                      fontSize: 13,
                    ),
                  ),
                  if (underStock)
                    const Padding(
                      padding: EdgeInsets.only(top: 3),
                      child: Text(
                        '⚠️ ¡STOCK BAJO EL MÍNIMO!',
                        style: TextStyle(
                          color: Colors.red,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: 72,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '\$$precio',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                  if (canManage) ...[
                    const SizedBox(height: 6),
                    IconButton(
                      constraints: const BoxConstraints(),
                      padding: EdgeInsets.zero,
                      icon:
                          const Icon(Icons.edit, color: Color(0xFF0284C7), size: 22),
                      onPressed: onEdit,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _parseDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  String _safeString(dynamic value) {
    if (value == null) return '';
    return value.toString();
  }
}
