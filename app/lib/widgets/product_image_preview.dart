import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Displays a product image with priority: local > remote > placeholder.
///
/// Normalizes [remoteUrl] to handle null, empty, or whitespace-only values
/// gracefully without throwing exceptions.
class ProductImagePreview extends StatelessWidget {
  final XFile? localImage;
  final String? remoteUrl;
  final double width;
  final double height;

  const ProductImagePreview({
    super.key,
    this.localImage,
    this.remoteUrl,
    this.width = 150,
    this.height = 150,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget content;
    final normalizedUrl = _normalizeUrl(remoteUrl);

    if (localImage != null) {
      content = Image.file(
        File(localImage!.path),
        fit: BoxFit.cover,
        width: width,
        height: height,
        errorBuilder: (_, __, ___) => _buildPlaceholder(isDark),
      );
    } else if (normalizedUrl != null) {
      content = Image.network(
        normalizedUrl,
        fit: BoxFit.cover,
        width: width,
        height: height,
        loadingBuilder: (_, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return SizedBox(
            width: width,
            height: height,
            child: const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        },
        errorBuilder: (_, __, ___) => _buildPlaceholder(isDark),
      );
    } else {
      content = _buildPlaceholder(isDark);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: width,
        height: height,
        child: content,
      ),
    );
  }

  Widget _buildPlaceholder(bool isDark) {
    return Container(
      width: width,
      height: height,
      color: isDark ? Colors.white.withOpacity(0.06) : Colors.grey.shade200,
      child: Icon(
        Icons.inventory_2_outlined,
        size: width * 0.35,
        color: isDark ? Colors.white38 : Colors.black38,
      ),
    );
  }

  /// Normalizes a URL: returns null if null, empty, or whitespace-only.
  static String? _normalizeUrl(dynamic url) {
    if (url == null) return null;
    if (url is! String) return null;
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    return trimmed;
  }
}
