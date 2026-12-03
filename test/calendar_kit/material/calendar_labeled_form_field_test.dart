/// A field of an entry's form under its label: where the label lies, its
/// style and colours, what a screen reader hears, and the box and text
/// style the form's fields draw in.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_harness.dart';

/// Pumps [field] alone under [testKitTheme].
Future<void> pumpField(WidgetTester tester, Widget field) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CalendarKitTheme(
          data: testKitTheme,
          child: Padding(padding: const EdgeInsets.all(16.0), child: field),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets("LF1 a labeled field shows its label above its field, 4 px in "
      "at its start and 2 above it, in the theme's small label style, bold, "
      "in the kit theme's field label colour, or its error colour where it "
      "shows a problem", (tester) async {
    const fieldKey = ValueKey<String>("field");
    for (final error in const <bool>[false, true]) {
      await pumpField(
        tester,
        CalendarLabeledFormField(
          label: "Title",
          error: error,
          child: const SizedBox(key: fieldKey, height: 42.0),
        ),
      );
      final label = tester.getRect(find.text("Title"));
      final field = tester.getRect(find.byKey(fieldKey));
      expect(label.left, field.left + 4.0, reason: "error $error");
      expect(label.bottom, field.top - 2.0, reason: "error $error");
      final style = tester.widget<Text>(find.text("Title")).style!;
      final small = Theme.of(tester.element(find.text("Title"))).textTheme;
      expect(style.fontSize, small.labelSmall!.fontSize, reason: "$error");
      expect(style.fontWeight, FontWeight.bold, reason: "error $error");
      expect(
        style.color,
        error ? testKitTheme.error : testKitTheme.fieldLabel,
        reason: "error $error",
      );
    }
  });

  testWidgets("LF2 a screen reader hears the label and the text field under "
      "it as one node", (tester) async {
    final handle = tester.ensureSemantics();
    final controller = TextEditingController(text: "Review");
    addTearDown(controller.dispose);
    await pumpField(
      tester,
      CalendarLabeledFormField(
        label: "Title",
        child: TextField(controller: controller),
      ),
    );
    expect(
      tester.getSemantics(find.byType(TextField)),
      isSemantics(label: "Title", value: "Review", isTextField: true),
    );
    handle.dispose();
  });

  test("LF3 a field's box is filled with the kit theme's surface colour, "
      "rounded by 8, of a 1 px border in its field outline colour, its "
      "primary colour while focused and its error colour while it shows a "
      "message, its content 9 px in at its sides and 11 at its top and "
      "bottom, a dropdown's 9 at every side; its message and helper 12 px "
      "high in the error and field label colours, and its text the medium "
      "body style in the field text colour, or the disabled one", () {
    final box = CalendarLabeledFormField.decorationThemeOf(testKitTheme);
    OutlineInputBorder edge(Color color) {
      return OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(8.0)),
        borderSide: BorderSide(color: color),
      );
    }

    expect(box.filled, isTrue);
    expect(box.isDense, isTrue);
    expect(box.fillColor, testKitTheme.surface);
    expect(box.border, edge(testKitTheme.fieldOutline));
    expect(box.enabledBorder, edge(testKitTheme.fieldOutline));
    expect(box.disabledBorder, edge(testKitTheme.fieldOutline));
    expect(box.focusedBorder, edge(testKitTheme.primary));
    expect(box.errorBorder, edge(testKitTheme.error));
    expect(box.focusedErrorBorder, edge(testKitTheme.error));
    expect(
      box.contentPadding,
      const EdgeInsets.symmetric(horizontal: 9.0, vertical: 11.0),
    );
    expect(
      CalendarLabeledFormField.dropdownContentPadding,
      const EdgeInsets.all(9.0),
    );
    expect(box.errorStyle!.color, testKitTheme.error);
    expect(box.errorStyle!.fontSize, 12.0);
    expect(box.helperStyle!.color, testKitTheme.fieldLabel);
    expect(box.helperStyle!.fontSize, 12.0);
    expect(box.hintStyle!.color, testKitTheme.fieldTextDisabled);

    // Sizes of their own, which a plain ThemeData's text theme lacks.
    const textTheme = TextTheme(
      bodyMedium: TextStyle(fontSize: 13.0),
      bodyLarge: TextStyle(fontSize: 17.0),
    );
    final enabled = CalendarLabeledFormField.inputStyleOf(
      testKitTheme,
      textTheme,
    );
    expect(enabled.fontSize, 13.0);
    expect(enabled.color, testKitTheme.fieldText);
    expect(
      CalendarLabeledFormField.inputStyleOf(
        testKitTheme,
        textTheme,
        enabled: false,
      ).color,
      testKitTheme.fieldTextDisabled,
    );
  });
}
