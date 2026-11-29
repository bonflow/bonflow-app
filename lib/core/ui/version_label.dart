import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Version of the installed app (the release tag, e.g. `0.1.1`); `dev` if it cannot be read.
final appVersionProvider = FutureProvider<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return info.version.isEmpty ? 'dev' : info.version;
  } on Object {
    return 'dev';
  }
});

/// Small "BonFlow v0.1.1" line, shown on the login screen as well as after login.
class VersionLabel extends ConsumerWidget {
  const VersionLabel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).asData?.value;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          version == null ? 'BonFlow' : 'BonFlow v$version',
          key: const Key('app-version'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}
