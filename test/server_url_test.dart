import 'package:bonflow_app/app.dart';
import 'package:bonflow_app/core/network/api_error.dart';
import 'package:bonflow_app/core/storage/local_store.dart';
import 'package:bonflow_app/core/storage/token_store.dart';
import 'package:bonflow_app/features/auth/application/server_url_controller.dart';
import 'package:bonflow_app/features/auth/data/auth_repository.dart';
import 'package:bonflow_app/features/auth/data/server_discovery.dart';
import 'package:bonflow_app/features/auth/presentation/qr_scan_screen.dart';
import 'package:bonflow_app/features/masterdata/data/master_data_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  group('normalizeServerUrl', () {
    test('adds https, removes trailing slash and a pasted api path', () {
      expect(normalizeServerUrl('bonflow.example.ch'), 'https://bonflow.example.ch');
      expect(normalizeServerUrl(' https://bonflow.example.ch/ '), 'https://bonflow.example.ch');
      expect(
        normalizeServerUrl('https://bonflow.example.ch/api/v1/'),
        'https://bonflow.example.ch',
      );
    });

    test('keeps explicit http, ports and sub paths', () {
      expect(normalizeServerUrl('http://192.168.1.5:8080'), 'http://192.168.1.5:8080');
      expect(normalizeServerUrl('https://example.ch/bonflow'), 'https://example.ch/bonflow');
    });

    test('rejects empty and non-http input', () {
      expect(normalizeServerUrl('  '), isNull);
      expect(normalizeServerUrl('ftp://example.ch'), isNull);
    });
  });

  group('sameOriginServerUrl', () {
    test('uses the origin when served at /app/', () {
      expect(
        sameOriginServerUrl(Uri.parse('https://bonflow.example.ch/app/#/tables')),
        'https://bonflow.example.ch',
      );
      expect(
        sameOriginServerUrl(Uri.parse('http://192.168.1.5:8080/app')),
        'http://192.168.1.5:8080',
      );
    });

    test('is null elsewhere, e.g. flutter run -d chrome', () {
      expect(sameOriginServerUrl(Uri.parse('http://localhost:51234/')), isNull);
      expect(sameOriginServerUrl(Uri.parse('https://example.ch/application/')), isNull);
    });
  });

  group('ServerUrlController', () {
    late MemoryLocalStore store;
    late List<String> checked;
    late List<String?> checkedCa;
    Object? failure;

    ProviderContainer container() {
      final c = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          serverCheckProvider.overrideWithValue((url, {ca}) async {
            checked.add(url);
            checkedCa.add(ca);
            if (failure != null) {
              throw failure!;
            }
          }),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    setUp(() {
      store = MemoryLocalStore();
      checked = [];
      checkedCa = [];
      failure = null;
    });

    test('stores a reachable server and restores it later', () async {
      final first = container();
      await first.read(serverUrlControllerProvider.notifier).connect('bonflow.example.ch');
      expect(first.read(serverUrlControllerProvider).url, 'https://bonflow.example.ch');
      expect(checked, ['https://bonflow.example.ch']);

      final second = container();
      second.read(serverUrlControllerProvider);
      await Future<void>.delayed(Duration.zero);
      expect(second.read(serverUrlControllerProvider).restoring, isFalse);
      expect(second.read(serverUrlControllerProvider).url, 'https://bonflow.example.ch');
    });

    test('keeps the certificate authority of a server for this very address', () async {
      final first = container();
      final controller = first.read(serverUrlControllerProvider.notifier);
      await controller.connect('https://bonflow.lan', ca: 'PEM-1');
      expect(checkedCa, ['PEM-1']);
      expect(first.read(serverUrlControllerProvider).ca, 'PEM-1');
      expect(store.values[ServerUrlController.caStoreKey], 'PEM-1');

      // typing the same address again must not lose it
      await controller.connect('bonflow.lan');
      expect(checkedCa, ['PEM-1', 'PEM-1']);
      expect(first.read(serverUrlControllerProvider).ca, 'PEM-1');

      // it is restored together with the address
      final second = container();
      second.read(serverUrlControllerProvider);
      await Future<void>.delayed(Duration.zero);
      expect(second.read(serverUrlControllerProvider).ca, 'PEM-1');

      // another server does not inherit it
      await second.read(serverUrlControllerProvider.notifier).connect('https://other.example.ch');
      expect(checkedCa.last, isNull);
      expect(second.read(serverUrlControllerProvider).ca, isNull);
      expect(store.values.containsKey(ServerUrlController.caStoreKey), isFalse);
    });

    test('does not store an unreachable server', () async {
      failure = const ApiError(kind: ApiErrorKind.offline);
      final c = container();
      await expectLater(
        c.read(serverUrlControllerProvider.notifier).connect('bonflow.example.ch'),
        throwsA(isA<ApiError>()),
      );
      expect(store.values[ServerUrlController.storeKey], isNull);
    });

    test('rejects garbage without asking the network', () async {
      final c = container();
      await expectLater(
        c.read(serverUrlControllerProvider.notifier).connect('ftp://x'),
        throwsA(isA<InvalidServerUrlException>()),
      );
      expect(checked, isEmpty);
    });

    test('the web app takes its own origin only if a server answers there', () async {
      final web = Uri.parse('https://bonflow.example.ch/app/');
      ProviderContainer withWeb() {
        final c = ProviderContainer(
          overrides: [
            localStoreProvider.overrideWithValue(store),
            webBaseUriProvider.overrideWithValue(web),
            serverCheckProvider.overrideWithValue((url, {ca}) async {
              checked.add(url);
              if (failure != null) {
                throw failure!;
              }
            }),
          ],
        );
        addTearDown(c.dispose);
        return c;
      }

      final ok = withWeb();
      ok.read(serverUrlControllerProvider);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(ok.read(serverUrlControllerProvider).url, 'https://bonflow.example.ch');

      failure = const ApiError(kind: ApiErrorKind.offline);
      final other = withWeb();
      other.read(serverUrlControllerProvider);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(other.read(serverUrlControllerProvider).restoring, isFalse);
      expect(other.read(serverUrlControllerProvider).url, isNull);
    });

    test('switching servers clears the cached master data', () async {
      store.values[ServerUrlController.storeKey] = 'https://old.example.ch';
      store.values['bonflow.masterdata'] = '{}';
      store.values['bonflow.masterdata.etag'] = '"1"';
      final c = container();
      c.read(serverUrlControllerProvider);
      await Future<void>.delayed(Duration.zero);

      await c.read(serverUrlControllerProvider.notifier).connect('https://new.example.ch');

      expect(store.values['bonflow.masterdata'], isNull);
      expect(store.values['bonflow.masterdata.etag'], isNull);
    });
  });

  group('parseConnectCode', () {
    test('a plain address', () {
      final code = parseConnectCode(' https://bonflow.lan/ ')!;
      expect(code.url, 'https://bonflow.lan');
      expect(code.ca, isNull);
    });

    test('an address with the certificate authority, wrapped as PEM', () {
      final body = 'A' * 100;
      final code = parseConnectCode('{"url":"https://bonflow.lan","ca":"$body"}')!;
      expect(code.url, 'https://bonflow.lan');
      expect(code.ca, startsWith('-----BEGIN CERTIFICATE-----\n${'A' * 64}\n${'A' * 36}\n'));
      expect(code.ca, endsWith('-----END CERTIFICATE-----\n'));
    });

    test('a PEM certificate is kept as it is', () {
      const pem = '-----BEGIN CERTIFICATE-----\\nMIIB\\n-----END CERTIFICATE-----';
      final code = parseConnectCode('{"url":"bonflow.lan","ca":"$pem"}')!;
      expect(code.url, 'https://bonflow.lan');
      expect(code.ca, contains('BEGIN CERTIFICATE'));
    });

    test('rejects anything else', () {
      expect(parseConnectCode('ftp://bonflow.lan'), isNull);
      expect(parseConnectCode('{"url": 5'), isNull);
      expect(parseConnectCode('{"ca":"AAAA"}'), isNull);
      expect(parseConnectCode('{}'), isNull);
    });

    test('ignores a certificate that is not base64', () {
      expect(parseConnectCode('{"url":"bonflow.lan","ca":"not base64!"}')!.ca, isNull);
    });
  });

  group('certificate errors', () {
    test('a failed certificate check is told apart from an unreachable server', () {
      final bad = DioException(
        requestOptions: RequestOptions(),
        type: DioExceptionType.badCertificate,
      );
      final handshake = DioException(
        requestOptions: RequestOptions(),
        type: DioExceptionType.connectionError,
        error: 'HandshakeException: CERTIFICATE_VERIFY_FAILED: self signed certificate',
      );
      final down = DioException(
        requestOptions: RequestOptions(),
        type: DioExceptionType.connectionTimeout,
      );
      expect(ApiError.from(bad).kind, ApiErrorKind.untrusted);
      expect(ApiError.from(handshake).kind, ApiErrorKind.untrusted);
      expect(ApiError.from(down).kind, ApiErrorKind.offline);
    });
  });

  group('discoveredUrl', () {
    test('prefers the address the server announced', () {
      expect(
        discoveredUrl(announcedUrl: ' https://bonflow.lan ', host: '10.0.0.5', port: 443),
        'https://bonflow.lan',
      );
    });

    test('falls back to host and port', () {
      expect(discoveredUrl(host: '10.0.0.5', port: 8080), 'http://10.0.0.5:8080');
      expect(discoveredUrl(host: '10.0.0.5', port: 443), 'https://10.0.0.5');
      expect(discoveredUrl(host: '10.0.0.5', port: 80), 'http://10.0.0.5');
      expect(discoveredUrl(announcedUrl: ' ', host: null, port: 80), isNull);
    });
  });

  testWidgets('servers found in the network are listed and connect with one tap', (tester) async {
    final checked = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStoreProvider.overrideWithValue(MemoryTokenStore(null)),
          localStoreProvider.overrideWithValue(MemoryLocalStore()),
          serverCheckProvider.overrideWithValue((url, {ca}) async => checked.add(url)),
          serverDiscoveryProvider.overrideWithValue(
            _FakeDiscovery(const [
              DiscoveredServer(name: 'Rössli', url: 'https://bonflow.lan'),
              DiscoveredServer(name: 'Bar', url: 'http://10.0.0.7:8080'),
            ]),
          ),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          masterDataRepositoryProvider.overrideWithValue(FakeMasterDataRepository()),
        ],
        child: const BonflowApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rössli'), findsOneWidget);
    expect(find.text('Bar'), findsOneWidget);
    await tester.tap(find.byKey(const Key('discovered-https://bonflow.lan')));
    await tester.pumpAndSettle();

    expect(checked, ['https://bonflow.lan']);
    expect(find.byKey(const Key('waiter-1')), findsOneWidget);
  });

  testWidgets('a scanned QR code connects to the address in it', (tester) async {
    final checked = <String>[];
    final authorities = <String?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStoreProvider.overrideWithValue(MemoryTokenStore(null)),
          localStoreProvider.overrideWithValue(MemoryLocalStore()),
          serverCheckProvider.overrideWithValue((url, {ca}) async {
            checked.add(url);
            authorities.add(ca);
          }),
          serverDiscoveryProvider.overrideWithValue(const NoDiscovery()),
          qrScannerProvider.overrideWithValue(
            (context) async => '{"url":"https://bonflow.lan/","ca":"QUJD"}',
          ),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          masterDataRepositoryProvider.overrideWithValue(FakeMasterDataRepository()),
        ],
        child: const BonflowApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('server-scan')));
    await tester.pumpAndSettle();

    expect(checked, ['https://bonflow.lan']);
    expect(authorities.single, contains('-----BEGIN CERTIFICATE-----\nQUJD\n'));
    expect(find.byKey(const Key('waiter-1')), findsOneWidget);
  });

  testWidgets('first start asks for the server, then shows the waiters', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStoreProvider.overrideWithValue(MemoryTokenStore(null)),
          localStoreProvider.overrideWithValue(MemoryLocalStore()),
          serverCheckProvider.overrideWithValue((url, {ca}) async {}),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          masterDataRepositoryProvider.overrideWithValue(FakeMasterDataRepository()),
        ],
        child: const BonflowApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('server-url-field')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('server-url-field')), 'bonflow.example.ch');
    await tester.tap(find.byKey(const Key('server-connect')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('waiter-1')), findsOneWidget);
    expect(find.byKey(const Key('change-server')), findsOneWidget);
  });
}

class _FakeDiscovery implements ServerDiscovery {
  _FakeDiscovery(this.servers);

  final List<DiscoveredServer> servers;

  @override
  bool get supported => true;

  @override
  Stream<List<DiscoveredServer>> discover() => Stream.value(servers);
}
