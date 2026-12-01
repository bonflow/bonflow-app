import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Lets [dio] trust the certificate authority [pem] in addition to the ones of the device.
void trustCertificate(Dio dio, String pem) {
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final context = SecurityContext(withTrustedRoots: true)
        ..setTrustedCertificatesBytes(utf8.encode(pem));
      return HttpClient(context: context);
    },
  );
}
