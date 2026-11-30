import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nsd/nsd.dart' as nsd;

/// Service type the server announces in the local network (mDNS / DNS-SD).
const bonflowServiceType = '_bonflow._tcp';

/// A BonFlow server found in the local network.
class DiscoveredServer {
  const DiscoveredServer({required this.name, required this.url});

  final String name;

  /// Address to connect to, as accepted by `ServerUrlController.connect`.
  final String url;

  @override
  bool operator ==(Object other) =>
      other is DiscoveredServer && other.name == name && other.url == url;

  @override
  int get hashCode => Object.hash(name, url);
}

/// The address to use for an announced service: the one the server put into its record (e.g. the
/// proxy `https://bonflow.lan`), otherwise the host and port the service was found at. Null if the
/// announcement has neither.
String? discoveredUrl({String? announcedUrl, String? host, int? port}) {
  final announced = announcedUrl?.trim();
  if (announced != null && announced.isNotEmpty) {
    return announced;
  }
  if (host == null || host.isEmpty || port == null) {
    return null;
  }
  final secure = port == 443;
  final standard = secure || port == 80;
  return Uri(
    scheme: secure ? 'https' : 'http',
    host: host,
    port: standard ? null : port,
  ).toString();
}

/// Looks for BonFlow servers in the local network.
abstract interface class ServerDiscovery {
  /// False where the platform cannot search (the browser).
  bool get supported;

  /// The servers currently visible; emits again whenever one appears or disappears. Searching
  /// stops when the stream is cancelled.
  Stream<List<DiscoveredServer>> discover();
}

class NoDiscovery implements ServerDiscovery {
  const NoDiscovery();

  @override
  bool get supported => false;

  @override
  Stream<List<DiscoveredServer>> discover() => const Stream.empty();
}

class NsdDiscovery implements ServerDiscovery {
  const NsdDiscovery();

  @override
  bool get supported => true;

  @override
  Stream<List<DiscoveredServer>> discover() {
    final found = <String, DiscoveredServer>{};
    nsd.Discovery? discovery;
    late final StreamController<List<DiscoveredServer>> controller;

    Future<void> start() async {
      try {
        discovery = await nsd.startDiscovery(
          bonflowServiceType,
          autoResolve: true,
          ipLookupType: nsd.IpLookupType.v4,
        );
        discovery!.addServiceListener((service, status) {
          final key = service.name ?? '';
          if (status == nsd.ServiceStatus.found) {
            final server = _toServer(service);
            if (server != null) {
              found[key] = server;
            }
          } else {
            found.remove(key);
          }
          if (!controller.isClosed) {
            controller.add(found.values.toList());
          }
        });
      } on Object {
        // no multicast permission, no network: the address can still be typed or scanned
        if (!controller.isClosed) {
          controller.add(const []);
        }
      }
    }

    controller = StreamController<List<DiscoveredServer>>(
      onListen: start,
      onCancel: () async {
        final running = discovery;
        discovery = null;
        if (running != null) {
          try {
            await nsd.stopDiscovery(running);
          } on Object {
            // already stopped
          }
        }
      },
    );
    return controller.stream;
  }

  static DiscoveredServer? _toServer(nsd.Service service) {
    final txtUrl = service.txt?['url'];
    final addresses = service.addresses;
    final url = discoveredUrl(
      announcedUrl: txtUrl == null ? null : String.fromCharCodes(txtUrl),
      host: addresses != null && addresses.isNotEmpty
          ? addresses.first.address
          : service.host,
      port: service.port,
    );
    if (url == null) {
      return null;
    }
    final txtName = service.txt?['name'];
    final name = txtName != null
        ? String.fromCharCodes(txtName)
        : (service.name ?? url);
    return DiscoveredServer(name: name, url: url);
  }
}

final serverDiscoveryProvider = Provider<ServerDiscovery>(
  (ref) => kIsWeb ? const NoDiscovery() : const NsdDiscovery(),
);

/// The servers found in the network while the login form is shown.
final discoveredServersProvider =
    StreamProvider.autoDispose<List<DiscoveredServer>>(
      (ref) => ref.watch(serverDiscoveryProvider).discover(),
    );
