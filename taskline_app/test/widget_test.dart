import 'package:flutter_test/flutter_test.dart';
import 'package:taskline_app/main.dart';

void main() {
  testWidgets('TaskLineApp mounts cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(const TaskLineApp());
    expect(find.byType(TaskLineApp), findsOneWidget);
  });
}
