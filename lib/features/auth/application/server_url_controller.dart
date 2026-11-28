import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/base_options.dart';
import '../../../core/storage/local_store.dart';
import '../../masterdata/data/master_data_repository.dart';
import '../data/auth_repository.dart';

/// Turns what a person typed into the base URL of the server, or null if it is not usable:
/// `bonflow.example.ch` becomes `https://bonflow.example.ch`; a trailing slash and a pasted
/// `/api/v1` are removed. Plain `http://` is kept if typed explicitly.
String? normalizeServerUrl(String input) {
  var value = input.trim();
  if (value.isEmpty) {
    return null;
  }
  if (!value.contains('://')) {
    value = 'https://$value';
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty) {
    return null;
  }
  var path = uri.path.replaceAll(RegExp(r'/+$'), '');
  if (path.endsWith(AppConfig.apiPath)) {
    path = path.substring(0, path.length - AppConfig.apiPath.length);
  }
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: path,
  ).toString();
}

/// The server of the web app: when it is served by the server's own proxy at `/app/`, the API
/// lives on the same origin. Null for any other address (e.g. `flutter run -d chrome`).
String? sameOriginServerUrl(Uri base) {
  final servedAtApp = base.path == '/app' || base.path.startsWith('/app/');
  if (!servedAtApp || (base.scheme != 'https' && base.scheme != 'http')) {
    return null;
  }
  return base.origin;
}

/// The address is not a valid http(s) URL.
class InvalidServerUrlException implements Exception {
  const InvalidServerUrlException();
}

/// The server address the app talks to. Entered at the login and kept on the device.
class ServerUrlState {
  const ServerUrlState({this.restoring = true, this.url});

  final bool restoring;

  /// Base URL without `/api/v1`, null until the first address was entered.
  final String? url;
}

/// Asks the server at [url] for its waiter list: proves that it is a BonFlow server.
typedef ServerCheck = Future<void> Function(String url);

final serverCheckProvider = Provider<ServerCheck>((ref) {
  return (url) async {
    await HttpAuthRepository(Dio(baseOptions(url))).waiters();
  };
});

/// Address the web app was loaded from; null outside the browser. Overridden in tests.
final webBaseUriProvider = Provider<Uri?>((ref) => kIsWeb ? Uri.base : null);

class ServerUrlController extends Notifier<ServerUrlState> {
  static const storeKey = 'bonflow.serverUrl';

  @override
  ServerUrlState build() {
    Future.microtask(_restore);
    return const ServerUrlState();
  }

  Future<void> _restore() async {
    final stored = await ref.read(localStoreProvider).read(storeKey);
    if (!ref.mounted) {
      return;
    }
    var url =
        stored ??
        (AppConfig.apiBaseUrl.isNotEmpty
            ? normalizeServerUrl(AppConfig.apiBaseUrl)
            : null);
    final web = ref.read(webBaseUriProvider);
    final candidate = url == null && web != null
        ? sameOriginServerUrl(web)
        : null;
    if (candidate != null) {
      // The web app may be served from another port or host than the API: take its own
      // origin only if a BonFlow server answers there.
      try {
        await ref.read(serverCheckProvider)(candidate);
        url = candidate;
      } on Object {
        url = null;
      }
    }
    if (!ref.mounted) {
      return;
    }
    state = ServerUrlState(restoring: false, url: url);
  }

  /// Checks that a BonFlow server answers at [input] and then uses it from now on.
  /// @throws InvalidServerUrlException, ApiError
  Future<void> connect(String input) async {
    final url = normalizeServerUrl(input);
    if (url == null) {
      throw const InvalidServerUrlException();
    }
    await ref.read(serverCheckProvider)(url);
    if (!ref.mounted) {
      return;
    }
    final store = ref.read(localStoreProvider);
    if (url != state.url) {
      // data cached from another server must not show up here
      await MasterDataRepository.clearCache(store);
    }
    await store.write(storeKey, url);
    if (!ref.mounted) {
      return;
    }
    state = ServerUrlState(restoring: false, url: url);
  }
}

final serverUrlControllerProvider =
    NotifierProvider<ServerUrlController, ServerUrlState>(
      ServerUrlController.new,
    );
