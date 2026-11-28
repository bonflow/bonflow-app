import 'package:dio/dio.dart';

import '../config/app_config.dart';

/// Options of every HTTP client of the app, for the server at [serverUrl] (without `/api/v1`).
BaseOptions baseOptions(String serverUrl) => BaseOptions(
  baseUrl: '$serverUrl${AppConfig.apiPath}',
  connectTimeout: const Duration(seconds: 5),
  receiveTimeout: const Duration(seconds: 15),
  headers: {'Accept': 'application/json'},
);
