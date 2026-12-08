/// The kit's styled entries: the shape of a block and a chip, a card's
/// strips, the parts of an entry's style each draws in each view, the
/// styles they keep per calendar theme and drop at a hot reload, the
/// calendar theme's colours under a kit theme of others, a card's height
/// as Agenda predicts it, its menu, the builders bundle's equality, and
/// the card's kit theme read through its cache.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_kit_entry_builders.dart'
    show itemCardStartsAtKey;
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_harness.dart';

const String title = "Review";

CalendarShownEntry<String> shownTask() {
  return CalendarShownEntry<String>(
    note("item-1", title, at(9), at(10)),
    pending: false,
  );
}

const CalendarKitEntryStyle noteStyle = CalendarKitEntryStyle(edge: noteColor);

CalendarBlockDetails blockDetails({
  bool detailed = false,
  bool cutAtStart = false,
  bool cutAtEnd = false,
  bool continuesBefore = false,
  bool continuesAfter = false,
}) {
  return CalendarBlockDetails(
    detailed: detailed,
    tall: true,
    cutAtStart: cutAtStart,
    cutAtEnd: cutAtEnd,
    continuesBefore: continuesBefore,
    continuesAfter: continuesAfter,
  );
}

Future<void> pumpEntry(WidgetTester tester, Widget entry) async {
  await tester.pumpWidget(
    MaterialApp(
      home: CalendarTheme(
        data: CalendarThemeData.builtIn,
        child: Center(
          child: SizedBox(width: 160.0, height: 60.0, child: entry),
        ),
      ),
    ),
  );
}

BorderRadiusGeometry? radiusIn(WidgetTester tester, Finder entry) {
  return tester
      .widget<ClipRRect>(
        find.descendant(of: entry, matching: find.byType(ClipRRect)),
      )
      .borderRadius;
}

/// How far the title's left edge lies from [entry]'s.
double insetIn(WidgetTester tester, Finder entry) {
  return tester
          .getRect(find.descendant(of: entry, matching: find.text(title)))
          .left -
      tester.getRect(entry).left;
}

/// The edge, icon, tint and summaries of each of EB1's notes, each unlike
/// the others' and no tint like an edge.
const Map<String, Color> _edges = <String, Color>{
  "a": Color(0xFF7A1F1F),
  "b": Color(0xFF1F7A2E),
  "c": Color(0xFF2E1F7A),
};
const Map<String, IconData> _icons = <String, IconData>{
  "a": Icons.star,
  "b": Icons.flag,
  "c": Icons.bolt,
};
const Map<String, Color> _tints = <String, Color>{
  "a": Color(0xFFF7E3E3),
  "b": Color(0xFFE3F7E7),
  "c": Color(0xFFE7E3F7),
};
const Map<String, List<String>> _summaries = <String, List<String>>{
  "a": <String>["Alpha one", "Alpha two"],
  "b": <String>["Bravo one", "Bravo two"],
  "c": <String>["Charlie one", "Charlie two"],
};

/// The style of each of EB1's notes, by its id.
CalendarKitEntryStyle distinctStyleOf(CalendarEntry<String> entry) {
  final id = entry.id!;
  return CalendarKitEntryStyle(
    edge: _edges[id]!,
    icon: _icons[id],
    tint: _tints[id],
    summaries: _summaries[id]!,
  );
}

const CalendarKitEntryBuilders<String> distinctBuilders =
    CalendarKitEntryBuilders<String>(styleOf: distinctStyleOf);

/// A plain style of [noteColor] and no icon or summaries.
CalendarKitEntryStyle plainStyleOf(CalendarEntry<String> entry) {
  return noteStyle;
}

/// Whether some [BoxDecoration] under [entry] has a left [BorderSide] of
/// [edge].
bool hasLeftEdge(WidgetTester tester, Finder entry, Color edge) {
  return tester
      .widgetList<DecoratedBox>(
        find.descendant(of: entry, matching: find.byType(DecoratedBox)),
      )
      .any((box) {
        final decoration = box.decoration;
        if (decoration is! BoxDecoration) {
          return false;
        }
        final border = decoration.border;
        return border is Border && border.left.color == edge;
      });
}

/// Whether some [ColoredBox] under [entry] is of [colour].
bool hasColoredBox(WidgetTester tester, Finder entry, Color colour) {
  return tester
      .widgetList<ColoredBox>(
        find.descendant(of: entry, matching: find.byType(ColoredBox)),
      )
      .any((box) {
        return box.color == colour;
      });
}

/// Whether anything under [entry] draws [colour] as a [ColoredBox], a
/// [BoxDecoration]'s colour or a side of its border.
bool drawsColour(WidgetTester tester, Finder entry, Color colour) {
  if (hasColoredBox(tester, entry, colour)) {
    return true;
  }
  return tester
      .widgetList<DecoratedBox>(
        find.descendant(of: entry, matching: find.byType(DecoratedBox)),
      )
      .any((box) {
        final decoration = box.decoration;
        if (decoration is! BoxDecoration) {
          return false;
        }
        if (decoration.color == colour) {
          return true;
        }
        final border = decoration.border;
        return border is Border &&
            <BorderSide>[
              border.left,
              border.top,
              border.right,
              border.bottom,
            ].any((side) {
              return side.color == colour;
            });
      });
}

/// The [Icon]s of [icon] under [entry].
List<Icon> iconsIn(WidgetTester tester, Finder entry, IconData icon) {
  return tester
      .widgetList<Icon>(find.descendant(of: entry, matching: find.byIcon(icon)))
      .toList();
}

/// The text [text] under [entry].
Finder textIn(Finder entry, String text) {
  return find.descendant(of: entry, matching: find.text(text));
}

/// Lays the test out at [size], one logical pixel to a physical one.
void useSize(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

/// Pumps a calendar over [store] showing [view] alone, its clock Wednesday
/// at 9:00, its entries drawn by [builders].
Future<void> pumpView(
  WidgetTester tester,
  CalendarStore<String> store,
  CalendarViewKind view, {
  CalendarKitEntryBuilders<String> builders = distinctBuilders,
  bool editable = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      home: Scaffold(
        body: CalendarView<String>(
          store: store,
          views: <CalendarViewKind>[view],
          editable: editable,
          clock: () {
            return at(9);
          },
          blockBuilder: builders.block,
          chipBuilder: builders.chip,
          cardBuilder: builders.card,
          cardExtentOf: builders.cardExtent,
          onEditRequest: (details) {},
          onDeleteRequest: (details) {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The one widget of type [W] whose entry is [id].
Finder entryWidget<W extends Widget>(
  String id,
  CalendarShownEntry<String> Function(W widget) entryOf,
) {
  return find.byWidgetPredicate((widget) {
    return widget is W && entryOf(widget).id == id;
  }, description: "$W of $id");
}

Finder blockOf(String id) {
  return entryWidget<CalendarKitEntryBlock<String>>(id, (widget) {
    return widget.entry;
  });
}

Finder chipOf(String id) {
  return entryWidget<CalendarKitEntryChip<String>>(id, (widget) {
    return widget.entry;
  });
}

Finder cardOf(String id) {
  return entryWidget<CalendarKitEntryCard<String>>(id, (widget) {
    return widget.entry;
  });
}

/// EB1's notes: "a" on Wednesday and "b" on Thursday, each 9:00 to 11:00,
/// and "c" all day on Wednesday.
MemoryCalendarStore<String> threeNotes() {
  final store = MemoryCalendarStore<String>(
    entries: <CalendarEntry<String>>[
      note("a", "Alpha", at(9), at(11)),
      note("b", "Bravo", DateTime(2026, 4, 23, 9), DateTime(2026, 4, 23, 11)),
      note("c", "Charlie", wednesday, DateTime(2026, 4, 23), isAllDay: true),
    ],
  );
  addTearDown(store.dispose);
  return store;
}

/// The English strings with labels of their own for the card's menu.
final class MenuWords extends DefaultCalendarKitLocalizations {
  const MenuWords();

  @override
  String get entryActionsLabel {
    return "Note actions";
  }

  @override
  String get editLabel {
    return "Change";
  }

  @override
  String get deleteLabel {
    return "Remove";
  }
}

class MenuWordsDelegate
    extends LocalizationsDelegate<CalendarKitLocalizations> {
  const MenuWordsDelegate(this.words);

  final MenuWords words;

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CalendarKitLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarKitLocalizations>(words);
  }

  @override
  bool shouldReload(MenuWordsDelegate old) {
    return false;
  }
}

/// A card of [shownTask] with an Edit, under [words] where given, 300 wide.
Widget cardApp({MenuWords? words, CalendarKitThemeData? kitTheme}) {
  Widget card = CalendarKitEntryCard<String>(
    entry: shownTask(),
    style: const CalendarKitEntryStyle(edge: noteColor, icon: Icons.star),
    onEdit: () {},
    onDelete: () {},
  );
  if (kitTheme != null) {
    card = CalendarKitTheme(data: kitTheme, child: card);
  }
  return MaterialApp(
    theme: ThemeData(splashFactory: NoSplash.splashFactory),
    localizationsDelegates: <LocalizationsDelegate<Object?>>[
      DefaultMaterialLocalizations.delegate,
      DefaultWidgetsLocalizations.delegate,
      if (words != null) MenuWordsDelegate(words),
    ],
    home: Scaffold(
      body: UnconstrainedBox(child: SizedBox(width: 300.0, child: card)),
    ),
  );
}

/// The card's menu button.
PopupMenuButton<Object?> menuOf(WidgetTester tester, [Finder? card]) {
  return tester.widget<PopupMenuButton<Object?>>(
    find.descendant(
      of: card ?? find.byType(CalendarKitEntryCard<String>),
      matching: find.byWidgetPredicate((widget) {
        return widget is PopupMenuButton;
      }),
    ),
  );
}

void main() {
  const radius = Radius.circular(4.0);

  testWidgets("ES1 a block is rounded as a chip is, square at each end the "
      "item continues past or the hours cut", (tester) async {
    final cases = <(CalendarBlockDetails, BorderRadius)>[
      (blockDetails(), const BorderRadius.all(radius)),
      (
        blockDetails(continuesBefore: true),
        const BorderRadius.vertical(bottom: radius),
      ),
      (
        blockDetails(continuesAfter: true),
        const BorderRadius.vertical(top: radius),
      ),
      (
        blockDetails(cutAtStart: true),
        const BorderRadius.vertical(bottom: radius),
      ),
      (blockDetails(cutAtEnd: true), const BorderRadius.vertical(top: radius)),
      (
        blockDetails(continuesBefore: true, continuesAfter: true),
        BorderRadius.zero,
      ),
      (
        blockDetails(detailed: true, cutAtStart: true, continuesAfter: true),
        BorderRadius.zero,
      ),
    ];
    for (final (details, expected) in cases) {
      await pumpEntry(
        tester,
        CalendarKitEntryBlock<String>(
          entry: shownTask(),
          style: noteStyle,
          details: details,
        ),
      );
      expect(
        radiusIn(tester, find.byType(CalendarKitEntryBlock<String>)),
        expected,
        reason: "$details",
      );
    }

    await pumpEntry(
      tester,
      CalendarKitEntryChip<String>(
        entry: shownTask(),
        style: noteStyle,
        details: const CalendarChipDetails(
          card: false,
          continuesBefore: false,
          continuesAfter: false,
        ),
      ),
    );
    expect(
      radiusIn(tester, find.byType(CalendarKitEntryChip<String>)),
      const BorderRadius.horizontal(left: radius, right: radius),
    );
  });

  testWidgets("ES2 a block's title sits as far past its edge as a chip's", (
    tester,
  ) async {
    await pumpEntry(
      tester,
      CalendarKitEntryChip<String>(
        entry: shownTask(),
        style: noteStyle,
        details: const CalendarChipDetails(
          card: false,
          continuesBefore: false,
          continuesAfter: false,
        ),
      ),
    );
    final chipInset = insetIn(
      tester,
      find.byType(CalendarKitEntryChip<String>),
    );
    expect(chipInset, 8.0);

    for (final detailed in <bool>[false, true]) {
      await pumpEntry(
        tester,
        CalendarKitEntryBlock<String>(
          entry: shownTask(),
          style: noteStyle,
          details: blockDetails(detailed: detailed),
        ),
      );
      expect(
        insetIn(tester, find.byType(CalendarKitEntryBlock<String>)),
        chipInset,
        reason: detailed ? "detailed" : "compact",
      );
    }
  });

  testWidgets("L26 a pending card's progress indicator stays 8 px down its "
      "title row under a strip stating its start", (tester) async {
    final item = note(
      "early",
      "Early",
      DateTime(2026, 4, 22, 7),
      DateTime(2026, 4, 22, 9),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300.0,
            child: CalendarTheme(
              data: CalendarThemeData.builtIn,
              child: CalendarKitEntryCard<String>(
                entry: CalendarShownEntry<String>(item, pending: true),
                style: noteStyle,
                onEdit: null,
                onDelete: null,
                startsAt: "07:00",
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getRect(find.byType(CalendarActivityIndicator)).top,
      tester.getRect(find.byKey(itemCardStartsAtKey("early"))).bottom + 8.0,
    );
  });

  testWidgets("L27 a card's strip keeps its height at twice the text size", (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final item = note(
      "early",
      "Early",
      DateTime(2026, 4, 22, 7),
      DateTime(2026, 4, 22, 9),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300.0,
            child: CalendarTheme(
              data: CalendarThemeData.builtIn,
              child: CalendarKitEntryCard<String>(
                entry: CalendarShownEntry<String>(item, pending: false),
                style: noteStyle,
                onEdit: null,
                onDelete: null,
                startsAt: "07:00",
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byKey(itemCardStartsAtKey("early"))).height,
      CalendarKitEntryCard.stripHeight,
    );
  });

  testWidgets("EB1 each view's entries draw the parts of their style their "
      "form draws, and no other: a block its edge and its summaries, the "
      "first alone where compact, a chip its edge and in its card form its "
      "icon, a card its icon and its summaries", (tester) async {
    final store = threeNotes();

    // Week, every slot in view.
    useSize(tester, const Size(800.0, 2000.0));
    await pumpView(tester, store, CalendarViewKind.week);
    for (final id in <String>["a", "b"]) {
      final block = blockOf(id);
      expect(block, findsOneWidget, reason: id);
      expect(
        tester.widget<CalendarKitEntryBlock<String>>(block).details.tall,
        isTrue,
        reason: id,
      );
      expect(
        tester.widget<CalendarKitEntryBlock<String>>(block).details.detailed,
        isFalse,
        reason: id,
      );
      expect(hasLeftEdge(tester, block, _edges[id]!), isTrue, reason: id);
      expect(textIn(block, _summaries[id]![0]), findsOneWidget, reason: id);
      expect(textIn(block, _summaries[id]![1]), findsNothing, reason: id);
      expect(iconsIn(tester, block, _icons[id]!), isEmpty, reason: id);
    }
    final strip = chipOf("c");
    expect(strip, findsOneWidget);
    expect(
      tester.widget<CalendarKitEntryChip<String>>(strip).details.card,
      isFalse,
    );
    expect(hasColoredBox(tester, strip, _edges["c"]!), isTrue);
    expect(iconsIn(tester, strip, _icons["c"]!), isEmpty);
    for (final summary in _summaries["c"]!) {
      expect(textIn(strip, summary), findsNothing);
    }

    // Day, of Wednesday.
    await pumpView(tester, store, CalendarViewKind.day);
    final detailed = blockOf("a");
    expect(detailed, findsOneWidget);
    expect(
      tester.widget<CalendarKitEntryBlock<String>>(detailed).details.detailed,
      isTrue,
    );
    expect(hasLeftEdge(tester, detailed, _edges["a"]!), isTrue);
    for (final summary in _summaries["a"]!) {
      expect(textIn(detailed, summary), findsOneWidget);
    }
    expect(iconsIn(tester, detailed, _icons["a"]!), isEmpty);

    // Month, at the default surface and at one large enough for cards.
    for (final (size, card) in <(Size, bool)>[
      (const Size(800.0, 600.0), false),
      (const Size(1200.0, 1600.0), true),
    ]) {
      useSize(tester, size);
      await pumpView(tester, store, CalendarViewKind.month);
      final chips = find.byType(CalendarKitEntryChip<String>);
      // Setup sanity: each note's chip shows.
      expect(
        <String>{
          for (final chip in tester.widgetList<CalendarKitEntryChip<String>>(
            chips,
          ))
            chip.entry.id,
        },
        <String>{"a", "b", "c"},
        reason: "$size",
      );
      for (final id in <String>["a", "b", "c"]) {
        final chip = chipOf(id);
        for (final element in chip.evaluate()) {
          final widget = element.widget as CalendarKitEntryChip<String>;
          expect(widget.details.card, card, reason: "$id at $size");
        }
        expect(
          hasColoredBox(tester, chip.first, _edges[id]!),
          isTrue,
          reason: "$id at $size",
        );
        final icons = iconsIn(tester, chip.first, _icons[id]!);
        if (card) {
          expect(icons, hasLength(1), reason: "$id at $size");
          expect(icons.single.color, _edges[id], reason: "$id at $size");
        } else {
          expect(icons, isEmpty, reason: "$id at $size");
        }
        for (final summary in _summaries[id]!) {
          expect(
            textIn(chip.first, summary),
            findsNothing,
            reason: "$id at $size",
          );
        }
      }
    }

    // Agenda.
    useSize(tester, const Size(800.0, 600.0));
    await pumpView(tester, store, CalendarViewKind.agenda);
    final shown = <String>[
      for (final card in tester.widgetList<CalendarKitEntryCard<String>>(
        find.byType(CalendarKitEntryCard<String>),
      ))
        card.entry.id,
    ];
    // Setup sanity: Wednesday's two notes show as cards.
    expect(shown, containsAll(<String>["a", "c"]));
    for (final id in shown) {
      final card = cardOf(id);
      final icons = iconsIn(tester, card, _icons[id]!);
      expect(icons, hasLength(1), reason: id);
      expect(icons.single.color, _edges[id], reason: id);
      expect(
        textIn(card, _summaries[id]!.join(", ")),
        findsOneWidget,
        reason: id,
      );
      expect(drawsColour(tester, card, _edges[id]!), isFalse, reason: id);
    }
  });

  testWidgets("EB2 entries under one calendar theme share their prepared "
      "styles: two blocks' titles one TextStyle, and the card's menu icon "
      "the same widget across a rebuild that mounts nothing, a new one for "
      "another label", (tester) async {
    Widget blocks() {
      return MaterialApp(
        home: CalendarTheme(
          data: CalendarThemeData.builtIn,
          child: Column(
            children: <Widget>[
              for (final id in <String>["one", "two"])
                SizedBox(
                  width: 160.0,
                  height: 60.0,
                  child: CalendarKitEntryBlock<String>(
                    entry: CalendarShownEntry<String>(
                      note(id, "Title $id", at(9), at(10)),
                      pending: false,
                    ),
                    style: noteStyle,
                    details: blockDetails(),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    await tester.pumpWidget(blocks());
    TextStyle titleStyle(String id) {
      return tester.widget<Text>(find.text("Title $id")).style!;
    }

    expect(identical(titleStyle("one"), titleStyle("two")), isTrue);

    await tester.pumpWidget(cardApp());
    final card = tester.element(find.byType(CalendarKitEntryCard<String>));
    final icon = menuOf(tester).icon;
    await tester.pumpWidget(cardApp());
    // Setup sanity: the rebuild mounted nothing.
    expect(
      identical(
        tester.element(find.byType(CalendarKitEntryCard<String>)),
        card,
      ),
      isTrue,
    );
    expect(identical(menuOf(tester).icon, icon), isTrue);

    await tester.pumpWidget(cardApp(words: const MenuWords()));
    final relabelled = menuOf(tester).icon! as Icon;
    expect(identical(relabelled, icon), isFalse);
    expect(relabelled.semanticLabel, "Note actions");
  });

  testWidgets("EB3 after a hot reload a block's title style is a new object", (
    tester,
  ) async {
    await pumpEntry(
      tester,
      CalendarKitEntryBlock<String>(
        entry: shownTask(),
        style: noteStyle,
        details: blockDetails(),
      ),
    );
    final before = tester.widget<Text>(find.text(title)).style!;
    final reassembled = tester.binding.reassembleApplication();
    await tester.pump();
    await reassembled;
    final after = tester.widget<Text>(find.text(title)).style!;
    expect(after, before);
    expect(identical(after, before), isFalse);
  });

  testWidgets("EB4 under a kit theme of other colours the entries draw the "
      "calendar theme's: a null tint the edge at 14% over its surface, the "
      "title its text; a given tint as given; a card of no icon keeps its "
      "title at the icon's indent, and a card-form chip of no icon starts "
      "its times where its title starts", (tester) async {
    const calendar = CalendarThemeData.builtIn;
    // Setup sanity: the kit theme's surface and text are not the calendar
    // theme's.
    expect(testKitTheme.surface, isNot(calendar.surface));
    expect(testKitTheme.text, isNot(calendar.text));
    Future<void> pumpUnderKitTheme(Widget entry, {double height = 60.0}) {
      return tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: CalendarKitTheme(
            data: testKitTheme,
            child: CalendarTheme(
              data: calendar,
              child: Scaffold(
                body: UnconstrainedBox(
                  child: SizedBox(width: 300.0, height: height, child: entry),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Color? blockFill() {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(CalendarKitEntryBlock<String>),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return (box.decoration as BoxDecoration).color;
    }

    await pumpUnderKitTheme(
      CalendarKitEntryBlock<String>(
        entry: shownTask(),
        style: noteStyle,
        details: blockDetails(),
      ),
    );
    expect(
      blockFill(),
      Color.alphaBlend(noteColor.withValues(alpha: 0.14), calendar.surface),
    );
    expect(
      blockFill(),
      isNot(
        Color.alphaBlend(
          noteColor.withValues(alpha: 0.14),
          testKitTheme.surface,
        ),
      ),
    );
    expect(tester.widget<Text>(find.text(title)).style!.color, calendar.text);

    const tint = Color(0xFFEEDDCC);
    await pumpUnderKitTheme(
      CalendarKitEntryBlock<String>(
        entry: shownTask(),
        style: const CalendarKitEntryStyle(edge: noteColor, tint: tint),
        details: blockDetails(),
      ),
    );
    expect(blockFill(), tint);

    await pumpUnderKitTheme(
      CalendarKitEntryCard<String>(entry: shownTask(), style: noteStyle),
      height: 54.0,
    );
    final card = tester.getRect(find.byType(CalendarKitEntryCard<String>));
    expect(tester.getRect(find.text(title)).left - card.left, 8.0 + 26.0);

    await pumpUnderKitTheme(
      CalendarKitEntryChip<String>(
        entry: shownTask(),
        style: noteStyle,
        details: const CalendarChipDetails(
          card: true,
          continuesBefore: false,
          continuesAfter: false,
        ),
      ),
    );
    final chip = find.byType(CalendarKitEntryChip<String>);
    expect(
      find.descendant(of: chip, matching: find.byType(Icon)),
      findsNothing,
    );
    expect(
      tester
          .getRect(
            find.descendant(of: chip, matching: find.text("09:00-10:00")),
          )
          .left,
      tester
          .getRect(find.descendant(of: chip, matching: find.text(title)))
          .left,
    );
  });

  testWidgets("EB5 a card's predicted height is its height at a text scale "
      "of 1, 50 with no summaries and 70 with some, its summary line laid "
      "out at the rounded height of one line of the text around it", (
    tester,
  ) async {
    const plain = CalendarKitEntryStyle(edge: noteColor);
    // Two summaries whose joined line, "One, Two", fits the card's 250 px
    // line at a text scale of 1.5, so no case wraps it.
    const summed = CalendarKitEntryStyle(
      edge: noteColor,
      summaries: <String>["One", "Two"],
    );
    expect(CalendarKitEntryCard.extentOf(plain), 50.0);
    expect(CalendarKitEntryCard.extentOf(summed), 70.0);

    /// Pumps the card of [style] 300 wide with an unbounded height, as the
    /// body of a scaffold, under what [around] puts above it.
    Future<void> pumpCard(
      CalendarKitEntryStyle style, {
      Widget Function(BuildContext context, Widget card)? around,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: Scaffold(
            body: UnconstrainedBox(
              child: SizedBox(
                width: 300.0,
                child: Builder(
                  builder: (context) {
                    final Widget card = CalendarKitEntryCard<String>(
                      entry: shownTask(),
                      style: style,
                    );
                    return around == null ? card : around(context, card);
                  },
                ),
              ),
            ),
          ),
        ),
      );
    }

    double cardHeight() {
      return tester.getSize(find.byType(CalendarKitEntryCard<String>)).height;
    }

    double summaryHeight() {
      return tester.getSize(find.text("One, Two")).height;
    }

    for (final style in <CalendarKitEntryStyle>[plain, summed]) {
      await pumpCard(style);
      // Setup sanity: the title takes one line.
      expect(tester.getSize(find.text(title)).height, 20.0);
      expect(
        cardHeight(),
        closeTo(CalendarKitEntryCard.extentOf(style), 0.005),
        reason: "${style.summaries}",
      );
    }

    // A text scale of 1.5 lays the summary line out at 21 px times 1.43,
    // rounded, while the title still fits its row.
    await pumpCard(
      summed,
      around: (context, card) {
        return MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: card,
        );
      },
    );
    // Setup sanity: the summary line takes one line.
    expect(summaryHeight(), 30.0);
    expect(cardHeight(), closeTo(80.0, 0.005));

    // A text height of 2.0 around the card lays its summary line out at
    // 14 px times 2.0.
    await pumpCard(
      summed,
      around: (context, card) {
        return DefaultTextStyle.merge(
          style: const TextStyle(height: 2.0),
          child: card,
        );
      },
    );
    expect(summaryHeight(), 28.0);
    expect(cardHeight(), closeTo(50.0 + 14.0 * 2.0, 0.005));
  });

  testWidgets("EB6 the card's menu runs the kit theme's quick motion, reads "
      "the strings' Edit and Delete, and is heard by their actions label, "
      "with no tooltip", (tester) async {
    const quick = AnimationStyle(
      duration: Duration(milliseconds: 123),
      reverseDuration: Duration(milliseconds: 124),
      curve: Curves.easeIn,
    );
    await tester.pumpWidget(
      cardApp(
        words: const MenuWords(),
        kitTheme: testKitTheme.copyWith(quickMotion: quick),
      ),
    );
    final menu = menuOf(tester);
    expect(menu.popUpAnimationStyle, quick);
    expect(menu.tooltip, "");
    expect(find.bySemanticsLabel("Note actions"), findsOneWidget);
    await tester.tap(find.bySemanticsLabel("Note actions"));
    await tester.pumpAndSettle();
    expect(find.text("Change"), findsOneWidget);
    expect(find.text("Remove"), findsOneWidget);
    expect(find.text("Edit"), findsNothing);
    expect(find.text("Delete"), findsNothing);
  });

  test("EB7 two tear-offs of one bundle's builder compare equal, and bundles "
      "of one style function compare equal", () {
    const bundle = distinctBuilders;
    final CalendarBlockBuilder<String> first = bundle.block;
    final CalendarBlockBuilder<String> second = bundle.block;
    expect(first, second);
    expect(
      CalendarKitEntryBuilders<String>(styleOf: distinctStyleOf),
      CalendarKitEntryBuilders<String>(styleOf: distinctStyleOf),
    );
    expect(
      CalendarKitEntryBuilders<String>(styleOf: distinctStyleOf).hashCode,
      CalendarKitEntryBuilders<String>(styleOf: distinctStyleOf).hashCode,
    );
    expect(
      CalendarKitEntryBuilders<String>(styleOf: distinctStyleOf),
      isNot(CalendarKitEntryBuilders<String>(styleOf: plainStyleOf)),
    );
  });

  testWidgets("EB8 with no kit theme above, Agenda's cards share one quick "
      "motion of the theme the cache keeps, which goes off where the "
      "platform asks for no animations and is made anew at a hot reload", (
    tester,
  ) async {
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        note("first", "First", at(9), at(10)),
        note("second", "Second", at(11), at(12)),
      ],
    );
    addTearDown(store.dispose);
    var animations = true;
    late StateSetter setAnimations;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: StatefulBuilder(
          builder: (context, setState) {
            setAnimations = setState;
            return MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: !animations),
              child: Scaffold(
                body: CalendarView<String>(
                  store: store,
                  views: const <CalendarViewKind>[CalendarViewKind.agenda],
                  editable: true,
                  clock: () {
                    return at(8);
                  },
                  cardBuilder: distinctBuildersFor.card,
                  cardExtentOf: distinctBuildersFor.cardExtent,
                  onEditRequest: (details) {},
                  onDeleteRequest: (details) {},
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    List<AnimationStyle?> motions() {
      return <AnimationStyle?>[
        for (final id in <String>["first", "second"])
          menuOf(tester, cardOf(id)).popUpAnimationStyle,
      ];
    }

    final first = motions();
    expect(identical(first[0], first[1]), isTrue);
    expect(
      first[0],
      CalendarKitTheme.of(tester.element(cardOf("first"))).quickMotion,
    );

    setAnimations(() {
      animations = false;
    });
    await tester.pump();
    for (final motion in motions()) {
      expect(motion, AnimationStyle.noAnimation);
    }

    setAnimations(() {
      animations = true;
    });
    await tester.pump();
    final reassembled = tester.binding.reassembleApplication();
    await tester.pump();
    await reassembled;
    final reloaded = motions();
    expect(identical(reloaded[0], reloaded[1]), isTrue);
    expect(identical(reloaded[0], first[0]), isFalse);
    expect(reloaded[0], first[0]);
  });

  testWidgets("EB9 the entries take the calendar theme's tint and pending "
      "opacities: a null tint is the edge at its tint opacity over its "
      "surface, and a pending block, bar or card draws at its pending "
      "opacity, the block beside a progress indicator and the card with its "
      "menu disabled", (tester) async {
    final calendar = CalendarThemeData.builtIn.copyWith(
      entryTintOpacity: 0.3,
      pendingEntryOpacity: 0.25,
    );
    final fill = Color.alphaBlend(
      noteColor.withValues(alpha: 0.3),
      calendar.surface,
    );
    Future<void> pumpUnder(Widget entry, {double height = 60.0}) {
      return tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: CalendarTheme(
            data: calendar,
            child: Scaffold(
              body: UnconstrainedBox(
                child: SizedBox(width: 300.0, height: height, child: entry),
              ),
            ),
          ),
        ),
      );
    }

    CalendarShownEntry<String> shown({required bool pending}) {
      return CalendarShownEntry<String>(
        note("item-1", title, at(9), at(10)),
        pending: pending,
      );
    }

    List<double> opacitiesIn(Finder entry) {
      return tester
          .widgetList<Opacity>(
            find.descendant(of: entry, matching: find.byType(Opacity)),
          )
          .map((widget) {
            return widget.opacity;
          })
          .toList();
    }

    Finder indicatorIn(Finder entry) {
      return find.descendant(
        of: entry,
        matching: find.byType(CalendarActivityIndicator),
      );
    }

    final block = find.byType(CalendarKitEntryBlock<String>);
    for (final pending in <bool>[false, true]) {
      await pumpUnder(
        CalendarKitEntryBlock<String>(
          entry: shown(pending: pending),
          style: noteStyle,
          details: blockDetails(),
        ),
      );
      expect(drawsColour(tester, block, fill), isTrue);
      expect(opacitiesIn(block), pending ? <double>[0.25] : isEmpty);
      expect(indicatorIn(block), pending ? findsOneWidget : findsNothing);
    }

    final chip = find.byType(CalendarKitEntryChip<String>);
    for (final pending in <bool>[false, true]) {
      await pumpUnder(
        CalendarKitEntryChip<String>(
          entry: shown(pending: pending),
          style: noteStyle,
          details: const CalendarChipDetails(
            card: false,
            continuesBefore: false,
            continuesAfter: false,
          ),
        ),
        height: 24.0,
      );
      expect(hasColoredBox(tester, chip, fill), isTrue);
      expect(opacitiesIn(chip), pending ? <double>[0.25] : isEmpty);
    }

    final card = find.byType(CalendarKitEntryCard<String>);
    for (final pending in <bool>[false, true]) {
      await pumpUnder(
        CalendarKitEntryCard<String>(
          entry: shown(pending: pending),
          style: noteStyle,
          onEdit: () {},
          onDelete: () {},
        ),
        height: 54.0,
      );
      expect(drawsColour(tester, card, fill), isTrue);
      expect(opacitiesIn(card), pending ? <double>[0.25] : isEmpty);
      expect(menuOf(tester).enabled, !pending);
    }
  });

  testWidgets("EB10 a block draws the calendar theme's before-hours arrow at "
      "its top where the hours cut its start and its after-hours arrow at "
      "its bottom where they cut its end, and no arrow at an end they do not "
      "cut", (tester) async {
    const calendar = CalendarThemeData.builtIn;
    // Setup sanity: the two arrows are told apart.
    expect(calendar.beforeHoursIcon, isNot(calendar.afterHoursIcon));
    final block = find.byType(CalendarKitEntryBlock<String>);
    Future<void> pumpCut({required bool start, required bool end}) {
      return pumpEntry(
        tester,
        CalendarKitEntryBlock<String>(
          entry: shownTask(),
          style: noteStyle,
          details: blockDetails(cutAtStart: start, cutAtEnd: end),
        ),
      );
    }

    int arrows(IconData icon) {
      return iconsIn(tester, block, icon).length;
    }

    await pumpCut(start: false, end: false);
    expect(arrows(calendar.beforeHoursIcon), 0);
    expect(arrows(calendar.afterHoursIcon), 0);

    await pumpCut(start: true, end: false);
    expect(arrows(calendar.beforeHoursIcon), 1);
    expect(arrows(calendar.afterHoursIcon), 0);

    await pumpCut(start: false, end: true);
    expect(arrows(calendar.beforeHoursIcon), 0);
    expect(arrows(calendar.afterHoursIcon), 1);

    await pumpCut(start: true, end: true);
    final box = tester.getRect(block);
    expect(tester.getRect(find.byIcon(calendar.beforeHoursIcon)).top, box.top);
    expect(
      tester.getRect(find.byIcon(calendar.afterHoursIcon)).bottom,
      box.bottom,
    );
  });

  testWidgets("EB11 a detailed block paints its first line, clipped where "
      "the block is shorter, and each summary line under it while the lines "
      "down to its bottom fit whole", (tester) async {
    const style = CalendarKitEntryStyle(
      edge: noteColor,
      summaries: <String>["One", "Two"],
    );
    final block = find.byType(CalendarKitEntryBlock<String>);
    Future<void> pumpAt(double height) {
      return tester.pumpWidget(
        MaterialApp(
          home: CalendarTheme(
            data: CalendarThemeData.builtIn,
            child: Center(
              child: SizedBox(
                width: 300.0,
                height: height,
                child: CalendarKitEntryBlock<String>(
                  entry: shownTask(),
                  style: style,
                  details: blockDetails(detailed: true),
                ),
              ),
            ),
          ),
        ),
      );
    }

    /// The paragraphs the block's lines paint: the title and its times on
    /// the first line, then one per summary line.
    Matcher paragraphs(int count) {
      return paintsExactlyCountTimes(#drawParagraph, count);
    }

    // The lines' padding is 3 px above and below.
    const padding = 6.0;
    await pumpAt(400.0);
    final first = tester
        .getSize(find.descendant(of: block, matching: find.byType(Wrap)))
        .height;
    final line = tester.getSize(textIn(block, "One")).height;
    expect(find.byType(Flow), paragraphs(4));

    await pumpAt(padding + first + line * 1.5);
    expect(find.byType(Flow), paragraphs(3));

    await pumpAt(padding + first + line * 0.5);
    expect(find.byType(Flow), paragraphs(2));

    await pumpAt(padding + first * 0.5);
    expect(find.byType(Flow), paragraphs(2));
  });

  testWidgets("EB12 each styled block, chip and card draws the calendar "
      "theme's repeat icon for an occurrence, heard on the node around it as "
      "its title marked as repeating, and none for a plain entry", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    const containerKey = ValueKey<String>("container");
    const repeat = IconData(0xe103, fontFamily: "MaterialIcons");
    Future<void> pump(Widget part, {double width = 200.0}) {
      return tester.pumpWidget(
        MaterialApp(
          home: CalendarTheme(
            data: CalendarThemeData.builtIn.copyWith(repeatIcon: repeat),
            child: Center(
              child: SizedBox(
                width: width,
                height: 80.0,
                child: Semantics(
                  key: containerKey,
                  container: true,
                  child: part,
                ),
              ),
            ),
          ),
        ),
      );
    }

    List<IconData?> iconsUnder() {
      return tester
          .widgetList<Icon>(
            find.descendant(
              of: find.byKey(containerKey),
              matching: find.byType(Icon),
            ),
          )
          .map((icon) {
            return icon.icon;
          })
          .toList();
    }

    for (final MapEntry(key: name, value: part) in styledParts.entries) {
      // A box narrower than the mark clips it, as it clips any title; the
      // card's row of its icon column and menu is wider than such a box
      // whatever its title.
      if (name != "card") {
        await pump(part(shownStandup(occurrence: true)), width: 20.0);
        expect(tester.takeException(), isNull, reason: name);
      }
      await pump(part(shownStandup(occurrence: true)));
      expect(iconsUnder(), <IconData>[repeat], reason: name);
      expect(
        find.bySemanticsLabel(RegExp(r"^Standup, repeats")),
        findsOneWidget,
        reason: name,
      );
      expect(
        tester.getSemantics(find.byKey(containerKey)).label,
        startsWith("Standup, repeats"),
        reason: name,
      );

      await pump(part(shownStandup(occurrence: false)));
      expect(iconsUnder(), isEmpty, reason: name);
      expect(
        tester.getSemantics(find.byKey(containerKey)).label,
        startsWith("Standup"),
        reason: name,
      );
      expect(find.bySemanticsLabel(RegExp("repeats")), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets("EB13 a plain entry's compact block and chip read no calendar "
      "strings, so new ones rebuild neither, while an occurrence's styled "
      "block, chip and card are heard in the new strings' words", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Future<void> pump(Widget part, CalendarLocalizations words) {
      return tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: <LocalizationsDelegate<Object?>>[
            CalendarWordsDelegate(words),
          ],
          home: CalendarTheme(
            data: CalendarThemeData.builtIn,
            child: Center(
              child: SizedBox(width: 200.0, height: 80.0, child: part),
            ),
          ),
        ),
      );
    }

    // Whether the element of [part] builds again when the same widget is
    // pumped under new strings: an element depending on the calendar's
    // strings does, and an identical widget alone rebuilds no element.
    Future<bool> rebuiltOnNewWords(Widget part) async {
      await pump(part, const RepeatWords("recurs"));
      var rebuilt = false;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        rebuilt = rebuilt || identical(element.widget, part);
      };
      try {
        await pump(part, const RepeatWords("again"));
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      return rebuilt;
    }

    for (final MapEntry(key: name, value: build) in styledParts.entries) {
      final plain = build(shownStandup(occurrence: false));
      switch (name) {
        case "compact block" || "chip":
          expect(await rebuiltOnNewWords(plain), isFalse, reason: name);
        case "detailed block" || "chip card":
          // These write the entry's times in the calendar's strings, so
          // they show new strings reach the parts that read them.
          expect(await rebuiltOnNewWords(plain), isTrue, reason: name);
        case "card":
        // The card reads the kit's strings in every build, from the same
        // Localizations, so new strings rebuild it whatever it reads.
      }

      final occurrence = build(shownStandup(occurrence: true));
      await pump(occurrence, const RepeatWords("recurs"));
      expect(
        find.bySemanticsLabel(RegExp(r"^Standup, recurs")),
        findsOneWidget,
        reason: name,
      );
      await pump(occurrence, const RepeatWords("again"));
      expect(
        find.bySemanticsLabel(RegExp(r"^Standup, again")),
        findsOneWidget,
        reason: name,
      );
    }
    semantics.dispose();
  });
}

/// The entry "Standup" from 9 to 10 on [wednesday]: the occurrence of the
/// series "standup" on that day where [occurrence], else a plain entry.
CalendarShownEntry<String> shownStandup({required bool occurrence}) {
  return CalendarShownEntry<String>(
    CalendarEntry<String>(
      id: occurrence ? "standup@2026-04-22" : "standup",
      start: at(9),
      end: at(10),
      title: "Standup",
      color: noteColor,
      payload: "Standup",
      occurrenceKey: occurrence
          ? CalendarOccurrenceKey(seriesId: "standup", date: wednesday)
          : null,
    ),
    pending: false,
  );
}

/// Each styled part of an entry in [noteStyle], by name: a compact and a
/// detailed block, a chip and a chip's card form, and an Agenda card.
final Map<String, Widget Function(CalendarShownEntry<String>)> styledParts =
    <String, Widget Function(CalendarShownEntry<String>)>{
      "compact block": (entry) {
        return CalendarKitEntryBlock<String>(
          entry: entry,
          style: noteStyle,
          details: blockDetails(),
        );
      },
      "detailed block": (entry) {
        return CalendarKitEntryBlock<String>(
          entry: entry,
          style: noteStyle,
          details: blockDetails(detailed: true),
        );
      },
      "chip": (entry) {
        return CalendarKitEntryChip<String>(
          entry: entry,
          style: noteStyle,
          details: const CalendarChipDetails(
            card: false,
            continuesBefore: false,
            continuesAfter: false,
          ),
        );
      },
      "chip card": (entry) {
        return CalendarKitEntryChip<String>(
          entry: entry,
          style: noteStyle,
          details: const CalendarChipDetails(
            card: true,
            continuesBefore: false,
            continuesAfter: false,
          ),
        );
      },
      "card": (entry) {
        return CalendarKitEntryCard<String>(entry: entry, style: noteStyle);
      },
    };

/// The calendar's English strings, an occurrence's title heard with
/// [suffix] after it.
final class RepeatWords extends DefaultCalendarLocalizations {
  const RepeatWords(this.suffix);

  final String suffix;

  @override
  String repeatingEntryLabel(String label) {
    return "$label, $suffix";
  }
}

/// Loads [words] as the calendar's strings, again whenever they change.
class CalendarWordsDelegate
    extends LocalizationsDelegate<CalendarLocalizations> {
  const CalendarWordsDelegate(this.words);

  final CalendarLocalizations words;

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CalendarLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarLocalizations>(words);
  }

  @override
  bool shouldReload(CalendarWordsDelegate old) {
    return !identical(old.words, words);
  }
}

/// A plain-styled bundle for EB8's notes, whose ids EB1's styles lack.
const CalendarKitEntryBuilders<String> distinctBuildersFor =
    CalendarKitEntryBuilders<String>(styleOf: _iconStyleOf);

CalendarKitEntryStyle _iconStyleOf(CalendarEntry<String> entry) {
  return const CalendarKitEntryStyle(edge: noteColor, icon: Icons.star);
}
