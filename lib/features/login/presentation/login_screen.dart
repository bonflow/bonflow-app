import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ui/error_text.dart';
import '../../../core/ui/version_label.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../auth/application/server_url_controller.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/data/server_discovery.dart';
import '../../auth/presentation/qr_scan_screen.dart';
import '../../auth/data/auth_repository.dart';

/// Shared phones: pick your name from the list, then enter the PIN. The server address is
/// entered here too (first start, or "Change server").
class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final server = ref.watch(serverUrlControllerProvider);
    final url = server.url;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.loginTitle),
        actions: [
          if (url != null)
            IconButton(
              key: const Key('change-server'),
              tooltip: l10n.serverChange,
              icon: const Icon(Icons.dns_outlined),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => _ServerDialog(current: url),
              ),
            ),
        ],
      ),
      bottomNavigationBar: const VersionLabel(),
      body: server.restoring
          ? const Center(child: CircularProgressIndicator())
          : url == null
          ? const _ServerForm()
          : _WaiterList(key: ValueKey(url), url: url),
    );
  }
}

class _WaiterList extends ConsumerStatefulWidget {
  const _WaiterList({super.key, required this.url});

  final String url;

  @override
  ConsumerState<_WaiterList> createState() => _WaiterListState();
}

class _WaiterListState extends ConsumerState<_WaiterList> {
  late Future<List<Waiter>> _waiters;

  @override
  void initState() {
    super.initState();
    _waiters = ref.read(authRepositoryProvider).waiters();
  }

  void _reload() {
    setState(() {
      _waiters = ref.read(authRepositoryProvider).waiters();
    });
  }

  Future<void> _askPin(Waiter waiter) {
    return showDialog<void>(
      context: context,
      builder: (context) => _PinDialog(waiter: waiter),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return FutureBuilder<List<Waiter>>(
      future: _waiters,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _Message(
            text: '${widget.url}\n${errorText(l10n, snapshot.error!)}',
            action: FilledButton(onPressed: _reload, child: Text(l10n.retry)),
          );
        }
        final waiters = snapshot.data;
        if (waiters == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (waiters.isEmpty) {
          return _Message(text: l10n.loginNoWaiters);
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                l10n.loginSelectWaiter,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            for (final waiter in waiters)
              Card(
                child: ListTile(
                  key: Key('waiter-${waiter.id}'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  title: Text(
                    waiter.displayName,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _askPin(waiter),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                widget.url,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Address field with connection test; used full screen on first start and in a dialog.
class _ServerForm extends ConsumerStatefulWidget {
  const _ServerForm({this.initial, this.onConnected});

  final String? initial;
  final VoidCallback? onConnected;

  @override
  ConsumerState<_ServerForm> createState() => _ServerFormState();
}

class _ServerFormState extends ConsumerState<_ServerForm> {
  late final _url = TextEditingController(text: widget.initial);
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final scanned = await ref.read(qrScannerProvider)(context);
    if (scanned == null || !mounted) {
      return;
    }
    final code = parseConnectCode(scanned);
    if (code == null) {
      return;
    }
    _url.text = code.url;
    await _connect(ca: code.ca);
  }

  Future<void> _connect({String? ca}) async {
    final l10n = AppLocalizations.of(context);
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await ref.read(serverUrlControllerProvider.notifier).connect(_url.text, ca: ca);
    } on InvalidServerUrlException {
      error = l10n.serverUrlInvalid;
    } on Object catch (e) {
      error = errorText(l10n, e);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
    if (error == null) {
      widget.onConnected?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final discovery = ref.watch(serverDiscoveryProvider);
    final found = discovery.supported
        ? ref.watch(discoveredServersProvider).asData?.value ?? const []
        : const <DiscoveredServer>[];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.serverIntro, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              if (discovery.supported) ...[
                Text(
                  found.isEmpty ? l10n.serverSearching : l10n.serverDiscovered,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final server in found)
                  Card(
                    child: ListTile(
                      key: Key('discovered-${server.url}'),
                      leading: const Icon(Icons.dns_outlined),
                      title: Text(server.name),
                      subtitle: Text(server.url),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _busy
                          ? null
                          : () {
                              _url.text = server.url;
                              _connect();
                            },
                    ),
                  ),
                const SizedBox(height: 16),
              ],
              TextField(
                key: const Key('server-url-field'),
                controller: _url,
                autofocus: true,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: l10n.serverUrl,
                  hintText: l10n.serverUrlHint,
                  errorText: _error,
                  errorMaxLines: 3,
                ),
                onSubmitted: (_) => _connect(),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('server-connect'),
                onPressed: _busy ? null : _connect,
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.serverConnect),
              ),
              // the browser only gives a camera to https pages: the web app uses its own server anyway
              if (!kIsWeb) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('server-scan'),
                  onPressed: _busy ? null : _scan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(l10n.serverScan),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerDialog extends StatelessWidget {
  const _ServerDialog({required this.current});

  final String current;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.serverTitle),
      content: SizedBox(
        width: 480,
        child: _ServerForm(
          initial: current,
          onConnected: () => Navigator.of(context).pop(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

class _PinDialog extends ConsumerStatefulWidget {
  const _PinDialog({required this.waiter});

  final Waiter waiter;

  @override
  ConsumerState<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends ConsumerState<_PinDialog> {
  final _pin = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    if (_pin.text.isEmpty || _busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .login(widget.waiter.id, _pin.text);
    } on InvalidPinException {
      error = l10n.loginInvalidPin;
    } on LockedException catch (e) {
      error = l10n.loginLocked(e.retryAfterSeconds);
    } on Object catch (e) {
      error = errorText(l10n, e);
    }
    if (!mounted) {
      return;
    }
    if (error == null) {
      // the router leaves the login screen as soon as the session exists
      Navigator.of(context).pop();
      return;
    }
    _pin.clear();
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // On a phone the dialog sits at the top: it then stays where it is when the keyboard comes up
    // instead of being pushed up and cut off. Scrollable as a last resort on very small screens.
    final compact = MediaQuery.sizeOf(context).height < 700;
    return AlertDialog(
      alignment: compact ? Alignment.topCenter : null,
      scrollable: true,
      insetPadding: EdgeInsets.symmetric(horizontal: 24, vertical: compact ? 16 : 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      title: Text(
        l10n.loginPinTitle(widget.waiter.displayName),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      content: TextField(
        key: const Key('pin-field'),
        controller: _pin,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 8,
        decoration: InputDecoration(
          labelText: l10n.loginPin,
          errorText: _error,
          counterText: '',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('login-submit'),
          onPressed: _busy ? null : _submit,
          child: Text(l10n.loginSubmit),
        ),
      ],
    );
  }
}
