import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/util/uuid.dart';
import '../data/order_models.dart';

/// Items picked on the menu of one table that were not sent yet.
class DraftState {
  const DraftState({this.tableId, this.lines = const [], required this.id});

  final int? tableId;
  final List<NewLine> lines;

  /// Id of the order this draft becomes. Sending again with the same id cannot create the order
  /// twice; it changes whenever the draft changes.
  final String id;

  int get itemCount => lines.fold(0, (sum, line) => sum + line.quantity);

  int quantityOf(int articleId) => lines
      .where((line) => line.articleId == articleId)
      .fold(0, (sum, line) => sum + line.quantity);
}

bool _sameLine(NewLine a, NewLine b) {
  final modifiersA = [...a.modifierIds]..sort();
  final modifiersB = [...b.modifierIds]..sort();
  return a.articleId == b.articleId &&
      a.course == b.course &&
      (a.note ?? '').trim() == (b.note ?? '').trim() &&
      modifiersA.length == modifiersB.length &&
      [for (var i = 0; i < modifiersA.length; i++) modifiersA[i] == modifiersB[i]]
          .every((same) => same);
}

/// The draft of the table being served. A draft of another table is dropped by [open].
class DraftController extends Notifier<DraftState> {
  static const maxQuantity = 99;

  @override
  DraftState build() => DraftState(id: newUuid());

  void open(int tableId) {
    if (state.tableId != tableId) {
      state = DraftState(tableId: tableId, id: newUuid());
    }
  }

  /// One more of [articleId] without modifiers, note or course (a tap on the menu).
  void addOne(int articleId) => add(NewLine(articleId: articleId, quantity: 1));

  /// Adds [line]; it is merged into an identical line if there is one.
  void add(NewLine line) {
    final lines = [...state.lines];
    final index = lines.indexWhere((l) => _sameLine(l, line));
    if (index >= 0) {
      final existing = lines[index];
      lines[index] = _copy(
        existing,
        (existing.quantity + line.quantity).clamp(1, maxQuantity),
      );
    } else {
      lines.add(line);
    }
    _set(lines);
  }

  /// Changes the quantity of the line at [index]; below one the line is removed.
  void change(int index, int delta) {
    final lines = [...state.lines];
    final quantity = lines[index].quantity + delta;
    if (quantity < 1) {
      lines.removeAt(index);
    } else {
      lines[index] = _copy(lines[index], quantity.clamp(1, maxQuantity));
    }
    _set(lines);
  }

  void remove(int index) => _set([...state.lines]..removeAt(index));

  void clear() => _set(const []);

  void _set(List<NewLine> lines) {
    state = DraftState(tableId: state.tableId, lines: lines, id: newUuid());
  }

  static NewLine _copy(NewLine line, int quantity) => NewLine(
    articleId: line.articleId,
    quantity: quantity,
    note: line.note,
    course: line.course,
    modifierIds: line.modifierIds,
  );
}

final draftControllerProvider = NotifierProvider<DraftController, DraftState>(
  DraftController.new,
);
