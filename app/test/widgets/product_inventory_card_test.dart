import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:amazonfish/widgets/product_inventory_card.dart';
import 'package:amazonfish/widgets/product_image_preview.dart';

void main() {
  Widget createWidget({
    required Map<String, dynamic> product,
    required bool canManage,
    VoidCallback? onEdit,
    double width = 800,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: ProductInventoryCard(
              product: product,
              canManage: canManage,
              onEdit: onEdit,
            ),
          ),
        ),
      ),
    );
  }

  group('ProductInventoryCard', () {
    testWidgets('Shows nombre, codigo_producto, stock, unidad_medida, precio_unitario', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {
          'nombre': 'Pez de prueba',
          'codigo_producto': 'COD-123',
          'stock_actual': 10,
          'stock_minimo': 5,
          'unidad_medida': 'unidades',
          'precio_unitario': 25.50,
        },
        canManage: false,
      ));

      expect(find.text('Pez de prueba'), findsOneWidget);
      expect(find.text('Código: COD-123'), findsOneWidget);
      expect(find.text('Stock: 10.0 unidades'), findsOneWidget);
      expect(find.text('\$25.5'), findsOneWidget);
    });

    testWidgets('Product with imagen_url shows ProductImagePreview with correct url', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {
          'nombre': 'Pez',
          'imagen_url': 'http://example.com/image.jpg',
        },
        canManage: false,
      ));

      final previewFinder = find.byType(ProductImagePreview);
      expect(previewFinder, findsOneWidget);
      final preview = tester.widget<ProductImagePreview>(previewFinder);
      expect(preview.remoteUrl, 'http://example.com/image.jpg');
    });

    testWidgets('Product without imagen_url shows placeholder (ProductImagePreview gets null)', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {
          'nombre': 'Pez',
        },
        canManage: false,
      ));

      final previewFinder = find.byType(ProductImagePreview);
      expect(previewFinder, findsOneWidget);
      final preview = tester.widget<ProductImagePreview>(previewFinder);
      expect(preview.remoteUrl, isNull);
    });

    testWidgets('Missing imagen_url (null) still renders', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {
          'nombre': 'Pez',
          'imagen_url': null,
        },
        canManage: false,
      ));

      expect(find.text('Pez'), findsOneWidget);
      expect(find.byType(ProductImagePreview), findsOneWidget);
    });

    testWidgets('Stock below minimum shows warning text', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {
          'nombre': 'Pez',
          'stock_actual': 2,
          'stock_minimo': 5,
        },
        canManage: false,
      ));

      expect(find.text('⚠️ ¡STOCK BAJO EL MÍNIMO!'), findsOneWidget);
    });

    testWidgets('Normal stock doesn\'t show warning', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {
          'nombre': 'Pez',
          'stock_actual': 10,
          'stock_minimo': 5,
        },
        canManage: false,
      ));

      expect(find.text('⚠️ ¡STOCK BAJO EL MÍNIMO!'), findsNothing);
    });

    testWidgets('canManage=true shows edit button', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {'nombre': 'Pez'},
        canManage: true,
      ));

      expect(find.byIcon(Icons.edit), findsOneWidget);
      expect(find.byType(IconButton), findsOneWidget);
    });

    testWidgets('canManage=false hides edit button', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {'nombre': 'Pez'},
        canManage: false,
      ));

      expect(find.byIcon(Icons.edit), findsNothing);
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('onEdit callback fires when edit pressed', (WidgetTester tester) async {
      bool editPressed = false;
      await tester.pumpWidget(createWidget(
        product: {'nombre': 'Pez'},
        canManage: true,
        onEdit: () {
          editPressed = true;
        },
      ));

      await tester.tap(find.byType(IconButton));
      expect(editPressed, isTrue);
    });

    testWidgets('Long name doesn\'t overflow (320px width constraint)', (WidgetTester tester) async {
      // The tester will throw an exception if there's a rendering overflow.
      await tester.pumpWidget(createWidget(
        product: {
          'nombre': 'Pez con un nombre extremadamente largo que seguramente causará problemas de overflow si no se maneja correctamente y se rompe la UI',
          'codigo_producto': 'COD-1234567890-LARGO',
          'stock_actual': 100,
          'stock_minimo': 5,
          'unidad_medida': 'unidades muy largas',
          'precio_unitario': 25000000.50,
        },
        canManage: true,
        width: 320,
      ));

      // Just ensure it pumped without throwing overflow exceptions
      expect(find.byType(ProductInventoryCard), findsOneWidget);
    });

    testWidgets('Long price uses FittedBox', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {
          'nombre': 'Pez',
          'precio_unitario': '9999999999.99', // very long price
        },
        canManage: true,
        width: 320,
      ));

      final fittedBoxFinder = find.ancestor(
        of: find.text('\$9999999999.99'),
        matching: find.byType(FittedBox),
      );

      expect(fittedBoxFinder, findsOneWidget);
    });

    testWidgets('Network image failure shows placeholder (through ProductImagePreview)', (WidgetTester tester) async {
      await tester.pumpWidget(createWidget(
        product: {
          'nombre': 'Pez',
          'imagen_url': 'http://invalid-url.com/image.jpg',
        },
        canManage: false,
      ));

      // Trigger the image load failure
      await tester.pumpAndSettle();

      // Should show the placeholder icon from ProductImagePreview
      expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
    });
  });
}
