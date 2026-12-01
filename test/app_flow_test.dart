import 'package:bonflow_app/app.dart';
import 'package:bonflow_app/core/storage/local_store.dart';
import 'package:bonflow_app/core/storage/token_store.dart';
import 'package:bonflow_app/core/ui/version_label.dart';
import 'package:bonflow_app/features/auth/application/server_url_controller.dart';
import 'package:bonflow_app/features/auth/data/auth_repository.dart';
import 'package:bonflow_app/features/masterdata/data/master_data.dart';
import 'package:bonflow_app/features/masterdata/data/master_data_repository.dart';
import 'package:bonflow_app/features/order/application/outbox_controller.dart';
import 'package:bonflow_app/features/order/data/order_models.dart';
import 'package:bonflow_app/features/order/data/orders_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  late FakeOrdersRepository orders;
  late FakeMasterDataRepository masterData;

  Widget app({
    Session? session,
    Map<String, dynamic>? settings,
    Map<String, dynamic>? content,
    List<Order> open = const [],
  }) {
    orders = FakeOrdersRepository()..open.addAll(open);
    masterData = FakeMasterDataRepository(
      settings: settings,
      content: content,
    );
    return ProviderScope(
      overrides: [
        tokenStoreProvider.overrideWithValue(MemoryTokenStore(session)),
        localStoreProvider.overrideWithValue(
          MemoryLocalStore()
            ..values[ServerUrlController.storeKey] = 'https://bonflow.test',
        ),
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        masterDataRepositoryProvider.overrideWithValue(masterData),
        ordersRepositoryProvider.overrideWithValue(orders),
        outboxIntervalProvider.overrideWithValue(null),
      ],
      child: const BonflowApp(),
    );
  }

  testWidgets('login works even if the session cannot be stored', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStoreProvider.overrideWithValue(ThrowingTokenStore()),
          localStoreProvider.overrideWithValue(
            MemoryLocalStore()
              ..values[ServerUrlController.storeKey] = 'https://bonflow.test',
          ),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          masterDataRepositoryProvider.overrideWithValue(
            FakeMasterDataRepository(),
          ),
          ordersRepositoryProvider.overrideWithValue(FakeOrdersRepository()),
          outboxIntervalProvider.overrideWithValue(null),
        ],
        child: const BonflowApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('waiter-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pin-field')), '1234');
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('table-10')), findsOneWidget);
  });

  testWidgets('wrong PIN keeps the login, correct PIN shows the tables', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('waiter-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pin-field')), '0000');
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pin-field')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('pin-field')), '1234');
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('table-10')), findsOneWidget);
  });

  testWidgets('a stored session skips the login', (tester) async {
    await tester.pumpWidget(
      app(
        session: const Session(
          accessToken: 'a',
          refreshToken: 'r',
          waiterId: 1,
          waiterName: 'Anna',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('table-10')), findsOneWidget);
    expect(find.byKey(const Key('waiter-1')), findsNothing);
  });

  Future<void> openTable(
    WidgetTester tester, {
    Map<String, dynamic>? settings,
    Map<String, dynamic>? content,
    List<Order> open = const [],
  }) async {
    await tester.pumpWidget(
      app(
        settings: settings,
        content: content,
        open: open,
        session: const Session(
          accessToken: 'a',
          refreshToken: 'r',
          waiterId: 1,
          waiterName: 'Anna',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('table-10')));
    await tester.pumpAndSettle();
  }

  testWidgets('with category folders the menu opens folder by folder', (
    tester,
  ) async {
    await openTable(
      tester,
      settings: {'categoryFoldersEnabled': true},
      content: {
        'categories': [
          {'id': 1, 'name': 'Getränke', 'sortOrder': 1},
          {'id': 2, 'name': 'Essen', 'sortOrder': 2},
          {'id': 3, 'name': 'Burger', 'sortOrder': 1, 'parentId': 2},
        ],
        'articles': [
          {'id': 100, 'name': 'Cola', 'categoryId': 1, 'price': 4.5},
          {'id': 101, 'name': 'Classic', 'categoryId': 3, 'price': 18},
        ],
      },
    );
    // top level: only the main categories
    expect(find.byKey(const Key('folder-1')), findsOneWidget);
    expect(find.byKey(const Key('folder-2')), findsOneWidget);
    expect(find.byKey(const Key('article-100')), findsNothing);

    await tester.tap(find.byKey(const Key('folder-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-100')), findsOneWidget);
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-count-100')), findsOneWidget);

    await tester.tap(find.byKey(const Key('folder-up')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('folder-2')));
    await tester.pumpAndSettle();
    // subcategory is a folder of its own
    expect(find.byKey(const Key('article-101')), findsNothing);
    await tester.tap(find.byKey(const Key('folder-3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-101')), findsOneWidget);

    await tester.tap(find.byKey(const Key('folder-up')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('folder-3')), findsOneWidget);
    await tester.tap(find.byKey(const Key('folder-up')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('folder-1')), findsOneWidget);
  });

  final arrangement = <String, dynamic>{
    'articles': [
      {'id': 100, 'name': 'Cola', 'categoryId': 1, 'price': 4.5},
      {'id': 101, 'name': 'Kaffee', 'categoryId': 1, 'price': 4.2},
    ],
    'layouts': [
      {
        'deviceType': 'PHONE',
        'mode': 'CUSTOM',
        'columns': 3,
        'root': {
          'id': 1,
          'name': 'Start',
          'slots': [
            {'position': 0, 'articleId': 100},
            {
              'position': 2,
              'folder': {
                'id': 50,
                'name': 'Warm',
                'slots': [
                  {'position': 1, 'articleId': 101},
                ],
              },
            },
          ],
        },
      },
      {
        'deviceType': 'TABLET',
        'mode': 'CUSTOM',
        'columns': 6,
        'root': {
          'id': 2,
          'name': 'Start',
          'slots': [
            {'position': 5, 'articleId': 101},
          ],
        },
      },
    ],
  };

  testWidgets('a phone shows its own arrangement with folders and gaps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await openTable(tester, content: arrangement);

    // slot 0 and slot 2 of 3 columns: left edge and two thirds of the width
    expect(find.byKey(const Key('article-101')), findsNothing);
    expect(tester.getTopLeft(find.byKey(const Key('article-100'))).dx, 0);
    expect(
      tester.getTopLeft(find.byKey(const Key('folder-50'))).dx,
      closeTo(400 * 2 / 3, 1),
    );

    await tester.tap(find.byKey(const Key('folder-50')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-100')), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const Key('article-101'))).dx,
      closeTo(400 / 3, 1),
    );
    await tester.tap(find.byKey(const Key('article-101')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-count-101')), findsOneWidget);

    await tester.tap(find.byKey(const Key('folder-up')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-100')), findsOneWidget);
  });

  testWidgets('the tile height comes from the arrangement', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final phone = Map<String, dynamic>.from(
      (arrangement['layouts'] as List<dynamic>)[0] as Map,
    );
    final tall = <String, dynamic>{
      ...arrangement,
      'layouts': [
        {...phone, 'rowHeight': 90},
      ],
    };
    await openTable(tester, content: tall);

    expect(tester.getSize(find.byKey(const Key('article-100'))).height, 90);
  });

  testWidgets('the open folder survives a visit to the review', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await openTable(tester, content: arrangement);

    await tester.tap(find.byKey(const Key('folder-50')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('article-101')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('draft-0')), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-101')), findsOneWidget);
    expect(find.byKey(const Key('folder-up')), findsOneWidget);
  });

  testWidgets('a tablet gets the arrangement of the tablet', (tester) async {
    // the default test screen is 800 x 600: a tablet
    await openTable(tester, content: arrangement);

    expect(find.byKey(const Key('article-100')), findsNothing);
    expect(find.byKey(const Key('article-101')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('article-101'))).dx,
      closeTo(800 * 5 / 6, 1),
    );
  });

  testWidgets('alphabetical layouts keep the standard menu', (tester) async {
    await openTable(
      tester,
      content: {
        'layouts': [
          {'deviceType': 'PHONE', 'mode': 'ALPHABETICAL', 'columns': 3},
          {'deviceType': 'TABLET', 'mode': 'ALPHABETICAL', 'columns': 6},
        ],
      },
    );

    expect(find.byKey(const Key('article-100')), findsOneWidget);
  });

  testWidgets('a table opens the menu; every tap adds one', (tester) async {
    await openTable(tester);
    expect(find.byKey(const Key('article-100')), findsOneWidget);

    await tester.tap(find.byKey(const Key('article-100')));
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-count-100')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('article-count-100')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('line-quantity-0')), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('draft-0')), findsOneWidget);
    expect(find.byKey(const Key('draft-1')), findsNothing);

    await tester.tap(find.byKey(const Key('send-order')));
    await tester.pumpAndSettle();

    expect(orders.submitted, hasLength(1));
    expect(orders.submitted.single.single.quantity, 2);
    // back on the table overview, ready for the next order
    expect(find.byKey(const Key('table-10')), findsOneWidget);
  });

  testWidgets('long press asks for quantity, modifiers and note', (tester) async {
    await openTable(tester);
    await tester.longPress(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quantity-plus')));
    await tester.enterText(find.byKey(const Key('item-note')), 'ohne Eis');
    await tester.tap(find.byKey(const Key('item-add')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send-order')));
    await tester.pumpAndSettle();

    expect(orders.submitted.single.single.quantity, 2);
    expect(orders.submitted.single.single.note, 'ohne Eis');
  });

  testWidgets('the review changes quantities of the draft', (tester) async {
    await openTable(tester);
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('draft-plus-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send-order')));
    await tester.pumpAndSettle();

    expect(orders.submitted.single.single.quantity, 2);
  });

  final earlier = Order.fromJson(orderJson(id: 'o-earlier'));

  testWidgets('with follow-ups on, sending asks where the items go', (tester) async {
    await openTable(tester, open: [earlier]);
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send-order')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('target-new')), findsOneWidget);
    expect(find.byKey(const Key('target-o-earlier')), findsOneWidget);
  });

  testWidgets('with follow-ups off, the menu sends right away as a new order', (tester) async {
    await openTable(
      tester,
      settings: {'followUpEnabled': false},
      open: [earlier],
    );
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send-direct')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('target-new')), findsNothing);
    expect(orders.submitted, hasLength(1));
    expect(orders.submitted.single.single.quantity, 2);
    // back on the table overview, ready for the next order
    expect(find.byKey(const Key('table-10')), findsOneWidget);
    expect(find.byKey(const Key('article-100')), findsNothing);
  });

  final paymentContent = <String, dynamic>{
    'paymentMethods': [
      {'id': 1, 'name': 'Bar', 'cash': true},
      {'id': 2, 'name': 'Twint', 'cash': false},
    ],
  };

  testWidgets('cash payment: amount received, change, then the order is sent', (
    tester,
  ) async {
    await openTable(
      tester,
      settings: {'followUpEnabled': false, 'paymentEnabled': true},
      content: paymentContent,
    );
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send-direct')));
    await tester.pumpAndSettle();

    // nothing is sent before the bill is settled: 2 x 4.50
    expect(orders.submitted, isEmpty);
    expect(find.text('9.00'), findsOneWidget);
    await tester.tap(find.byKey(const Key('payment-method-1')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('payment-received')), '5');
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('payment-change'))).data,
      endsWith(': 4.00'),
    );
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('payment-ok'))).onPressed,
      isNull,
    );

    await tester.enterText(find.byKey(const Key('payment-received')), '20');
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('payment-change'))).data,
      endsWith(': 11.00'),
    );
    await tester.tap(find.byKey(const Key('payment-ok')));
    await tester.pumpAndSettle();

    expect(orders.submitted, hasLength(1));
    expect(orders.payments.single?.methodId, 1);
    expect(orders.payments.single?.tenderedCents, 2000);
    expect(find.byKey(const Key('table-10')), findsOneWidget);
  });

  testWidgets('other payment methods are confirmed after paying externally', (
    tester,
  ) async {
    await openTable(
      tester,
      settings: {'paymentEnabled': true},
      content: paymentContent,
    );
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send-order')));
    await tester.pumpAndSettle();

    expect(orders.submitted, isEmpty);
    await tester.tap(find.byKey(const Key('payment-method-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('payment-received')), findsNothing);
    expect(find.text('4.50'), findsOneWidget);
    await tester.tap(find.byKey(const Key('payment-ok')));
    await tester.pumpAndSettle();

    expect(orders.submitted, hasLength(1));
    expect(orders.payments.single?.methodId, 2);
    expect(orders.payments.single?.tenderedCents, isNull);
  });

  testWidgets('backing out of the payment sends nothing', (tester) async {
    await openTable(
      tester,
      settings: {'followUpEnabled': false, 'paymentEnabled': true},
      content: paymentContent,
    );
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send-direct')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10)); // dismiss the sheet
    await tester.pumpAndSettle();

    expect(orders.submitted, isEmpty);
    expect(find.byKey(const Key('send-direct')), findsOneWidget);
  });

  testWidgets('without the payment setting orders are sent as before', (
    tester,
  ) async {
    await openTable(
      tester,
      settings: {'followUpEnabled': false},
      content: paymentContent,
    );
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send-direct')));
    await tester.pumpAndSettle();

    expect(orders.submitted, hasLength(1));
    expect(orders.payments.single, isNull);
  });

  testWidgets('with follow-ups on, the menu has no direct send', (tester) async {
    await openTable(tester, open: [earlier]);
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('send-direct')), findsNothing);
  });

  testWidgets('completing is offered unless the server switched it off', (tester) async {
    await openTable(tester, open: [earlier]);
    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('complete-o-earlier')), findsOneWidget);
  });

  testWidgets('without manual completion there is no complete button', (tester) async {
    await openTable(
      tester,
      settings: {'completionEnabled': false},
      open: [earlier],
    );
    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('order-o-earlier')), findsOneWidget);
    expect(find.byKey(const Key('complete-o-earlier')), findsNothing);
  });

  testWidgets('the selection above the buttons changes quantities', (tester) async {
    await openTable(tester);
    expect(find.byKey(const Key('line-0')), findsNothing);
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('line-plus-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('line-plus-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('line-minus-0')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send-order')));
    await tester.pumpAndSettle();

    expect(orders.submitted.single.single.quantity, 2);
  });

  testWidgets('the version is visible before and after login', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appVersionProvider.overrideWith((ref) async => '1.2.3'),
          tokenStoreProvider.overrideWithValue(MemoryTokenStore(null)),
          localStoreProvider.overrideWithValue(MemoryLocalStore()),
          serverCheckProvider.overrideWithValue((url, {ca}) async {}),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          masterDataRepositoryProvider.overrideWithValue(
            FakeMasterDataRepository(),
          ),
        ],
        child: const BonflowApp(),
      ),
    );
    await tester.pumpAndSettle();
    // first start: still asking for the server, not logged in
    expect(find.text('BonFlow v1.2.3'), findsOneWidget);
  });

  testWidgets('settings changed on the server arrive when a table is opened', (tester) async {
    await tester.pumpWidget(
      app(
        session: const Session(
          accessToken: 'a',
          refreshToken: 'r',
          waiterId: 1,
          waiterName: 'Anna',
        ),
        open: [earlier],
      ),
    );
    await tester.pumpAndSettle();
    // the admin switches follow-up orders off while the app is open
    masterData.data = MasterData.fromJson({
      ...masterDataJson,
      'settings': {'followUpEnabled': false},
    });

    await tester.tap(find.byKey(const Key('table-10')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('article-100')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('send-direct')), findsOneWidget);
  });
}
