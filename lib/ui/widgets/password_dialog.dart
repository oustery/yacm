import 'package:flutter/material.dart';

class PasswordRequest {
  const PasswordRequest(this.password, this.remember);

  final String password;
  final bool remember;
}

/// Dialog asking for the share password with a "запомнить" toggle
/// (remember → flutter_secure_storage, otherwise memory only).
class PasswordDialog extends StatefulWidget {
  const PasswordDialog({super.key});

  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _remember = false;
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Пароль шары'),
      content: const PasswordDialogBody(),
    );
  }

  Widget _unused(BuildContext context) {
    return AlertDialog(
      title: const Text('Пароль шары'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('Введите пароль для доступа к папке'),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            obscureText: _obscure,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Пароль',
              suffixIcon: IconButton(
                icon: Icon(
                  _obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          CheckboxListTile(
            value: _remember,
            onChanged: (value) => setState(() => _remember = value ?? false),
            title: const Text('Запомнить пароль'),
            subtitle: const Text('Хранится в защищённом хранилище устройства'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            final password = _controller.text.trim();
            if (password.isEmpty) {
              return;
            }
            Navigator.of(context).pop(PasswordRequest(password, _remember));
          },
          child: const Text('Открыть'),
        ),
      ],
    );
  }
}

Future<PasswordRequest?> showPasswordDialog(
  BuildContext context, {
  String? errorText,
}) {
  return showDialog<PasswordRequest>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('Пароль шары'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (errorText != null && errorText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                errorText,
                style:
                    TextStyle(color: Theme.of(dialogContext).colorScheme.error),
              ),
            ),
          const Text('Введите пароль для доступа к папке'),
          const SizedBox(height: 12),
          const PasswordDialogBody(),
        ],
      ),
    ),
  );
}

/// Inner body reused by [PasswordDialog] so the wrapper can add an error text.
class PasswordDialogBody extends StatefulWidget {
  const PasswordDialogBody({super.key});

  @override
  State<PasswordDialogBody> createState() => _PasswordDialogBodyState();
}

class _PasswordDialogBodyState extends State<PasswordDialogBody> {
  final TextEditingController _controller = TextEditingController();
  bool _remember = false;
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        TextField(
          controller: _controller,
          obscureText: _obscure,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Пароль',
            suffixIcon: IconButton(
              icon: Icon(
                _obscure
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        CheckboxListTile(
          value: _remember,
          onChanged: (value) => setState(() => _remember = value ?? false),
          title: const Text('Запомнить пароль'),
          subtitle: const Text('Хранится в защищённом хранилище устройства'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                final password = _controller.text.trim();
                if (password.isEmpty) {
                  return;
                }
                Navigator.of(context).pop(PasswordRequest(password, _remember));
              },
              child: const Text('Открыть'),
            ),
          ],
        ),
      ],
    );
  }
}
