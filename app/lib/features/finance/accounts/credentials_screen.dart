import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/config/app_config.dart';
import 'package:homemade/core/links/link_opener.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/key_file.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart'
    show formatShortDate;
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Title of H6.
const credentialsTitle = 'La tua applicazione Enable Banking';

/// Texts of the form.
const credentialsIntro =
    'Home-made legge i tuoi conti con la tua applicazione Enable Banking. '
    'Creala una volta sola seguendo la guida, poi inserisci qui il suo '
    'Application ID e il file della chiave privata.';
const openGuideLabel = 'Apri la guida';
const returnAddressTitle = 'Indirizzo di ritorno';
const returnAddressText =
    'Registralo nella tua applicazione come redirect URL.';
const copyAddressLabel = 'Copia';
const addressCopiedMessage = 'Indirizzo copiato.';
const appIdLabel = 'Application ID';
const pickKeyLabel = 'Scegli il file della chiave';
const changeKeyLabel = 'Cambia file';
const keyNote =
    'La chiave va al server e resta solo lì: il telefono non la conserva.';
const saveCredentialsLabel = 'Salva';
const checkingKeyLabel = 'Controllo la chiave…';
const cancelReplaceLabel = 'Annulla';

/// Texts with the application set.
const replaceLabel = 'Sostituisci';
const deleteLabel = 'Elimina';

/// Confirmations.
const changeAppTitle = 'Cambi applicazione?';
const changeAppText =
    "Le banche collegate con l'applicazione attuale si fermano e vanno "
    'rinnovate da Conti.';
const changeAppAction = 'Cambia';
const deleteAppTitle = "Eliminare l'applicazione?";
const deleteAppText =
    'Le banche collegate si fermano e la chiave viene cancellata dal '
    "server. Per collegarle di nuovo servirà un'applicazione.";
const deleteAppAction = 'Elimina';

/// Outcomes and errors.
const credentialsSavedMessage = 'Applicazione salvata.';
const credentialsDeletedMessage = 'Applicazione eliminata.';
const invalidCredentialsMessage =
    'Enable Banking non accetta questa chiave con questo Application ID. '
    'Controlla di aver scelto il file giusto.';
const keyFileRejectedMessage = 'Questo file non è una chiave privata (.pem).';
const needsConnectionMessage = 'Serve la connessione.';
const enableBankingDownMessage =
    'Enable Banking non risponde: riprova tra qualche minuto.';
const readCredentialsFailedMessage = "Non riesco a leggere l'applicazione.";
const retryLabel = 'Riprova';

/// "Impostata il 16 dic 2026".
String credentialsSetText(DateTime updatedAt) =>
    'Impostata il ${formatShortDate(updatedAt)} ${updatedAt.year}';

/// "Application ID: 1a2b3c4d…": the first 8 characters.
String shortAppIdText(String appId) => appId.length <= 8
    ? 'Application ID: $appId'
    : 'Application ID: ${appId.substring(0, 8)}…';

/// "Applicazione salvata. 2 banche vanno rinnovate da Conti."
String credentialsSavedText(int stopped) => switch (stopped) {
  0 => credentialsSavedMessage,
  1 => '$credentialsSavedMessage 1 banca va rinnovata da Conti.',
  _ => '$credentialsSavedMessage $stopped banche vanno rinnovate da Conti.',
};

/// The text of an error of `eb-credentials`.
String credentialsErrorText(BankLinkError error) => switch (error) {
  BankLinkError.invalidCredentials ||
  BankLinkError.invalidRequest => invalidCredentialsMessage,
  BankLinkError.connection => needsConnectionMessage,
  _ => enableBankingDownMessage,
};

/// The address that the application of the person must have as redirect
/// URL: `eb-callback` of the Supabase project of this build.
String returnAddress(String supabaseUrl) {
  final base = supabaseUrl.endsWith('/')
      ? supabaseUrl.substring(0, supabaseUrl.length - 1)
      : supabaseUrl;
  return '$base/functions/v1/eb-callback';
}

/// The Enable Banking application of the person (H6,
/// `docs/spec/conti.md`): without one, the guide, the return address to
/// copy, the Application ID and the key file; with one, when it was set,
/// its id cut short, "Sostituisci" and "Elimina".
///
/// The key is read in memory, sent once to `eb-credentials` and dropped,
/// whatever the outcome. It pops `true` once an application is saved.
class CredentialsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<CredentialsScreen> createState() => _CredentialsScreenState();
}

class _CredentialsScreenState extends ConsumerState<CredentialsScreen> {
  final _appId = TextEditingController();

  bool _loading = true;
  bool _readFailed = false;
  EbCredentials? _credentials;

  /// The form is open: no application, or "Sostituisci".
  bool _editing = false;

  PickedKey? _key;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _appId.addListener(_changed);
    unawaited(_read());
  }

  @override
  void dispose() {
    _appId
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _read() async {
    setState(() {
      _loading = true;
      _readFailed = false;
    });
    try {
      final credentials = await ref
          .read(bankLinkRepositoryProvider)
          .readCredentials();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _credentials = credentials;
        _editing = credentials == null;
      });
    } on Object catch (error) {
      developer.log(
        'read credentials failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _readFailed = true;
      });
    }
  }

  Future<void> _pickKey() async {
    try {
      final key = await ref.read(keyFilePickerProvider)();
      if (key == null || !mounted) return;
      setState(() {
        _key = key;
        _error = null;
      });
    } on KeyFileRejected {
      if (!mounted) return;
      setState(() {
        _key = null;
        _error = keyFileRejectedMessage;
      });
    }
  }

  bool get _canSave => !_busy && _appId.text.trim().isNotEmpty && _key != null;

  Future<void> _save() async {
    final key = _key;
    final appId = _appId.text.trim();
    if (key == null || appId.isEmpty) return;
    final current = _credentials;
    if (current != null && current.appId != appId) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => const DangerDialog(
          title: changeAppTitle,
          text: changeAppText,
          action: changeAppAction,
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final stopped = await ref
          .read(bankLinkRepositoryProvider)
          .saveCredentials(appId: appId, privateKey: key.pem);
      if (!mounted) return;
      _tell(credentialsSavedText(stopped));
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop(true);
      } else {
        unawaited(_read());
      }
    } on Object catch (error) {
      final known = BankLinkError.of(error);
      developer.log(
        'save credentials failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (!mounted) return;
      setState(() => _error = credentialsErrorText(known));
    } finally {
      // The key goes, whatever the outcome: a new try asks for the file.
      if (mounted) {
        setState(() {
          _busy = false;
          _key = null;
        });
      }
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => const DangerDialog(
        title: deleteAppTitle,
        text: deleteAppText,
        action: deleteAppAction,
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(bankLinkRepositoryProvider).deleteCredentials();
      if (!mounted) return;
      _tell(credentialsDeletedMessage);
      setState(() {
        _busy = false;
        _credentials = null;
        _editing = true;
        _appId.clear();
      });
    } on Object catch (error) {
      developer.log(
        'delete credentials failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _tell(credentialsErrorText(BankLinkError.of(error)));
    }
  }

  void _replace() => setState(() {
    _editing = true;
    _error = null;
    _key = null;
    _appId.text = _credentials?.appId ?? '';
  });

  void _cancelReplace() => setState(() {
    _editing = false;
    _error = null;
    _key = null;
  });

  Future<void> _copyAddress(String address) async {
    await Clipboard.setData(ClipboardData(text: address));
    if (mounted) _tell(addressCopiedMessage);
  }

  void _tell(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final credentials = _credentials;
    final Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_readFailed) {
      body = _ReadFailed(onRetry: () => unawaited(_read()));
    } else {
      body = ListView(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        children: [
          ContentColumn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.md,
              children: [
                if (credentials != null && !_editing)
                  _CredentialsSet(
                    credentials: credentials,
                    busy: _busy,
                    onReplace: _replace,
                    onDelete: () => unawaited(_delete()),
                  )
                else ...[
                  _Intro(
                    onGuide: () => unawaited(
                      ref.read(linkOpenerProvider)(
                        Uri.parse(
                          '${config.pagesBaseUrl}/guida/enable-banking/',
                        ),
                      ),
                    ),
                  ),
                  _ReturnAddress(
                    address: returnAddress(config.supabaseUrl),
                    onCopy: (address) => unawaited(_copyAddress(address)),
                  ),
                  _Form(
                    appId: _appId,
                    keyName: _key?.fileName,
                    busy: _busy,
                    error: _error,
                    canSave: _canSave,
                    onPick: () => unawaited(_pickKey()),
                    onSave: () => unawaited(_save()),
                    onCancel: credentials == null ? null : _cancelReplace,
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text(credentialsTitle)),
      body: SafeArea(top: false, child: body),
    );
  }
}

class _ReadFailed extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.screenMargin),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.md,
        children: [
          const Text(readCredentialsFailedMessage, textAlign: TextAlign.center),
          FilledButton(onPressed: onRetry, child: const Text(retryLabel)),
        ],
      ),
    ),
  );
}

class _Intro extends StatelessWidget {
  const new({required this.onGuide});

  final VoidCallback onGuide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        Text(
          credentialsIntro,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        TextButton.icon(
          onPressed: onGuide,
          icon: const Icon(
            Symbols.open_in_new_rounded,
            size: AppSizes.iconSmall,
          ),
          label: const Text(openGuideLabel),
        ),
      ],
    );
  }
}

class _ReturnAddress extends StatelessWidget {
  const new({required this.address, required this.onCopy});

  final String address;
  final ValueChanged<String> onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.xs,
          children: [
            Text(returnAddressTitle, style: theme.textTheme.titleMedium),
            Text(
              returnAddressText,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            SelectableText(address, style: theme.textTheme.bodyMedium),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonalIcon(
                style: context.buttonStyles.compact.merge(
                  context.buttonStyles.tonal,
                ),
                onPressed: () => onCopy(address),
                icon: const Icon(
                  Symbols.content_copy_rounded,
                  size: AppSizes.iconSmall,
                ),
                label: const Text(copyAddressLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Form extends StatelessWidget {
  const new({
    required this.appId,
    required this.keyName,
    required this.busy,
    required this.error,
    required this.canSave,
    required this.onPick,
    required this.onSave,
    required this.onCancel,
  });

  final TextEditingController appId;
  final String? keyName;
  final bool busy;
  final String? error;
  final bool canSave;
  final VoidCallback onPick;
  final VoidCallback onSave;

  /// "Annulla" of "Sostituisci"; null without an application.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyName = this.keyName;
    final error = this.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.md,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: TextField(
            controller: appId,
            enabled: !busy,
            decoration: const InputDecoration(labelText: appIdLabel),
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            inputFormatters: [LengthLimitingTextInputFormatter(200)],
          ),
        ),
        if (keyName == null)
          FilledButton.tonalIcon(
            style: context.buttonStyles.tonal,
            onPressed: busy ? null : onPick,
            icon: const Icon(Symbols.key_rounded, size: AppSizes.iconSmall),
            label: const Text(pickKeyLabel),
          )
        else
          Row(
            spacing: AppSpacing.sm,
            children: [
              Icon(
                Symbols.key_rounded,
                size: AppSizes.iconSmall,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              Expanded(
                child: Text(
                  keyName,
                  style: theme.textTheme.bodyLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: busy ? null : onPick,
                child: const Text(changeKeyLabel),
              ),
            ],
          ),
        Text(
          keyNote,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (error != null)
          Text(
            error,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        FilledButton(
          onPressed: canSave ? onSave : null,
          child: busy
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.xs,
                  children: [
                    SizedBox.square(
                      dimension: AppSizes.iconSmall,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    Text(checkingKeyLabel),
                  ],
                )
              : const Text(saveCredentialsLabel),
        ),
        if (onCancel case final onCancel?)
          TextButton(
            onPressed: busy ? null : onCancel,
            child: const Text(cancelReplaceLabel),
          ),
      ],
    );
  }
}

class _CredentialsSet extends StatelessWidget {
  const new({
    required this.credentials,
    required this.busy,
    required this.onReplace,
    required this.onDelete,
  });

  final EbCredentials credentials;
  final bool busy;
  final VoidCallback onReplace;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.md,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.cardPadding),
            child: Row(
              spacing: AppSpacing.md,
              children: [
                Icon(
                  Symbols.verified_user_rounded,
                  color: theme.colorScheme.primary,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpacing.xxs,
                    children: [
                      Text(
                        credentialsSetText(credentials.updatedAt),
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        shortAppIdText(credentials.appId),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        FilledButton.tonal(
          style: context.buttonStyles.tonal,
          onPressed: busy ? null : onReplace,
          child: const Text(replaceLabel),
        ),
        OutlinedButton(
          style: context.buttonStyles.destructive,
          onPressed: busy ? null : onDelete,
          child: const Text(deleteLabel),
        ),
      ],
    );
  }
}
