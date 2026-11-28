import 'package:bonflow_app/core/storage/local_store.dart';
import 'package:bonflow_app/core/storage/token_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the browser token store keeps and forgets the session', () async {
    final store = LocalStoreTokenStore(MemoryLocalStore());
    expect(await store.read(), isNull);

    await store.write(
      const Session(
        accessToken: 'a',
        refreshToken: 'r',
        waiterId: 1,
        waiterName: 'Anna',
      ),
    );
    final session = await store.read();
    expect(session?.waiterName, 'Anna');
    expect(session?.accessToken, 'a');

    await store.clear();
    expect(await store.read(), isNull);
  });
}
