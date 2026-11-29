import 'package:material_ui/material_ui.dart';

import '../../masterdata/data/master_data.dart';

String articleName(MasterData? data, int articleId) =>
    data?.article(articleId)?.name ?? '#$articleId';

/// Modifiers and note of an order line, or null if it has neither.
Widget? lineDetails(MasterData? data, List<int> modifierIds, String? note) {
  final parts = [
    for (final id in modifierIds) data?.modifierName(id) ?? '#$id',
    if (note != null && note.trim().isNotEmpty) note.trim(),
  ];
  return parts.isEmpty ? null : Text(parts.join(' · '));
}
