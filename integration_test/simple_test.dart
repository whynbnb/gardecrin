import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:gardecrin/src/rust/frb_generated.dart';
import 'package:gardecrin/src/app.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('unlock screen renders', (tester) async {
    await RustLib.init();
    await tester.pumpWidget(const app.GardecrinApp());
    expect(find.text('Gardecrin'), findsOneWidget);
  });
}
