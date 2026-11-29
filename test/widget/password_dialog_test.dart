import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yacm/ui/widgets/password_dialog.dart';
import '../ci_probe.dart';

void main() {
  probeSuite('widget/password_dialog_test.dart');
  tearDownAll(() => probeDone('widget/password_dialog_test.dart'));
  testWidgets('returns password and remember flag', (tester) async {
    PasswordRequest? request;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async {
              request = await showPasswordDialog(context);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'секрет');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();

    expect(request, isNotNull);
    expect(request!.password, 'секрет');
    expect(request!.remember, isTrue);
  });

  testWidgets('cancel returns null; empty password is rejected',
      (tester) async {
    PasswordRequest? request;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async {
              request = await showPasswordDialog(context);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Открыть'));
    await tester.pump();
    expect(request, isNull); // empty password keeps the dialog open

    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(request, isNull);
  });
}
