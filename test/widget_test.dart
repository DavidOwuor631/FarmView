import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:farmview/main.dart';

void main() {
  testWidgets('FarmviewApp loading smoke test', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const FarmviewApp());

    // Verify that the main FarmviewHome widget is successfully loaded.
    expect(find.byType(FarmviewHome), findsOneWidget);

    // Verify that either the initial status icons or progress indicators are rendered.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is CircularProgressIndicator ||
            (widget is Icon &&
                (widget.icon == Icons.camera_alt_rounded ||
                 widget.icon == Icons.videocam_off_rounded)),
      ),
      findsOneWidget,
    );
  });
}
