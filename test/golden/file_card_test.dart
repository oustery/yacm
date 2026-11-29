import 'package:alchemist/alchemist.dart';
import 'package:flutter/material.dart';
import 'package:yacm/core/link_classifier.dart';
import 'package:yacm/domain/models/cloud_item.dart';
import 'package:yacm/ui/widgets/file_card.dart';

void main() {
  const item = CloudItem(
    id: '1',
    name: 'holiday.mp4',
    size: 1536000,
    mime: 'video/mp4',
    provider: CloudProviderType.yandex,
  );

  Widget themeFor(Brightness brightness, Widget child) => Theme(
        data: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF3949AB),
            brightness: brightness,
          ),
        ),
        child: Material(child: child),
      );

  goldenTest(
    'FileCard renders in light and dark themes',
    fileName: 'file_card',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <Widget>[
        GoldenTestScenario(
          name: 'light list',
          child: themeFor(
            Brightness.light,
            const SizedBox(width: 280, child: FileCard(item: item)),
          ),
        ),
        GoldenTestScenario(
          name: 'dark grid',
          child: themeFor(
            Brightness.dark,
            const SizedBox(
              width: 180,
              child: FileCard(item: item, isGrid: true),
            ),
          ),
        ),
      ],
    ),
  );
}
