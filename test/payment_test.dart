import 'package:bonflow_app/features/masterdata/data/master_data.dart';
import 'package:bonflow_app/features/order/data/order_models.dart';
import 'package:bonflow_app/features/order/data/outbox.dart';
import 'package:bonflow_app/features/order/presentation/payment_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  test('amounts are parsed leniently and formatted with two decimals', () {
    expect(parseCents('20'), 2000);
    expect(parseCents('20.5'), 2050);
    expect(parseCents(' 20,50 '), 2050);
    expect(parseCents(''), isNull);
    expect(parseCents('abc'), isNull);
    expect(parseCents('-1'), isNull);
    expect(formatCents(1250), '12.50');
    expect(formatCents(5), '0.05');
  });

  test('suggested amounts are the next rounded bills above the total', () {
    expect(suggestedTendered(450), [500, 1000, 2000, 5000]);
    expect(suggestedTendered(2750), [3000, 4000, 5000, 10000]);
    // an exact multiple is not suggested, it is the "exact" chip
    expect(suggestedTendered(1000), [2000, 5000, 10000, 20000]);
  });

  test('the total is price times quantity of the lines', () {
    final data = MasterData.fromJson(masterDataJson);
    expect(
      draftTotalCents(data, const [
        NewLine(articleId: 100, quantity: 3),
        NewLine(articleId: 999, quantity: 5),
      ]),
      1350,
    );
  });

  test('the payment of a queued order survives the outbox', () {
    const order = PendingOrder(
      id: 'o-1',
      tableId: 10,
      lines: [NewLine(articleId: 100, quantity: 1)],
      payment: PaymentChoice(methodId: 1, tenderedCents: 2000),
    );
    final restored = PendingOrder.fromJson(order.toJson());
    expect(restored.payment?.methodId, 1);
    expect(restored.payment?.tenderedCents, 2000);
    expect(const PaymentChoice(methodId: 1, tenderedCents: 2050).toJson(), {
      'methodId': 1,
      'tendered': 20.5,
    });
    expect(const PaymentChoice(methodId: 2).toJson(), {'methodId': 2});
  });

  test('payment methods and the setting come from the master data', () {
    final data = MasterData.fromJson({
      ...masterDataJson,
      'paymentMethods': [
        {'id': 1, 'name': 'Bar', 'cash': true},
        {'id': 2, 'name': 'Twint', 'cash': false},
      ],
      'settings': {'paymentEnabled': true},
    });
    expect(data.paymentMethods.map((m) => m.name), ['Bar', 'Twint']);
    expect(data.paymentMethods.first.cash, isTrue);
    expect(data.settings.paymentEnabled, isTrue);
    expect(MasterData.fromJson(masterDataJson).settings.paymentEnabled, isFalse);
    expect(MasterData.fromJson(masterDataJson).paymentMethods, isEmpty);
  });
}
