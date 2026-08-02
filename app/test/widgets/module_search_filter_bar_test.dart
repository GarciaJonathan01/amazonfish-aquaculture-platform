import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:amazonfish/widgets/module_search_filter_bar.dart';

void main() {
  group('ModuleSearchFilterBar Widget', () {
    late TextEditingController searchCtrl;

    setUp(() {
      searchCtrl = TextEditingController();
    });

    tearDown(() {
      searchCtrl.dispose();
    });

    Widget createWidget({
      double maxWidth = 800,
      Function(String)? onSearch,
      Function()? onClear,
      Function(String?)? onFilter,
      ThemeData? theme,
    }) {
      return MaterialApp(
        theme: theme ?? ThemeData.light(),
        home: Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: ModuleSearchFilterBar(
                searchController: searchCtrl,
                searchHint: 'Buscar',
                onSearchChanged: onSearch ?? (_) {},
                onClearSearch: onClear ?? () {},
                filterLabel: 'Rol',
                selectedFilter: 'Todos',
                filterOptions: const ['Todos', 'Admin'],
                onFilterChanged: onFilter ?? (_) {},
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('Muestra campo de búsqueda y selector', (tester) async {
      await tester.pumpWidget(createWidget());

      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    });

    testWidgets('Escribir texto invoca callback', (tester) async {
      String typedText = '';
      await tester.pumpWidget(createWidget(onSearch: (val) => typedText = val));

      await tester.enterText(find.byType(TextField), 'hola');
      expect(typedText, 'hola');
    });

    testWidgets('Cambiar opción invoca callback', (tester) async {
      String? selectedVal;
      await tester
          .pumpWidget(createWidget(onFilter: (val) => selectedVal = val));

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Admin').last);
      await tester.pumpAndSettle();

      expect(selectedVal, 'Admin');
    });

    testWidgets('Botón limpiar vacía el campo y notifica', (tester) async {
      bool clearCalled = false;
      searchCtrl.text = 'texto previo';

      await tester.pumpWidget(createWidget(onClear: () {
        searchCtrl.clear();
        clearCalled = true;
      }));

      // The clear button only appears when text is not empty
      expect(find.byKey(const Key('clearSearchBtn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('clearSearchBtn')));
      await tester.pumpAndSettle();

      expect(clearCalled, true);
      expect(searchCtrl.text, '');
    });

    testWidgets('No produce overflow a 320 px', (tester) async {
      // By forcing 320 max width, it should use the Column layout instead of Row
      await tester.pumpWidget(createWidget(maxWidth: 320));
      expect(tester.takeException(),
          isNull); // Ensures no layout overflow assertion
    });

    testWidgets('Funciona en tema oscuro', (tester) async {
      await tester.pumpWidget(createWidget(theme: ThemeData.dark()));
      expect(find.byType(ModuleSearchFilterBar), findsOneWidget);
    });
  });
}
