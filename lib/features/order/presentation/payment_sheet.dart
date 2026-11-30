import 'package:material_ui/material_ui.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../masterdata/data/master_data.dart';
import '../data/order_models.dart';

/// "12.50" for 1250 cents.
String formatCents(int cents) => (cents / 100).toStringAsFixed(2);

/// Parses what the waiter typed ("20", "20.5", "20,50") into cents; null if it is not an amount.
int? parseCents(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  if (value == null || value < 0) {
    return null;
  }
  return (value * 100).round();
}

/// Rounded amounts the guest is likely to hand over: the next bills above [totalCents].
List<int> suggestedTendered(int totalCents) {
  const bills = [500, 1000, 2000, 5000, 10000, 20000];
  final suggestions = <int>[];
  for (final bill in bills) {
    // the smallest multiple of the bill that covers the total, once per distinct amount
    final amount = ((totalCents + bill - 1) ~/ bill) * bill;
    if (amount > totalCents && !suggestions.contains(amount)) {
      suggestions.add(amount);
    }
  }
  suggestions.sort();
  return suggestions.take(4).toList();
}

/// Informational total of the lines in cents (price times quantity).
int draftTotalCents(MasterData data, List<NewLine> lines) {
  var sum = 0;
  for (final line in lines) {
    final price = data.article(line.articleId)?.price ?? 0;
    sum += (price * 100).round() * line.quantity;
  }
  return sum;
}

/// Settles the bill before sending when the server asks for it. Returns `(true, choice)` to go on
/// (choice is null if payment is switched off) and `(false, null)` if the waiter backed out.
Future<(bool, PaymentChoice?)> askPayment(
  BuildContext context,
  MasterData? data,
  List<NewLine> lines,
) async {
  if (data == null || !data.settings.paymentEnabled || data.paymentMethods.isEmpty) {
    return (true, null);
  }
  final choice = await showPaymentSheet(
    context,
    totalCents: draftTotalCents(data, lines),
    methods: data.paymentMethods,
  );
  return (choice != null, choice);
}

/// Asks how the [totalCents] are paid: cash with amount received and change, or any other method
/// confirmed after paying on the external device. Null if the waiter backs out.
Future<PaymentChoice?> showPaymentSheet(
  BuildContext context, {
  required int totalCents,
  required List<PaymentMethod> methods,
}) {
  return showModalBottomSheet<PaymentChoice>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _PaymentSheet(totalCents: totalCents, methods: methods),
  );
}

class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({required this.totalCents, required this.methods});

  final int totalCents;
  final List<PaymentMethod> methods;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  PaymentMethod? _method;
  final _received = TextEditingController();

  @override
  void initState() {
    super.initState();
    _received.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _received.dispose();
    super.dispose();
  }

  int? get _tendered => parseCents(_received.text);

  void _select(PaymentMethod method) => setState(() {
    _method = method;
    _received.clear();
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final method = _method;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.paymentTotal, style: theme.textTheme.titleMedium),
              Text(
                formatCents(widget.totalCents),
                key: const Key('payment-total'),
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              if (method == null) ..._methodButtons(l10n) else ..._details(l10n, method),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _methodButtons(AppLocalizations l10n) => [
    Text(l10n.paymentPayWith),
    const SizedBox(height: 8),
    for (final method in widget.methods)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: FilledButton.tonal(
          key: Key('payment-method-${method.id}'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: () => _select(method),
          child: Text(method.name, style: const TextStyle(fontSize: 18)),
        ),
      ),
  ];

  List<Widget> _details(AppLocalizations l10n, PaymentMethod method) {
    final theme = Theme.of(context);
    final back = TextButton.icon(
      key: const Key('payment-back'),
      onPressed: () => setState(() => _method = null),
      icon: const Icon(Icons.arrow_back),
      label: Text(l10n.paymentOtherMethod),
    );
    if (!method.cash) {
      return [
        Text(method.name, style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(l10n.paymentExternalHint),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const Key('payment-ok'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: () =>
              Navigator.of(context).pop(PaymentChoice(methodId: method.id)),
          icon: const Icon(Icons.check),
          label: Text(l10n.paymentDone),
        ),
        back,
      ];
    }
    final tendered = _tendered;
    final enough = tendered != null && tendered >= widget.totalCents;
    return [
      Text(method.name, style: theme.textTheme.titleLarge),
      const SizedBox(height: 8),
      TextField(
        key: const Key('payment-received'),
        controller: _received,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: l10n.paymentReceived,
          border: const OutlineInputBorder(),
        ),
        style: const TextStyle(fontSize: 22),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ActionChip(
            key: const Key('payment-exact'),
            label: Text(l10n.paymentExact),
            onPressed: () =>
                _received.text = formatCents(widget.totalCents),
          ),
          for (final amount in suggestedTendered(widget.totalCents))
            ActionChip(
              key: Key('payment-suggest-$amount'),
              label: Text(formatCents(amount)),
              onPressed: () => _received.text = formatCents(amount),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (tendered != null)
        Text(
          enough
              ? '${l10n.paymentChange}: ${formatCents(tendered - widget.totalCents)}'
              : '${l10n.paymentMissing}: ${formatCents(widget.totalCents - tendered)}',
          key: const Key('payment-change'),
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: enough ? Colors.green.shade700 : theme.colorScheme.error,
          ),
        ),
      const SizedBox(height: 12),
      FilledButton.icon(
        key: const Key('payment-ok'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        onPressed: enough
            ? () => Navigator.of(context).pop(
                PaymentChoice(methodId: method.id, tenderedCents: tendered),
              )
            : null,
        icon: const Icon(Icons.check),
        label: Text(l10n.paymentDone),
      ),
      back,
    ];
  }
}
