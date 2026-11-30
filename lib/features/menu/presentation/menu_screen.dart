import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_error.dart';
import '../../../core/ui/button_grid.dart';
import '../../../core/ui/error_text.dart';
import '../../../core/ui/hex_color.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../masterdata/application/master_data_controller.dart';
import '../../masterdata/data/master_data.dart';
import '../../order/application/draft_controller.dart';
import '../../order/application/outbox_controller.dart';
import '../../order/data/order_models.dart';
import '../../order/presentation/line_text.dart';
import '../../order/presentation/payment_sheet.dart';

/// The menu of one table, the first screen after picking the table. A tap puts one more of the
/// article into the draft; a long press opens a sheet for quantity, modifiers, course and note.
/// The bar at the bottom leads to the review (draft and open orders).
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({required this.tableId, super.key});

  final String tableId;

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  late final int _tableId = int.parse(widget.tableId);
  bool _sending = false;

  /// The opened folder when categories are shown as folders; null = top level.
  int? _folderId;

  /// Ids of the folders opened one after another in a custom arrangement.
  final List<int> _layoutStack = [];

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(draftControllerProvider.notifier).open(_tableId);
      // settings (follow-up orders, courses, ...) may have been changed since the app started
      ref.read(masterDataControllerProvider.notifier).refresh();
    });
  }

  Future<void> _customize(Article article, MasterData data) async {
    final line = await showModalBottomSheet<NewLine>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ItemSheet(article: article, data: data),
    );
    if (line != null && mounted) {
      ref.read(draftControllerProvider.notifier).add(line);
    }
  }

  /// Sends the draft as a new order (used when follow-up orders are switched off).
  Future<void> _send() async {
    final draft = ref.read(draftControllerProvider);
    if (_sending || draft.lines.isEmpty) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final (proceed, payment) = await askPayment(
      context,
      ref.read(masterDataControllerProvider).data,
      draft.lines,
    );
    if (!proceed || !mounted) {
      return;
    }
    setState(() => _sending = true);
    try {
      final sent = await ref
          .read(outboxControllerProvider.notifier)
          .submit(
            id: draft.id,
            tableId: _tableId,
            lines: draft.lines,
            payment: payment,
          );
      if (mounted) {
        ref.read(draftControllerProvider.notifier).clear();
        messenger.showSnackBar(
          SnackBar(content: Text(sent ? l10n.orderSent : l10n.outboxQueued)),
        );
        // back to the overview, ready for the next table
        context.go('/tables');
      }
    } on ApiError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(l10n, e))));
    }
    if (mounted) {
      setState(() => _sending = false);
    }
  }

  Widget _articleButton(
    Article article,
    Color? fallbackColor,
    MasterData data,
    DraftState draft,
    AppLocalizations l10n,
  ) => _ArticleButton(
    article: article,
    color: parseHexColor(article.color) ?? fallbackColor,
    quantity: draft.quantityOf(article.id),
    soldOutText: l10n.menuSoldOut,
    onTap: () => ref.read(draftControllerProvider.notifier).addOne(article.id),
    onLongPress: () => _customize(article, data),
  );

  /// The custom arrangement made in the admin: a fixed grid per folder with empty places.
  Widget _layoutBody(
    MenuLayout layout,
    MasterData data,
    DraftState draft,
    AppLocalizations l10n,
  ) {
    // follow the opened folders from the root; a folder that vanished leads back to the root
    final trail = <MenuFolder>[layout.root!];
    for (final id in _layoutStack) {
      final next = trail.last.slots
          .map((s) => s.folder)
          .where((f) => f != null && f.id == id)
          .firstOrNull;
      if (next == null) {
        break;
      }
      trail.add(next);
    }
    final folder = trail.last;
    final slotAt = {for (final s in folder.slots) s.position: s};
    final last = slotAt.keys.fold<int>(-1, (a, b) => a > b ? a : b);
    final rows = last < 0 ? 0 : last ~/ layout.columns + 1;
    Widget cell(int position) {
      final slot = slotAt[position];
      if (slot?.folder case final sub?) {
        return ColoredButton(
          key: Key('folder-${sub.id}'),
          color: parseHexColor(sub.color),
          onPressed: () => setState(() => _layoutStack.add(sub.id)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.folder_outlined),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  sub.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }
      final article = slot?.articleId == null
          ? null
          : data.article(slot!.articleId!);
      if (article == null) {
        return const SizedBox.shrink();
      }
      return _articleButton(
        article,
        parseHexColor(folder.color),
        data,
        draft,
        l10n,
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (trail.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
            child: Row(
              children: [
                TextButton.icon(
                  key: const Key('folder-up'),
                  onPressed: () => setState(_layoutStack.removeLast),
                  icon: const Icon(Icons.arrow_back),
                  label: Text(trail[trail.length - 2].name),
                ),
                Expanded(
                  child: Text(
                    folder.name,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        ButtonGrid(
          minItemWidth: 0,
          columns: layout.columns,
          itemHeight: layout.rowHeight,
          children: [for (var i = 0; i < rows * layout.columns; i++) cell(i)],
        ),
      ],
    );
  }

  /// Categories as folders: the top level shows the main categories, a tap opens one with its
  /// subcategories and articles.
  Widget _folderBody(MasterData data, DraftState draft, AppLocalizations l10n) {
    final current = data.categories
        .where((c) => c.id == _folderId)
        .firstOrNull;
    final folders = [
      for (final c in data.childrenOf(current?.id))
        if (data.hasArticlesIn(c.id)) c,
    ];
    final articles = current == null ? <Article>[] : data.articlesOf(current.id);
    final parent = data.categories
        .where((c) => c.id == current?.parentId)
        .firstOrNull;
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (current != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
            child: Row(
              children: [
                TextButton.icon(
                  key: const Key('folder-up'),
                  onPressed: () => setState(() => _folderId = parent?.id),
                  icon: const Icon(Icons.arrow_back),
                  label: Text(parent?.name ?? l10n.menuFolderAll),
                ),
                Expanded(
                  child: Text(
                    current.name,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        if (folders.isNotEmpty)
          ButtonGrid(
            minItemWidth: 108,
            itemHeight: 60,
            children: [
              for (final c in folders)
                ColoredButton(
                  key: Key('folder-${c.id}'),
                  color: parseHexColor(c.color),
                  onPressed: () => setState(() => _folderId = c.id),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.folder_outlined),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          c.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        if (articles.isNotEmpty)
          ButtonGrid(
            minItemWidth: 108,
            itemHeight: 60,
            children: [
              for (final a in articles)
                _articleButton(
                  a,
                  parseHexColor(current!.color),
                  data,
                  draft,
                  l10n,
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final data = ref.watch(masterDataControllerProvider).data;
    final draftState = ref.watch(draftControllerProvider);
    final draft = draftState.tableId == _tableId
        ? draftState
        : const DraftState(id: '');
    final label = data?.table(_tableId)?.label ?? widget.tableId;

    Widget body;
    if (data == null || data.articles.isEmpty) {
      body = Center(child: Text(l10n.menuEmpty));
    } else if (data.customLayoutFor(
          MediaQuery.sizeOf(context).shortestSide >= 600 ? 'TABLET' : 'PHONE',
        )
        case final layout?) {
      body = _layoutBody(layout, data, draft, l10n);
    } else if (data.settings.categoryFoldersEnabled) {
      body = _folderBody(data, draft, l10n);
    } else {
      final categories = [...data.categories]
        ..sort((a, b) {
          final bySort = a.sortOrder.compareTo(b.sortOrder);
          return bySort != 0 ? bySort : a.name.compareTo(b.name);
        });
      body = ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              l10n.menuHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final category in categories)
            if (data.articlesOf(category.id).isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    if (parseHexColor(category.color) case final color?)
                      Container(
                        width: 14,
                        height: 14,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                    Text(
                      category.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              ButtonGrid(
                minItemWidth: 108,
                itemHeight: 60,
                children: [
                  for (final article in data.articlesOf(category.id))
                    _articleButton(
                      article,
                      parseHexColor(category.color),
                      data,
                      draft,
                      l10n,
                    ),
                ],
              ),
            ],
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.orderForTable(label))),
      // Selection on top (white), the article buttons below, within reach of the thumb.
      body: Column(
        children: [
          Expanded(
            flex: 2,
            child: _DraftPanel(
              lines: draft.lines,
              data: data,
              onChange: (index, delta) => ref
                  .read(draftControllerProvider.notifier)
                  .change(index, delta),
              reviewLabel: draft.itemCount == 0
                  ? l10n.orderOpenOrders
                  : l10n.menuReview(draft.itemCount),
              onReview: () => context.push('/tables/$_tableId/order/review'),
              // without follow-up orders every submission is a new order: send right here
              onSend:
                  data?.settings.followUpEnabled == false &&
                      draft.lines.isNotEmpty
                  ? (_sending ? null : _send)
                  : null,
              sendLabel: l10n.orderSend,
              openOrdersLabel: l10n.orderOpenOrders,
              canSend:
                  data?.settings.followUpEnabled == false &&
                  draft.lines.isNotEmpty,
            ),
          ),
          const Divider(height: 1),
          Expanded(flex: 3, child: body),
        ],
      ),
    );
  }
}

/// The articles picked so far with quantity buttons, and the way on to the review.
class _DraftPanel extends StatelessWidget {
  const _DraftPanel({
    required this.lines,
    required this.data,
    required this.onChange,
    required this.reviewLabel,
    required this.onReview,
    required this.onSend,
    required this.sendLabel,
    required this.openOrdersLabel,
    required this.canSend,
  });

  final List<NewLine> lines;
  final MasterData? data;
  final void Function(int index, int delta) onChange;
  final String reviewLabel;
  final VoidCallback onReview;

  /// Direct send; null while sending. Shown instead of the review button if [canSend].
  final VoidCallback? onSend;
  final String sendLabel;
  final String openOrdersLabel;
  final bool canSend;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const ink = Color(0xFF1B1B1F);
    return ColoredBox(
      color: Colors.white,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: ink),
        child: IconTheme(
          data: const IconThemeData(color: ink),
          child: Column(
            children: [
              Expanded(
                child: lines.isEmpty
                    ? Center(
                        child: Text(
                          l10n.menuDraftEmpty,
                          style: const TextStyle(color: Colors.black54),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: lines.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final line = lines[i];
                          return Padding(
                            key: Key('line-$i'),
                            padding: EdgeInsets.zero,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        articleName(data, line.articleId),
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      ?lineDetails(
                                        data,
                                        line.modifierIds,
                                        line.note,
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  key: Key('line-minus-$i'),
                                  visualDensity: VisualDensity.compact,
                                  tooltip: l10n.orderRemoveLine,
                                  icon: Icon(
                                    line.quantity > 1
                                        ? Icons.remove_circle_outline
                                        : Icons.delete_outline,
                                  ),
                                  onPressed: () => onChange(i, -1),
                                ),
                                SizedBox(
                                  width: 28,
                                  child: Text(
                                    '${line.quantity}',
                                    key: Key('line-quantity-$i'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  key: Key('line-plus-$i'),
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => onChange(i, 1),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                child: canSend
                    ? Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('open-review'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                              ),
                              onPressed: onReview,
                              icon: const Icon(Icons.receipt_long),
                              label: Text(
                                openOrdersLabel,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              key: const Key('send-direct'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                              ),
                              onPressed: onSend,
                              icon: const Icon(Icons.send),
                              label: Text(sendLabel),
                            ),
                          ),
                        ],
                      )
                    : FilledButton.icon(
                        key: const Key('open-review'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                        ),
                        onPressed: onReview,
                        icon: const Icon(Icons.receipt_long),
                        label: Text(reviewLabel),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArticleButton extends StatelessWidget {
  const _ArticleButton({
    required this.article,
    required this.color,
    required this.quantity,
    required this.soldOutText,
    required this.onTap,
    required this.onLongPress,
  });

  final Article article;
  final Color? color;
  final int quantity;
  final String soldOutText;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
        children: [
          Positioned.fill(
            child: ColoredButton(
              key: Key('article-${article.id}'),
              color: article.soldOut ? null : color,
              onPressed: article.soldOut ? null : onTap,
              onLongPress: article.soldOut ? null : onLongPress,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    article.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
                  ),
                  Text(
                    article.soldOut
                        ? soldOutText
                        : article.price.toStringAsFixed(2),
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          if (quantity > 0)
            Positioned(
              top: 0,
              right: 0,
              child: IgnorePointer(
                child: Container(
                  key: Key('article-count-${article.id}'),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.error,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '$quantity',
                    style: TextStyle(
                      color: theme.colorScheme.onError,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
        ],
    );
  }
}

class _ItemSheet extends StatefulWidget {
  const _ItemSheet({required this.article, required this.data});

  final Article article;
  final MasterData data;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  static const _courses = [1, 2, 3];

  final _note = TextEditingController();
  final Set<int> _modifiers = {};
  int _quantity = 1;
  int? _course;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _toggle(ModifierGroup group, Modifier modifier, bool selected) {
    setState(() {
      if (!group.multiSelect) {
        _modifiers.removeAll(group.modifiers.map((m) => m.id));
      }
      if (selected) {
        _modifiers.add(modifier.id);
      } else {
        _modifiers.remove(modifier.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final groups = [
      for (final id in widget.article.modifierGroupIds)
        if (widget.data.modifierGroup(id) != null)
          widget.data.modifierGroup(id)!,
    ];
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.article.name,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(l10n.menuQuantity),
                const Spacer(),
                IconButton.outlined(
                  key: const Key('quantity-minus'),
                  icon: const Icon(Icons.remove),
                  onPressed: _quantity > 1
                      ? () => setState(() => _quantity--)
                      : null,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    '$_quantity',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton.outlined(
                  key: const Key('quantity-plus'),
                  icon: const Icon(Icons.add),
                  onPressed: _quantity < 99
                      ? () => setState(() => _quantity++)
                      : null,
                ),
              ],
            ),
            for (final group in groups) ...[
              const SizedBox(height: 12),
              Text(group.name, style: Theme.of(context).textTheme.titleSmall),
              Wrap(
                spacing: 8,
                children: [
                  for (final modifier in group.modifiers)
                    FilterChip(
                      key: Key('modifier-${modifier.id}'),
                      label: Text(modifier.name),
                      selected: _modifiers.contains(modifier.id),
                      onSelected: (selected) =>
                          _toggle(group, modifier, selected),
                    ),
                ],
              ),
            ],
            if (widget.data.settings.coursesEnabled) ...[
              const SizedBox(height: 12),
              Text(l10n.menuCourse, style: Theme.of(context).textTheme.titleSmall),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(l10n.menuNoCourse),
                    selected: _course == null,
                    onSelected: (_) => setState(() => _course = null),
                  ),
                  for (final course in _courses)
                    ChoiceChip(
                      label: Text(l10n.menuCourseN(course)),
                      selected: _course == course,
                      onSelected: (_) => setState(() => _course = course),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const Key('item-note'),
              controller: _note,
              maxLength: 500,
              decoration: InputDecoration(labelText: l10n.menuNote),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('item-add'),
                onPressed: () => Navigator.of(context).pop(
                  NewLine(
                    articleId: widget.article.id,
                    quantity: _quantity,
                    note: _note.text,
                    course: _course,
                    modifierIds: _modifiers.toList()..sort(),
                  ),
                ),
                child: Text(l10n.menuAdd),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
