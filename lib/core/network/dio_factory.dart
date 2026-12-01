import 'package:dio/dio.dart';

import 'base_options.dart';
import 'trust_stub.dart' if (dart.library.io) 'trust_io.dart';

/// A Dio for the server at [serverUrl]. With [ca] (PEM) the app also trusts the certificate
/// authority of a server that signs its own certificate.
Dio createDio(String serverUrl, {String? ca}) {
  final dio = Dio(baseOptions(serverUrl));
  if (ca != null && ca.isNotEmpty) {
    try {
      trustCertificate(dio, ca);
    } on Object {
      // an unusable certificate: connect like without it, the error then says what is wrong
    }
  }
  return dio;
}
