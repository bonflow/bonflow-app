import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/application/server_url_controller.dart';
import 'base_options.dart';

/// HTTP client without authentication, for login and token refresh. Follows the configured
/// server address.
final plainDioProvider = Provider<Dio>((ref) {
  final url = ref.watch(serverUrlControllerProvider).url ?? '';
  return Dio(baseOptions(url));
});
