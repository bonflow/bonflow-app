import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/dio_factory.dart';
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

/// What a QR code of the server holds: the address and, if the server signs its own certificate,
/// the certificate authority to trust.
class ConnectCode {
  const ConnectCode({required this.url, this.ca});

  final String url;

  /// Root certificate as PEM, null if the server uses a certificate every device trusts.
  final String? ca;
}

/// Reads the text of a QR code: either just an address (`https://bonflow.lan`) or JSON like
/// `{"url": "https://bonflow.lan", "ca": "<base64 of the root certificate>"}`. Null if it is not
/// a usable server address.
ConnectCode? parseConnectCode(String raw) {
  final text = raw.trim();
  if (!text.startsWith('{')) {
    final url = normalizeServerUrl(text);
    return url == null ? null : ConnectCode(url: url);
  }
  try {
    final json = jsonDecode(text);
    if (json is! Map) {
      return null;
    }
    final url = normalizeServerUrl('${json['url'] ?? ''}');
    if (url == null) {
      return null;
    }
    return ConnectCode(url: url, ca: _toPem('${json['ca'] ?? ''}'));
  } on FormatException {
    return null;
  }
}

String? _toPem(String certificate) {
  final text = certificate.trim();
  if (text.isEmpty) {
    return null;
  }
  if (text.contains('BEGIN CERTIFICATE')) {
    return text;
  }
  final body = text.replaceAll(RegExp(r'\s'), '');
  if (!RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(body)) {
    return null;
  }
  final lines = [
    for (var i = 0; i < body.length; i += 64)
      body.substring(i, i + 64 > body.length ? body.length : i + 64),
  ];
  return '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n-----END CERTIFICATE-----\n';
}

/// The address is not a valid http(s) URL.
class InvalidServerUrlException implements Exception {
  const InvalidServerUrlException();
}

/// The server address the app talks to. Entered at the login and kept on the device.
class ServerUrlState {
  const ServerUrlState({this.restoring = true, this.url, this.ca});

  final bool restoring;

  /// Base URL without `/api/v1`, null until the first address was entered.
  final String? url;

  /// Certificate authority (PEM) of a server with its own certificates, null otherwise.
  final String? ca;
}

/// Asks the server at [url] for its waiter list: proves that it is a BonFlow server. [ca] is the
/// certificate authority to trust for this check.
typedef ServerCheck = Future<void> Function(String url, {String? ca});

final serverCheckProvider = Provider<ServerCheck>((ref) {
  return (url, {ca}) async {
    await HttpAuthRepository(createDio(url, ca: ca)).waiters();
  };
});

/// Address the web app was loaded from; null outside the browser. Overridden in tests.
final webBaseUriProvider = Provider<Uri?>((ref) => kIsWeb ? Uri.base : null);

class ServerUrlController extends Notifier<ServerUrlState> {
  static const storeKey = 'bonflow.serverUrl';
  static const caStoreKey = 'bonflow.serverCa';

  @override
  ServerUrlState build() {
    Future.microtask(_restore);
    return const ServerUrlState();
  }

  Future<void> _restore() async {
    final stored = await ref.read(localStoreProvider).read(storeKey);
    final storedCa = await ref.read(localStoreProvider).read(caStoreKey);
    if (!ref.mounted) {
      return;
    }
    var ca = stored == null ? null : storedCa;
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
        ca = null;
      } on Object {
        url = null;
      }
    }
    if (!ref.mounted) {
      return;
    }
    state = ServerUrlState(restoring: false, url: url, ca: ca);
  }

  /// Checks that a BonFlow server answers at [input] and then uses it from now on. [ca] is the
  /// certificate authority of the server (from its QR code); without it the one already known for
  /// this very address is kept.
  /// @throws InvalidServerUrlException, ApiError
  Future<void> connect(String input, {String? ca}) async {
    final url = normalizeServerUrl(input);
    if (url == null) {
      throw const InvalidServerUrlException();
    }
    final trusted = ca ?? (url == state.url ? state.ca : null);
    await ref.read(serverCheckProvider)(url, ca: trusted);
    if (!ref.mounted) {
      return;
    }
    final store = ref.read(localStoreProvider);
    if (url != state.url) {
      // data cached from another server must not show up here
      await MasterDataRepository.clearCache(store);
    }
    await store.write(storeKey, url);
    if (trusted != null) {
      await store.write(caStoreKey, trusted);
    } else {
      await store.remove(caStoreKey);
    }
    if (!ref.mounted) {
      return;
    }
    state = ServerUrlState(restoring: false, url: url, ca: trusted);
  }
}

final serverUrlControllerProvider =
    NotifierProvider<ServerUrlController, ServerUrlState>(
      ServerUrlController.new,
    );
