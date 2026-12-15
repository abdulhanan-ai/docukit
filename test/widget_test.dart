import 'package:flutter_test/flutter_test.dart';
import 'package:docukit/core/theme/theme_controller.dart';
import 'package:docukit/main.dart';

void main() {
  testWidgets('DocuKit v2.0 renders Tools dashboard and Docs & Slides tab', (tester) async {
    final controller = ThemeController();
    await tester.pumpWidget(DocuKitApp(themeController: controller));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('DocuKit'), findsOneWidget);
    expect(find.text('Image Compressor'), findsOneWidget);
    expect(find.text('Merge & Split'), findsOneWidget);
    expect(find.text('PDF Viewer'), findsOneWidget);
    expect(find.text('Lock PDF'), findsOneWidget);
    expect(find.text('Tools'), findsOneWidget);
    expect(find.text('Docs & Slides'), findsWidgets);
  });
}
