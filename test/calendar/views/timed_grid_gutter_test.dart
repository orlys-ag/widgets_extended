/// The timed grid's hour gutter: the width it takes for the hour labels,
/// how the labels lie in it, on one line, on two or shrunk, what makes it
/// fit them again, the grid's pinch and drags beside a gutter wider than
/// its least, and the all-day strip's label in it.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/board/board.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/calendar/presentation/calendar_localizations.dart';
import 'package:widgets_extended/calendar/presentation/calendar_theme.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';
import 'package:widgets_extended/calendar/views/pinch_zoom.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart';

import '../view_doubles.dart';

final DateTime monday = DateTime(2026, 4, 20);
final DateTime tuesday = DateTime(2026, 4, 21);

/// The size of the view every test lays the grid out in.
const Size viewSize = Size(800.0, 600.0);

/// English, but for the times of day, which [write] writes.
final class _Times extends DefaultCalendarLocalizations {
  const _Times(this.write);

  final String Function(int minute) write;

  @override
  String formatTime(int minute, CalendarHourLabelFormat format) {
    return write(minute);
  }
}

/// English, but for [CalendarLocalizations.allDay], which is [text].
final class _AllDay extends DefaultCalendarLocalizations {
  const _AllDay(this.text);

  final String text;

  @override
  String get allDay {
    return text;
  }
}

class _TimesDelegate extends LocalizationsDelegate<CalendarLocalizations> {
  const _TimesDelegate(this.strings);

  final CalendarLocalizations strings;

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CalendarLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarLocalizations>(strings);
  }

  @override
  bool shouldReload(_TimesDelegate old) {
    return !identical(old.strings, strings);
  }
}

/// A canvas that records the paragraphs drawn on it, each with the offset
/// of its top left, and the rects it is clipped to, each in the order it
/// came. Every other call is ignored.
class RecordingCanvas implements Canvas {
  final List<({ui.Paragraph paragraph, Offset offset})> paragraphs =
      <({ui.Paragraph paragraph, Offset offset})>[];

  final List<Rect> clips = <Rect>[];

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) {
    paragraphs.add((paragraph: paragraph, offset: offset));
  }

  @override
  void save() {}

  @override
  void restore() {}

  @override
  void clipRect(
    Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) {
    clips.add(rect);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return null;
  }
}

/// One hour label as the grid's foreground paints it: the rect its text
/// takes, from its lines, in the viewport's paint space, how many lines it
/// has, where each line ends, and the rect it is clipped to.
typedef PaintedLabel = ({Rect ink, int lines, List<double> ends, Rect clip});

/// A timed grid over the week from Monday, built from the fields as they
/// are when it builds, in a view of [viewSize] at one device pixel per
/// logical pixel. The test font draws each character as a square as wide
/// as the font size, so a label 5 characters long at 11 px is 55 px wide.
class Harness {
  Harness({
    List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
  }) : store = MemoryCalendarStore<String>(entries: entries);

  final MemoryCalendarStore<String> store;
  final ValueNotifier<CalendarNow> now = ValueNotifier<CalendarNow>(
    // A Sunday, a day the week does not show, so no line marks the time.
    CalendarNow(time: DateTime(2026, 4, 19, 9), today: DateTime(2026, 4, 19)),
  );

  CalendarHourLabelFormat format = CalendarHourLabelFormat.twentyFourHour;
  CalendarDayHours hours = CalendarDayHours(8 * 60, 12 * 60);
  int slotMinutes = 15;
  double minSlotHeight = defaultMinSlotHeight;
  double minDayWidth = 44.0;
  TextScaler textScaler = TextScaler.noScaling;

  /// The hour labels' style, through a [CalendarTheme]; null for the
  /// theme's own.
  TextStyle? labelStyle;

  /// The localizations, through a delegate; null for the English default.
  CalendarLocalizations? strings;

  /// Whether a pinch zooms the grid, which then takes the sizes it
  /// reports.
  bool zooms = false;

  bool editable = false;

  Widget app() {
    final strings = this.strings;
    return MaterialApp(
      localizationsDelegates: <LocalizationsDelegate<Object?>>[
        if (strings != null) _TimesDelegate(strings),
      ],
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        );
      },
      home: StatefulBuilder(
        builder: (context, setState) {
          final Widget grid = TimedGrid<String>(
            store: store,
            onMoveRequest: writeMoveTo(store),
            firstDay: monday,
            dayCount: 7,
            selectedDay: tuesday,
            now: now,
            onSelectDay: (day) {},
            onEntryTap: (details) {},
            onCreateRange: (range) async {},
            onZoom: zooms
                ? (details) {
                    setState(() {
                      minSlotHeight = details.minSlotHeight;
                      minDayWidth = details.minDayWidth;
                    });
                  }
                : null,
            editable: editable,
            hours: hours,
            slotMinutes: slotMinutes,
            hourLabelFormat: format,
            minSlotHeight: minSlotHeight,
            minDayWidth: minDayWidth,
          );
          // Always under a theme, so a new style keeps the grid's state.
          final theme = CalendarThemeData();
          return CalendarTheme(
            data: theme.copyWith(hourLabelStyle: labelStyle),
            child: grid,
          );
        },
      ),
    );
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = viewSize;
    addTearDown(tester.view.reset);
    addTearDown(store.dispose);
    addTearDown(now.dispose);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
  }

  /// Builds the grid again with the fields as they are now.
  Future<void> rebuild(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
  }
}

/// The grid's viewport: the one board keyed by [GridKey]s.
RenderBoardViewport<GridKey> viewportOf(WidgetTester tester) {
  return tester.allRenderObjects
      .whereType<RenderBoardViewport<GridKey>>()
      .single;
}

/// The hour gutter's width: the board's frozen band across.
double gutterOf(WidgetTester tester) {
  return viewportOf(tester).frozenInsetOf(Axis.horizontal);
}

/// The hour labels the grid's foreground paints, in the order it paints
/// them: the labelled lines from the top, then the end of the hours.
List<PaintedLabel> labelsOf(WidgetTester tester) {
  final viewport = viewportOf(tester);
  final canvas = RecordingCanvas();
  viewport.foreground!.paint(canvas, viewport);
  return <PaintedLabel>[
    for (var i = 0; i < canvas.paragraphs.length; i++)
      (
        ink: inkOf(canvas.paragraphs[i]),
        lines: canvas.paragraphs[i].paragraph.computeLineMetrics().length,
        ends: <double>[
          for (final line
              in canvas.paragraphs[i].paragraph.computeLineMetrics())
            canvas.paragraphs[i].offset.dx + line.left + line.width,
        ],
        clip: canvas.clips[i],
      ),
  ];
}

/// The rect [label]'s lines take, offset to where it was drawn.
Rect inkOf(({ui.Paragraph paragraph, Offset offset}) label) {
  var left = double.infinity;
  var right = double.negativeInfinity;
  for (final line in label.paragraph.computeLineMetrics()) {
    left = math.min(left, line.left);
    right = math.max(right, line.left + line.width);
  }
  return Rect.fromLTRB(
    left,
    0.0,
    right,
    label.paragraph.height,
  ).shift(label.offset);
}

/// The line between the slot rows above and below [row]: the top edge of
/// [row]'s cell in the first day column.
double lineAbove(WidgetTester tester, int row) {
  return viewportOf(tester).rectOfCell(row, 1)!.top;
}

/// The middle of the 1 px rule drawn along [lineAbove], in the pixel row
/// above that line.
double ruleAbove(WidgetTester tester, int row) {
  return lineAbove(tester, row) - 0.5;
}

void main() {
  testWidgets("GF1 labels wider than the least gutter's room with no break "
      "in them widen the gutter to the widest and 6 px on each side, and "
      "the days share the rest", (tester) async {
    final harness = Harness()..hours = CalendarDayHours(8 * 60, 18 * 60);
    await harness.pump(tester);
    // "08:00" and the rest are 55 px, 5 px past the least gutter's 50.
    expect(gutterOf(tester), 67.0);
    final labels = labelsOf(tester);
    expect(
      labels.map((label) {
        return label.lines;
      }).toSet(),
      <int>{1},
    );
    expect(
      labels.map((label) {
        return (label.ink.left, label.ink.right);
      }).toSet(),
      <(double, double)>{(6.0, 61.0)},
    );
    final viewport = viewportOf(tester);
    expect(viewport.rectOfCell(2, 7)!.right, moreOrLessEquals(viewSize.width));
  });

  testWidgets("GF2 labels that fit the least gutter's room keep it 56 px "
      "wide, each on one line 6 px inside its right edge", (tester) async {
    // At 10 px, "08:00" is 50 px, the room's width.
    final harness = Harness()
      ..labelStyle = const TextStyle(fontSize: 10.0, height: 1.0);
    await harness.pump(tester);
    expect(gutterOf(tester), 56.0);
    final labels = labelsOf(tester);
    expect(
      labels.map((label) {
        return (label.ink.right, label.ink.width);
      }).toSet(),
      <(double, double)>{(50.0, 50.0)},
    );
  });

  testWidgets("GF3 labels that break between words into two lines that fit "
      "the least gutter's room do so, where the closest labelled lines at "
      "the least slot height a pinch reaches are a two-line label apart; "
      "each lies centred on its line, and the room above the first line "
      "holds the tallest", (tester) async {
    // 8 px slots of 15 minutes make 32 px hours, which hold the 22 px of
    // two lines.
    final harness = Harness()
      ..format = CalendarHourLabelFormat.twelveHour
      ..zooms = true;
    await harness.pump(tester);
    expect(gutterOf(tester), 56.0);
    final labels = labelsOf(tester);
    // 8 AM, 9 AM, 10 AM, 11 AM and the end, 12 PM.
    expect(
      labels.map((label) {
        return label.lines;
      }),
      <int>[1, 1, 2, 2, 2],
    );
    expect(
      labels.map((label) {
        return label.ink.right;
      }).toSet(),
      <double>{50.0},
    );
    // The first slot is row 2, under the day header and the room.
    expect(labels[0].ink.center.dy, ruleAbove(tester, 2));
    expect(labels[2].ink.center.dy, ruleAbove(tester, 10));
    expect(viewportOf(tester).rectOfCell(1, 1)!.height, 22.0 / 2 + 2.0);
  });

  group("GF4 labels too wide for the least gutter's room stay on one line "
      "and widen the gutter where two lines would not fit between the "
      "closest labelled lines", () {
    testWidgets("at the least slot height a pinch reaches", (tester) async {
      // 8 px slots of 30 minutes make 16 px hours.
      final harness = Harness()
        ..format = CalendarHourLabelFormat.twelveHour
        ..slotMinutes = 30
        ..zooms = true;
      await harness.pump(tester);
      expect(gutterOf(tester), 67.0);
      expect(
        labelsOf(tester).map((label) {
          return label.lines;
        }).toSet(),
        <int>{1},
      );
    });

    testWidgets("at the grid's least slot height where no pinch zooms it", (
      tester,
    ) async {
      // 4 px slots of 15 minutes make 16 px hours.
      final harness = Harness()
        ..format = CalendarHourLabelFormat.twelveHour
        ..minSlotHeight = 4.0;
      await harness.pump(tester);
      expect(gutterOf(tester), 67.0);
      // 5.5 px slots make 22 px hours, which just hold two lines.
      harness.minSlotHeight = 5.5;
      await harness.rebuild(tester);
      expect(gutterOf(tester), 56.0);
    });

    testWidgets("where the hours start on a half hour, half an hour from "
        "the next", (tester) async {
      final harness = Harness()
        ..strings = _Times((minute) {
          return "ab cd";
        })
        ..zooms = true;
      await harness.pump(tester);
      expect(gutterOf(tester), 56.0);
      // 07:30 to 08:00 is two 8 px slots.
      harness.hours = CalendarDayHours(7 * 60 + 30, 12 * 60);
      await harness.rebuild(tester);
      expect(gutterOf(tester), 67.0);
    });
  });

  testWidgets("GF5 labels wider than 96 px less 6 px on each side shrink "
      "until the widest fits a gutter 96 px wide, and a label that fits it "
      "does not", (tester) async {
    final harness = Harness()
      ..strings = _Times((minute) {
        return "abcdefghij";
      });
    await harness.pump(tester);
    expect(gutterOf(tester), 96.0);
    final labels = labelsOf(tester);
    expect(
      labels.map((label) {
        return label.ink.right;
      }).toSet(),
      <double>{90.0},
    );
    for (final label in labels) {
      expect(label.ink.width, lessThanOrEqualTo(84.0));
      expect(label.ink.width, greaterThan(83.0));
    }
    // At 12 px, 7 characters are 84 px.
    harness
      ..strings = _Times((minute) {
        return "abcdefg";
      })
      ..labelStyle = const TextStyle(fontSize: 12.0, height: 1.0);
    await harness.rebuild(tester);
    expect(gutterOf(tester), 96.0);
    expect(
      labelsOf(tester).map((label) {
        return label.ink.width;
      }).toSet(),
      <double>{84.0},
    );
  });

  group("GF6 the gutter fits the labels again for a new", () {
    testWidgets("text scale", (tester) async {
      final harness = Harness();
      await harness.pump(tester);
      expect(gutterOf(tester), 67.0);
      harness.textScaler = const TextScaler.linear(1.5);
      await harness.rebuild(tester);
      expect(gutterOf(tester), 55.0 * 1.5 + 12.0);
    });

    testWidgets("hour format", (tester) async {
      final harness = Harness()..hours = CalendarDayHours(13 * 60, 18 * 60);
      await harness.pump(tester);
      expect(gutterOf(tester), 67.0);
      // "1 PM" to "6 PM" are 44 px.
      harness.format = CalendarHourLabelFormat.twelveHour;
      await harness.rebuild(tester);
      expect(gutterOf(tester), 56.0);
    });

    testWidgets("localizations", (tester) async {
      final harness = Harness()
        ..strings = _Times((minute) {
          return "abcdef";
        });
      await harness.pump(tester);
      expect(gutterOf(tester), 78.0);
      harness.strings = _Times((minute) {
        return "abcd";
      });
      await harness.rebuild(tester);
      expect(gutterOf(tester), 56.0);
    });

    testWidgets("label style", (tester) async {
      final harness = Harness();
      await harness.pump(tester);
      expect(gutterOf(tester), 67.0);
      harness.labelStyle = const TextStyle(fontSize: 9.0, height: 1.0);
      await harness.rebuild(tester);
      expect(gutterOf(tester), 56.0);
    });

    testWidgets("hours", (tester) async {
      // 4 px slots make 16 px hours, too short for two lines.
      final harness = Harness()
        ..format = CalendarHourLabelFormat.twelveHour
        ..minSlotHeight = 4.0
        ..hours = CalendarDayHours(13 * 60, 18 * 60);
      await harness.pump(tester);
      expect(gutterOf(tester), 56.0);
      // 10 AM is 55 px.
      harness.hours = CalendarDayHours(8 * 60, 18 * 60);
      await harness.rebuild(tester);
      expect(gutterOf(tester), 67.0);
    });

    testWidgets("slot length", (tester) async {
      // 4 px slots of 15 minutes make 16 px hours, and of 5 minutes 48 px.
      final harness = Harness()
        ..format = CalendarHourLabelFormat.twelveHour
        ..minSlotHeight = 4.0;
      await harness.pump(tester);
      expect(gutterOf(tester), 67.0);
      harness.slotMinutes = 5;
      await harness.rebuild(tester);
      expect(gutterOf(tester), 56.0);
    });
  });

  testWidgets("GF7 a pinch zooms the grid and leaves the gutter as it is", (
    tester,
  ) async {
    // 30-minute slots: the hours hold two lines at the 16 px the grid
    // opens at, and not at the 8 px the pinch reaches. All day, the slots
    // are taller than the view and do not stretch.
    final harness = Harness()
      ..format = CalendarHourLabelFormat.twelveHour
      ..hours = CalendarDayHours.allDay
      ..slotMinutes = 30
      ..zooms = true;
    await harness.pump(tester);
    final before = gutterOf(tester);
    final focal = viewportOf(tester).localToGlobal(const Offset(400.0, 300.0));
    final first = await tester.startGesture(focal - const Offset(0.0, 60.0));
    final second = await tester.startGesture(focal + const Offset(0.0, 60.0));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await first.moveBy(const Offset(0.0, 5.0));
      await second.moveBy(const Offset(0.0, -5.0));
      await tester.pump();
      expect(gutterOf(tester), before);
    }
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(harness.minSlotHeight, minSlotHeightLow);
    expect(gutterOf(tester), before);
    expect(before, 67.0);
  });

  testWidgets("GF8 a block moved over the gutter where it is wider than "
      "its least is over the gutter, and the landing label centres between "
      "the gutter and the grid's right edge", (tester) async {
    final harness = Harness(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "standup",
          start: DateTime(2026, 4, 21, 9),
          end: DateTime(2026, 4, 21, 10),
          title: "standup",
          color: const Color(0xFF336699),
          payload: "standup",
        ),
      ],
    )..editable = true;
    await harness.pump(tester);
    expect(gutterOf(tester), 67.0);
    final block = tester.getCenter(find.byKey(blockKey("standup", tuesday)));
    final gesture = await tester.startGesture(block);
    await tester.pump(kLongPressTimeout + kPressTimeout);
    await gesture.moveBy(const Offset(0.0, 40.0));
    await tester.pump();
    final landing = tester.getRect(find.byKey(landingLabelKey));
    expect(landing.center.dx, (67.0 + 8.0 + viewSize.width - 8.0) / 2);
    await gesture.moveTo(Offset(60.0, block.dy + 40.0));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets("GF9 beside a row counting entries outside the hours, a "
      "one-line label among two-line ones reaches past the row's edge by "
      "half its own height and the half pixel its line lies above that "
      "edge", (tester) async {
    final harness =
        Harness(
            entries: <CalendarEntry<String>>[
              CalendarEntry<String>(
                id: "early",
                start: DateTime(2026, 4, 21, 6),
                end: DateTime(2026, 4, 21, 7),
                title: "early",
                color: const Color(0xFF336699),
                payload: "early",
              ),
            ],
          )
          ..format = CalendarHourLabelFormat.twelveHour
          ..zooms = true;
    await harness.pump(tester);
    final labels = labelsOf(tester);
    final region = viewportOf(tester).scrolledRegion;
    // 8 AM, on the region's top edge, is one line among two-line ones.
    expect(labels.first.lines, 1);
    expect(
      labels.map((label) {
        return label.lines;
      }),
      contains(2),
    );
    // Centred on the row's rule, in the pixel row above the edge, and
    // whole beside the row.
    expect(labels.first.ink.center.dy, region.top - 0.5);
    expect(labels.first.clip.top, region.top - 0.5 - 11.0 / 2);
  });

  testWidgets("GF15 beside a frozen row counting the entries after the "
      "hours, the end's label is centred on that row's rule, in the pixel "
      "row under the hours' end, and shows whole", (tester) async {
    final harness = Harness(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "late",
          start: DateTime(2026, 4, 21, 13),
          end: DateTime(2026, 4, 21, 14),
          title: "late",
          color: const Color(0xFF336699),
          payload: "late",
        ),
      ],
    );
    await harness.pump(tester);
    final region = viewportOf(tester).scrolledRegion;
    final end = labelsOf(tester).last;
    // Setup sanity: the grid holds the hours whole, their end on the
    // region's bottom edge, where the frozen row lies.
    expect(viewportOf(tester).verticalPosition!.maxScrollExtent, 0.0);
    expect(
      lineAbove(tester, 2 + harness.hours.slotCountOf(15)),
      moreOrLessEquals(region.bottom),
    );
    expect(end.ink.center.dy, moreOrLessEquals(region.bottom + 0.5));
    expect(end.clip.bottom, greaterThanOrEqualTo(end.ink.bottom));
  });

  testWidgets("GF16 a pinch update delivered among a frame's post-frame "
      "callbacks, as the pointer resampler delivers one, keeps the time "
      "under the fingers in the frame the grid takes its zoom in", (
    tester,
  ) async {
    final harness = Harness()
      ..hours = CalendarDayHours.allDay
      ..zooms = true;
    await harness.pump(tester);
    viewportOf(tester).verticalPosition!.jumpTo(300.0);
    await tester.pump();
    // The fraction of a row the rows lay under the global [y].
    double rowAt(double y) {
      final viewport = viewportOf(tester);
      return trackFractionAt(
        viewport.controller.rows.axis,
        viewport.verticalPosition!.pixels +
            viewport.globalToLocal(Offset(0.0, y)).dy,
      );
    }

    // The gutter, where no press creates.
    final focal = Offset(gutterOf(tester) / 2, 300.0);
    final top = await tester.startGesture(
      focal - const Offset(0.0, 30.0),
      pointer: 41,
    );
    final bottom = await tester.startGesture(
      focal + const Offset(0.0, 30.0),
      pointer: 42,
    );
    for (var i = 0; i < 3; i++) {
      await top.moveBy(const Offset(0.0, -6.0));
      await bottom.moveBy(const Offset(0.0, 6.0));
      await tester.pump();
    }
    // Setup sanity: the pinch zoomed the grid.
    expect(harness.minSlotHeight, greaterThan(defaultMinSlotHeight));
    final held = rowAt(focal.dy);
    var delivered = false;
    tester.binding.addPostFrameCallback((_) {
      delivered = true;
      for (final (pointer, dy) in const <(int, double)>[
        (41, -60.0),
        (42, 60.0),
      ]) {
        tester.binding.handlePointerEventForSource(
          PointerMoveEvent(
            pointer: pointer,
            position: focal + Offset(0.0, dy),
            delta: Offset(0.0, dy.sign * 6.0),
            buttons: kPrimaryButton,
          ),
          source: TestBindingEventSource.test,
        );
      }
    });
    // An update while no frame runs, whose frame runs the callback above
    // among its post-frame callbacks before the grid's own.
    await top.moveBy(const Offset(0.0, -6.0));
    await bottom.moveBy(const Offset(0.0, 6.0));
    final once = harness.minSlotHeight;
    await tester.pump();
    // Setup sanity: the callback's update came and zoomed the grid again.
    expect(delivered, isTrue);
    expect(harness.minSlotHeight, greaterThan(once));
    await tester.pump();
    expect(rowAt(focal.dy), moreOrLessEquals(held, epsilon: 1e-6));
    await top.up();
    await bottom.up();
    await tester.pumpAndSettle();
  });

  testWidgets("GF17 a label whose line lies past the region's bottom edge "
      "by less than half the label and the half pixel its line lies above "
      "that line's edge shows the sliver of it above the edge, whether it "
      "names an hour or the end of the hours", (tester) async {
    // 10-minute slots of 5.75 px, half a one-line label and a quarter
    // pixel, overflow the view, so the grid scrolls on its least slots.
    final harness = Harness()
      ..hours = CalendarDayHours.allDay
      ..slotMinutes = 10
      ..minSlotHeight = 5.75;
    await harness.pump(tester);
    final viewport = viewportOf(tester);
    final vertical = viewport.verticalPosition!;
    final region = viewport.scrolledRegion;
    final half = labelsOf(tester).first.ink.height / 2;
    // Setup sanity: every label is one line 11 px tall, and the slots keep
    // their least height.
    expect(
      labelsOf(tester).map((label) {
        return label.lines;
      }).toSet(),
      <int>{1},
    );
    expect(half, 11.0 / 2);
    expect(viewport.rectOfCell(2, 1)!.height, 5.75);

    // Scrolls [row]'s top line [past] the region's bottom edge.
    Future<double> lineAt(int row, double past) async {
      vertical.jumpTo(
        vertical.pixels + lineAbove(tester, row) - (region.bottom + past),
      );
      await tester.pump();
      return lineAbove(tester, row);
    }

    // 12:00's line, on the top of row 74, under the day header, the room
    // and 72 slots, with the slot above it starting past the edge too.
    final noon = await lineAt(74, half + 0.375);
    // Setup sanity: no slot that shows holds the line's label.
    expect(lineAbove(tester, 73), greaterThan(region.bottom));
    final noonLabel = labelsOf(tester).last;
    expect(noonLabel.ink.center.dy, moreOrLessEquals(noon - 0.5));
    expect(noonLabel.ink.top, lessThan(noonLabel.clip.bottom));
    // The end's line, on the top of the room under the 144 slots, with no
    // row counting entries below it.
    final end = await lineAt(146, half + 0.25);
    // Setup sanity: the scroll took the line more than half a label past
    // the edge.
    expect(end - region.bottom, greaterThan(half));
    final endLabel = labelsOf(tester).last;
    expect(endLabel.ink.center.dy, moreOrLessEquals(end - 0.5));
    expect(endLabel.ink.top, lessThan(endLabel.clip.bottom));
  });

  testWidgets("GF10 each line of a two-line label ends 6 px inside the "
      "gutter's right edge", (tester) async {
    final harness = Harness()
      ..strings = _Times((minute) {
        return "abc de";
      })
      ..zooms = true;
    await harness.pump(tester);
    expect(gutterOf(tester), 56.0);
    final labels = labelsOf(tester);
    expect(
      labels.map((label) {
        return label.lines;
      }).toSet(),
      <int>{2},
    );
    expect(
      labels.expand((label) {
        return label.ends;
      }).toSet(),
      <double>{50.0},
    );
  });

  testWidgets("GF11 a label whose words a no-break space joins is not broken "
      "inside a word, and widens the gutter", (tester) async {
    // The line breaker keeps "ab" and "cd" together, so a 50 px line ends
    // after the "c".
    final harness = Harness()
      ..strings = _Times((minute) {
        return "ab cd";
      })
      ..zooms = true;
    await harness.pump(tester);
    expect(gutterOf(tester), 67.0);
    expect(
      labelsOf(tester).map((label) {
        return label.lines;
      }).toSet(),
      <int>{1},
    );
  });

  testWidgets("GF12 the all-day strip's label takes the hour labels' style; "
      "one wider than the gutter shrinks to fit 6 px inside each of its "
      "edges, leaving it as wide as the hour labels make it, and one that "
      "fits keeps its size 6 px inside the right edge", (tester) async {
    final harness = Harness(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "off",
          start: tuesday,
          end: DateTime(2026, 4, 22),
          title: "off",
          color: const Color(0xFF336699),
          payload: "off",
          isAllDay: true,
        ),
      ],
    )..labelStyle = const TextStyle(fontSize: 12.0, height: 1.0);
    await harness.pump(tester);
    final label = find.text(const DefaultCalendarLocalizations().allDay);
    final style = tester
        .widget<RichText>(
          find.descendant(of: label, matching: find.byType(RichText)),
        )
        .text
        .style!;
    expect(style.fontSize, 12.0);
    expect(style.color, CalendarThemeData().textSecondary);
    // At 12 px, "08:00" and the rest are 60 px, and "All day" is 84 px.
    expect(gutterOf(tester), 72.0);
    final left = viewportOf(tester).localToGlobal(Offset.zero).dx;
    final rect = tester.getRect(label);
    expect(rect.left - left, moreOrLessEquals(6.0));
    expect(rect.right - left, moreOrLessEquals(66.0));

    // At 12 px, "abc" is 36 px.
    harness.strings = const _AllDay("abc");
    await harness.rebuild(tester);
    final short = tester.getRect(find.text("abc"));
    expect(short.right - left, moreOrLessEquals(66.0));
    expect(short.width, moreOrLessEquals(36.0));
  });

  testWidgets("GF14 the all-day strip's label lies in a box as tall as the "
      "strip's first row, beside it, and one taller than that row is scaled "
      "down to its height", (tester) async {
    final harness = Harness()
      ..editable = true
      ..labelStyle = const TextStyle(fontSize: 40.0, height: 1.0)
      ..strings = const _AllDay("A");
    await harness.pump(tester);
    final label = find.text("A");
    final box = tester.getRect(
      find.ancestor(of: label, matching: find.byType(FittedBox)),
    );
    final row = tester.getRect(find.byKey(allDayCellKey(monday)));
    expect(box.top, moreOrLessEquals(row.top));
    expect(box.bottom, moreOrLessEquals(row.bottom));
    // The size the label's paragraph laid itself out at, before the box
    // scales it.
    final own = tester.getSize(
      find.descendant(of: label, matching: find.byType(RichText)),
    );
    // Setup sanity: the label's line is taller than its box.
    expect(own.height, greaterThan(box.height + 1.0));
    expect(tester.getRect(label).height, moreOrLessEquals(box.height));
  });

  testWidgets("GF13 under the all-day strip the opening hour's label shows "
      "whole, its line a room's height under the strip's bottom edge, which "
      "the hours scroll under", (tester) async {
    final harness = Harness(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "off",
          start: tuesday,
          end: DateTime(2026, 4, 22),
          title: "off",
          color: const Color(0xFF336699),
          payload: "off",
          isAllDay: true,
        ),
      ],
    )..hours = CalendarDayHours.allDay;
    await harness.pump(tester);
    final viewport = viewportOf(tester);
    final edge = viewport.frozenInsetOf(Axis.vertical);
    // Setup sanity: the strip ends the band, the hours scrolled under it.
    expect(
      edge,
      moreOrLessEquals(
        tester.getRect(find.byKey(allDayCellKey(monday))).bottom -
            viewport.localToGlobal(Offset.zero).dy,
      ),
    );
    expect(viewport.verticalPosition!.pixels, greaterThan(0.0));
    // The first label reaching below the edge, one the edge cuts included.
    final first = labelsOf(tester).where((label) {
      return label.ink.bottom > edge;
    }).first;
    expect(first.ink.top, greaterThanOrEqualTo(edge));
    expect(first.clip.top, lessThanOrEqualTo(first.ink.top));
  });
}
