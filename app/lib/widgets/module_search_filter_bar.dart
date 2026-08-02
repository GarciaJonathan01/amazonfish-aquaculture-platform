import 'package:flutter/material.dart';

class ModuleSearchFilterBar extends StatelessWidget {
  final TextEditingController searchController;
  final String searchHint;
  final void Function(String) onSearchChanged;
  final void Function() onClearSearch;

  final String filterLabel;
  final String selectedFilter;
  final List<String> filterOptions;
  final void Function(String?) onFilterChanged;

  const ModuleSearchFilterBar({
    super.key,
    required this.searchController,
    required this.searchHint,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.filterLabel,
    required this.selectedFilter,
    required this.filterOptions,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;

        final searchField = TextField(
          key: const Key('searchField'),
          controller: searchController,
          onChanged: onSearchChanged,
          decoration: InputDecoration(
            hintText: searchHint,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: searchController.text.isNotEmpty
                ? IconButton(
                    key: const Key('clearSearchBtn'),
                    icon: const Icon(Icons.clear),
                    onPressed: onClearSearch,
                  )
                : null,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
        );

        final filterDropdown = DropdownButtonFormField<String>(
          key: const Key('filterDropdown'),
          isExpanded: true,
          value: selectedFilter,
          decoration: InputDecoration(
            labelText: filterLabel,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
          items: filterOptions.map((opt) {
            return DropdownMenuItem(
              value: opt,
              child: Text(opt),
            );
          }).toList(),
          onChanged: onFilterChanged,
        );

        if (isNarrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              searchField,
              const SizedBox(height: 12),
              filterDropdown,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 2, child: searchField),
            const SizedBox(width: 16),
            Expanded(flex: 1, child: filterDropdown),
          ],
        );
      },
    );
  }
}
