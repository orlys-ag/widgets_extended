# widgets_extended

A declarative, animated tree sliver for Flutter: **`SyncedSliverTree`**.

Hand it your data on every build. It diffs against what is on screen and
animates the difference: inserts grow in, removals shrink out, moves and
reorders slide, reparenting glides across depths. No controller to manage,
no imperative mutation calls, no manual keys bookkeeping. Drag-and-drop
reorder is one parameter.

The package also ships **`Board`**, a two-axis lattice for calendars,
timelines and grids; see [Board](#board). On both of them it builds
**`CalendarView`**, an Agenda, Day, Week and Month calendar, which is
experimental; see [Calendar](#calendar).

## Install

`flutter pub add widgets_extended`.

## Quick start

```dart
import 'package:widgets_extended/widgets_extended.dart';

class Folder {
  Folder(this.id, this.name, [this.children = const []]);
  final String id;
  final String name;
  final List<Folder> children;
}
```

Your model already has the structure, so point the tree at it:

```dart
CustomScrollView(
  slivers: [
    SyncedSliverTree<String, Folder>.hierarchy(
      roots: folders,
      keyOf: (f) => f.id,
      childrenOf: (f) => f.children,
      indentWidth: 24,
      itemBuilder: (context, node) => ListTile(
        title: Text(node.item.name),
        leading: node.hasChildren
            ? Icon(node.isExpanded ? Icons.expand_more : Icons.chevron_right)
            : const Icon(Icons.insert_drive_file_outlined),
        onTap: node.toggle,
      ),
    ),
  ],
)
```

That is a working animated tree: tapping a row expands or collapses it with
animation, and rows indent by depth automatically (`indentWidth` pixels per
level).

To change the tree, change your data and hand in a **new list instance**:

```dart
setState(() {
  folders = folderStore.currentRoots(); // new instance = diff + animate
});
```

The widget diffs the new input against the screen and animates every
transition. Passing the `identical` instance as last time skips the diff
entirely (the `ListView.children` convention), so a frequently rebuilding
ancestor costs nothing. `keyOf` / `childrenOf` must be pure functions of
their argument.

## The row builder

`itemBuilder` receives a `TreeItemView` with everything a row usually needs,
all kept fresh automatically (rows rebuild when a sibling change shifts
them):

| | |
| --- | --- |
| Data | `node.item`, `node.key`, `node.depth`, `node.parentKey`, `node.isRoot`, `node.indent` |
| Structure | `node.hasChildren`, `node.childCount`, `node.liveChildCount`, `node.hasLiveChildren`, `node.isFirst`, `node.isLast`, `node.indexInParent`, `node.siblingCount` |
| Expansion | `node.isExpanded`, `node.toggle()`, `node.expand()`, `node.collapse()` |

`node.isFirst` / `node.isLast` make connector lines and rounded-group
styling trivial. They, `node.indexInParent` and `node.siblingCount` are
all live-space: a sibling that is animating out is already excluded, so
the last row stays the last row for the length of a removal. The child
counts split the other way. `node.childCount` INCLUDES children still
painting their exit, which is what a badge rendered beside those rows
wants; `node.liveChildCount` and `node.hasLiveChildren` report the
settled state instead.

`node.controller` is the escape hatch to the full imperative API if you
ever need it.

## Drag-and-drop reorder

Pass a `reorder:` config. That is the whole integration:

```dart
SyncedSliverTree<String, Folder>.hierarchy(
  roots: folders,
  keyOf: (f) => f.id,
  childrenOf: (f) => f.children,
  indentWidth: 24,
  reorder: TreeReorderConfig<String>(
    onReorder: (key, newParent, index) {
      setState(() {
        folders = folderStore.move(key, toParent: newParent, at: index);
      });
    },
  ),
  itemBuilder: (context, node) => ListTile(title: Text(node.item.name)),
)
```

Every row becomes draggable by long-press, with no change to your builder.
While dragging, rows part to open a live gap at the prospective slot, a
floating proxy follows the pointer, hovering a collapsed parent auto-expands
it, the pointer's horizontal position picks the nesting depth at subtree
boundaries, and the drop settles in place with no jump.

Rules your `onReorder` handler lives by:

- **`index` is a final-list position.** Remove `key` from its old parent
  first, THEN insert at `index` in the new parent's children (`newParent`
  null means the root list). Computing an index against the pre-removal
  list puts same-parent downward moves one slot too far.
- **Your data stays authoritative.** A move you do not record is reverted
  by the next sync; that is also how you reject a drop. To roll back an
  already-recorded move, emit a NEW collection instance.
- **Async handlers record before awaiting**, then reconcile or roll back on
  the response.

Three policies gate a move, and they compose. `enabled:` is the
tree-wide runtime switch, for an edit mode you flip with app state.
`canReorder: (key) => ...` gates dragging per row. `canAcceptDrop:
({required movingKey, newParent, index}) => ...` filters destinations
instead of sources, and also shapes the zones: a row that refuses
`(newParent: thatRow, index: 0)` cannot take children at all, so it drops
its `into` zone and splits in two rather than three.

A refused row keeps its exact widget shape, which is deliberate: a shape
that varied with policy would fail `Widget.canUpdate` and re-inflate every
row subtree on each toggle, disposing whatever `State` your builder keeps
there. The trade is that a refused row's handle still RENDERS, inert,
because the package does not decide what your grip looks like. Read
`TreeRowDragScope.canDrag` from a `Builder` inside the row to hide it
while reserving its space:

```dart
Builder(
  builder: (context) {
    final canDrag = TreeRowDragScope.maybeOf(context)?.canDrag ?? false;
    return Visibility(
      visible: canDrag,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: const TreeDragHandle(child: Icon(Icons.drag_indicator)),
    );
  },
)
```

On desktop, long-press reads as lag, so turn the default handles off and
place a visible grip anywhere inside the row (`TreeDragHandle` drags
immediately, `TreeDelayedDragHandle` on press-and-hold; both draw
nothing):

```dart
reorder: TreeReorderConfig<String>(
  buildDefaultDragHandles: false,
  onReorder: ...,
),
itemBuilder: (context, node) => Row(
  children: <Widget>[
    Expanded(child: ListTile(title: Text(node.item.name))),
    TreeDragHandle(child: Icon(Icons.drag_indicator)),
  ],
),
```

The proxy floats in the root `Overlay`, outside your row's ancestry, wrapped
in the `InheritedTheme`s (a page's `Theme` and `InputDecorationTheme` among
them) found between the tree and that overlay when the drag starts, which
`Draggable.feedback` does not carry. No other ancestor comes with it, so rows
built from Material widgets need a `dragProxyBuilder` that re-provides a
`Material` ancestor. Screen readers get move up / down / out / into actions
automatically, reported through the same `onReorder`.

## Expansion

- `initiallyExpanded: true` (the default) opens the whole tree on the
  first sync, and opens any node that gains its first children in a later
  one; `initialNodeExpansion: (key, item) => bool?` overrides it per node
  (return null to defer). Both are INITIAL policies: once a node exists,
  its own expansion state wins.
- `expansionMemory` (default 1024) remembers up to that many removed
  nodes' expansion states across remove/re-add cycles (0 disables it),
  and a user's deliberate collapse is never overridden by later syncs.
- `onExpansionChanged: (key, isExpanded) { ... }` is the hook for
  persisting expansion state.

For capabilities no row can reach, such as toolbar buttons or deep links,
grab the internal controller once:

```dart
SyncedSliverTree<String, Folder>.hierarchy(
  // ...
  onControllerCreated: (controller) => _tree = controller,
)

// Later:
_tree.expandAll();
_tree.animateScrollToKey(deepLinkedId, scrollController: scrollController);
```

Do not dispose it; the widget owns it.

## Other input modes

`.hierarchy` fits nested models. Two siblings cover the rest, with the same
parameters otherwise:

```dart
// Flat rows with parent pointers (query results, adjacency lists).
SyncedSliverTree<String, Task>.flat(
  items: tasks,
  keyOf: (t) => t.id,
  parentOf: (t) => t.parentId, // null = root; unknown key = ArgumentError
  itemBuilder: ...,
)

// Explicit SyncedTreeNode tree, for when the UI itself edits structure.
SyncedSliverTree<String, Folder>(
  tree: [
    SyncedTreeNode(key: "docs", data: docs, children: [
      SyncedTreeNode(key: "taxes", data: taxes),
    ]),
  ],
  itemBuilder: ...,
)
```

## Animation styling

One `TreeAnimationStyle` times every animation family (expand/collapse,
enter/exit, reorder slides, the drag gap, drop settles). Defaults are 300ms
linear across the board:

```dart
SyncedSliverTree<String, Folder>.hierarchy(
  // ...
  animationStyle: TreeAnimationStyle.uniform(
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeOutCubic,
  ),
)
```

Per-family specs are available (`TreeAnimationStyle(expandCollapse: ...,
reorderSlide: ...)`), unset drag families inherit from `reorderSlide`, and
`TreeAnimationStyle.disabled` snaps everything, which is also the
synchronous-test configuration.

## Board

`Board` is the package's second widget: a two-axis scrolling lattice of
cells with items laid over it, for week views, month calendars, timelines
and spreadsheets. Items span whole or fractional tracks, overlapping items
stack into lanes along the axis you give a `laneExtent`, and they animate
in, out and across. A `BoardController` owns the items; the widget shows
them:

```dart
class Task {
  const Task(this.id, this.title);
  final String id;
  final String title;
}

class Planner extends StatefulWidget {
  const Planner({super.key});

  @override
  State<Planner> createState() => _PlannerState();
}

class _PlannerState extends State<Planner> with TickerProviderStateMixin {
  late final controller = BoardController<String, Task>(
    vsync: this,
    rows: BoardAxisConfig(axis: UniformAxis(24, 48)), // hours
    columns: BoardAxisConfig(axis: UniformAxis(7, 120), laneExtent: 40), // days
    keyOf: (task) => task.id,
  );

  @override
  void initState() {
    super.initState();
    controller.addItem(
      const Task("standup", "Standup"),
      const BoardSpan(rowStart: 9, colStart: 1),
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Board<String, Task>(
      controller: controller,
      cellBuilder: (context, cell) => const DecoratedBox(
        decoration: BoxDecoration(
          border: Border.fromBorderSide(BorderSide(color: Colors.black12)),
        ),
      ),
      itemBuilder: (context, view) => Card(child: Text(view.item.title)),
      drag: BoardDragConfig<String>(
        onItemMoved: (key, span) => controller.moveItem(key, span),
        onItemResized: (key, span) => controller.resizeItem(key, span),
        primaryResizeEdges: BoardResizeEdges.both,
      ),
      selection: BoardSelectionConfig(onChanged: (selection) {}),
    );
  }
}
```

**Dragging.** An item lifts on a long press and follows the finger, and on
the lane axis its neighbours make room. `primaryResizeEdges` gives an item
resize handles at the ends of its span along the primary axis (the rows,
unless the columns are content-sized) and `resizeEdges` along the other.
The board
REPORTS a drop through `onItemMoved` and `onItemResized` and changes
nothing itself: apply it, as above, or ignore it to refuse. `canDropAt:
(key, span) => ...` refuses a placement before the drop, so it shows no
gap, and `dropFit` slides a refused move onto nearby free space. `boundsOf:
(key) => const BoardDragBounds(rows: (start: 1, end: 25))` keeps a drag inside
those rows where they hold the item when the drag starts: an item dragged past
them stops at their edge. `snap:
BoardSnap.fraction(0.25)` lands on quarter tracks. For an immediate grip,
set `buildDefaultDragHandles: false` and put a `BoardDragHandle` inside the
item.

**Selection and keys.** `BoardSelectionConfig` selects a range by dragging
across cells, the default, or one cell per tap (`mode:
BoardSelectionMode.cell`). On touch a range starts with a long press, so a
plain drag scrolls. The selection lives on the controller
(`controller.selection`, `setSelection`). A focused board moves it with the
arrow keys, extends it with Shift, jumps with Home, End and Page Up/Down,
and Escape cancels a drag. `onKeyEvent` sees each key first, and can take
it from the board.

**Axes.** `UniformAxis`, `ExplicitAxis` and `DerivedAxis` give tracks fixed
extents; `LazyContentAxis` measures them from their cells. `frozenStart`
and `frozenEnd` pin header and footer tracks, and items inside a frozen
band stay with it. The board reads no `Directionality`: a right-to-left board
passes `horizontalDetails: ScrollableDetails.horizontal(reverse: true)`.

**The model.** `addItem`, `moveItem`, `resizeItem`, `removeItem` and
`updateItem` change one item; `setItems` replaces them all, diffing by key.
`itemCount`, `keys`, `itemsAt` and `itemsIn` read them back.
`animateScrollToCell`, `jumpToCell` and `revealCell` scroll to a cell,
`cellAt` and `itemAt` name what paints under a global point,
`globalRectOfCell` gives the global rect a cell paints at, and
`BoardAnimationStyle` times every animation (`BoardAnimationStyle.disabled`
snaps them). An item builder's `view.presence` is the item's enter/exit ramp
as an `Animation<double>`, so `FadeTransition(opacity: view.presence, ...)`
fades an item in and out as the board grows and shrinks it.

`examples/lib/week_view_example.dart` and
`examples/lib/month_calendar_example.dart` are complete boards.

## Scheduling

The calendar's entries, stores and edit policies come from its scheduling
core, whose barrel, `package:widgets_extended/scheduling/scheduling.dart`,
the package barrel re-exports, and which [Calendar](#calendar) below
describes. It is experimental, as the calendar is. On it an entry can be
booked on resources, and a policy can keep each resource's bookings apart
or limit them by rules, among them each resource's availability, on every
edit path of the calendar and in the kit's forms; and a slot search finds
the free slots those rules leave.

**Resources.** A resource is what an entry is booked on, such as a stylist
or a room: an instance of a kind of your own that extends
`CalendarResource`, in a class you declare `final` or `base`, with an id.
Two resources are equal where their kinds and ids are, and an entry's
`resources` is a set of them, none by default:

```dart
/// A stylist an entry is booked on.
final class Stylist extends CalendarResource {
  const Stylist(super.id);
}

/// A room an entry is booked in.
final class Room extends CalendarResource {
  const Room(super.id);
}
```

**Per-resource conflicts.** `NoResourceOverlapsPolicy` refuses two timed
entries that share time only where they share a resource of the kind its
second type argument names, or of any kind where you give none, so an entry
booked on no resource conflicts with nothing; `NoOverlapsPolicy` still
refuses every overlap, whatever the resources. Each lists a
`CalendarOverlapRule`, a booking rule over the policy's overlap answers,
in its `bookingRules`, and the edit rules ask one over their policy, first
among their booking rules, so `admitsBooking` and `bookingAnswerOf` refuse
a timed change sharing time with an entry the policy refuses, with a
`CalendarScheduleOverlapRefused` naming it; code that tests overlaps
itself, as the views do, passes `withOverlapRule: false` to ask the other
rules, `otherBookingRules`, alone. `CalendarView`'s
`createResources` names the resources each create the calendar reports
books: its create gestures, Agenda's add buttons and
`CalendarController.createOn` test their slots as booking them, and report
them as the create's `resources`. The kit's `CalendarWorkspace` takes
`createResources` too, and opens its create form on a draft booked on them.

**Booking rules.** A `CalendarBookingRule` is a policy with one range hook:
its `rangeOf` names a range around a timed change or create, null where
the rule does not apply, and its `answerOf` answers from the entries booked
on the change's resources over that range, or from every entry over it,
whatever its resources, where the range is a
`CalendarBookingRange.everyEntry`, with refusals and
`CalendarScheduleWarning`s. Such a range reads through the reader's
`CalendarBookingReader.visitEntries`, which a `CalendarEntryReader`
answers from `entriesBetween` and which visits nothing by default: a reader
of your own that extends `CalendarBookingReader` directly and holds entries
overrides it, or every rule reading every entry, the overlap rule under
`NoOverlapsPolicy` among them, sees none. A warning lets the change go
ahead, and every path that reports a change hands it to you: `CalendarMoveRequest.warnings`,
`CalendarCreateDetails.warnings`, `CalendarScheduleCheck.warnings` and the
workspace's `onMoveWarnings`. The module ships `CalendarBufferRule`, which
keeps a buffer between two bookings of a resource of its kind, and
`CalendarCapacityRule`, which caps the bookings of such a resource that
share an instant. A rule may also answer `startLimitsOf`, null by default:
the `CalendarStartLimits` it puts on the starts of the slots a
`CalendarStartAsk` names, a `notBefore` before which no slot starts, a
`notAfter` after which no slot of the asked day starts, or with no day asked
past whose civil day none does, and `closed` stretches of the asked day no
slot meets; it names only slots its `answerOf` refuses.
`CalendarEditPolicy.all` joins rules with other policies, and
`CalendarScheduleCheck` answers a schedule under them:

```dart
const ana = Stylist("ana");
const ben = Stylist("ben");
final store = MemoryCalendarStore<String>();
await store.create(
  CalendarEntry<String>(
    start: DateTime(2026, 4, 21, 9),
    end: DateTime(2026, 4, 21, 10),
    title: "Color and cut",
    color: const Color(0xFF3366CC),
    payload: "salon",
    resources: <CalendarResource>{ana, ben},
  ),
);
final policy = CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
  const NoResourceOverlapsPolicy<String, Stylist>(),
  CalendarBufferRule<String, Stylist>(buffer: const Duration(minutes: 15)),
]);
final check = CalendarScheduleCheck<String>(
  schedule: CalendarSchedule.of(
    DateTime(2026, 4, 21, 10, 5),
    DateTime(2026, 4, 21, 11),
    isAllDay: false,
  ),
  rules: CalendarEditRules<String>(
    policy: policy,
    hours: store.hours,
    slotMinutes: 15,
  ),
  now: CalendarNow(
    time: DateTime(2026, 4, 21, 8),
    today: DateTime(2026, 4, 21),
  ),
  resources: <CalendarResource>{ana},
  booked: store,
);
// check.problems holds one CalendarScheduleBufferRefused: Ana's booking
// ends 5 minutes before 10:05.
```

**Rules and unread days.** A `CachingCalendarStore` holds only the days it
has read, by default the days the calendar shows. Before asking a rule,
the edit rules test each day of its range, and a day the store has not
read refuses the change with a `CalendarScheduleUnreadDays`, asking the
rule nothing, so a weekly cap whose week starts on another weekday than
the calendar's refuses near the edges of the shown range.
There Week's and Day's moves, resizes and creates are refused, Agenda
offers no add button, and `CalendarController.createOn` and Month's long
press report the hours' first step. Under `NoOverlapsPolicy`, or a policy
of your own that refuses overlaps whatever the resources, a check through a
reader that has not read a day of the change's times is refused the same
way, a `CalendarScheduleUnreadDays` before the overlaps it refuses on the
days read, so Agenda's adds, Month's long press and
`CalendarController.createOn` answer such a day as above, while Week's and
Day's gestures, which test overlaps themselves, do not.
`CalendarEditRules.bookingAnswerOf` and `admitsBooking` answer such a
change with the `CalendarScheduleUnreadDays` alone, asking the overlap rule
nothing more, where the schedule check also lists the overlaps of the days
read. The kit's entry
form reads the days its check names and checks again as they arrive, a
Save meanwhile waiting for
them; where a read fails, Save says the availability could not be checked,
with a Retry. Give the store a `readAhead` that covers the days your rules
reach past the ones the calendar shows. A read-ahead reads only around the
range the store shows, so it cannot cover the days a view reaches beyond
that range, such as Agenda's rows past the month the store shows; where your
rules reach those days, read them yourself with the store's `prefetch`. The
kit's entry form reads the days around a day it moves a schedule to
itself, as its check names them. A changed day the store has read stays read, so a
rule answers over the entries the store holds there until a show or a
`prefetch` reads it again.

**Availability.** A `CalendarAvailability` holds the hours of a resource,
or of the whole calendar: `CalendarWeeklyHours`, one or more stretches on
each weekday, and dated exceptions that change a date's hours in the order
you list them: `CalendarTimeOff` of some stretches or the whole day,
`CalendarHoliday` and `CalendarExtraHours`, or a kind of your own that
extends `CalendarDatedHours`. It reads its hours on the clock of the zone
you give it (`zone:`), a `Location` of `package:timezone` loaded as
**Time zones** below shows, or with none on the clock of the store it is
asked about, so a stylist in Los Angeles keeps her hours on a calendar
shown in New York. `CalendarAvailabilityRule` refuses a change whose times
leave the calendar's availability, with a `CalendarScheduleClosed`, or that
of a resource the change books, with a `CalendarScheduleUnavailable`.
`CalendarBookingWindowRule` gives each resource a `CalendarBookingWindow`:
a notice, the elapsed time a booking's start lies after now at the
least, and a horizon, the days after today its start may lie on at the
most, refusing with `CalendarScheduleTooSoon` and `CalendarScheduleTooFar`.
A window counts its horizon's days on the clock of the zone it names
(`zone:`), such as that of the site where the resource works, and with none
on the clock of the current time, the store's when `CalendarView` asks.
A resource a rule holds nothing for is not limited by it, and each rule
asks a change of a stored entry only about what it books anew, so a change
that keeps its times is asked only about the resources it adds. Each
rule's range is the change's own times, so a day the store has not read
refuses the change as above. On a day the rules leave a create no slot,
such as a resource's day off, `CalendarController.createOn` and Month's
long press report the hours' first step, as wherever the booking rules
admit none. The kit's entry form names each refusal in words of its own
and refuses Save:

```dart
const ana = Stylist("ana");
final pacific = tz.getLocation("America/Los_Angeles");
final hours = CalendarAvailability(
  weekly: CalendarWeeklyHours.on(
    CalendarWeekdaySet.workweek,
    <CalendarDayHours>[
      CalendarDayHours(9 * 60, 12 * 60),
      CalendarDayHours(13 * 60, 17 * 60),
    ],
  ),
  dated: <CalendarDatedHours>[
    CalendarTimeOff(DateTime(2026, 4, 22)),
    CalendarExtraHours(DateTime(2026, 4, 25), <CalendarDayHours>[
      CalendarDayHours(10 * 60, 14 * 60),
    ]),
  ],
  zone: pacific,
);
final policy = CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
  const NoResourceOverlapsPolicy<String, Stylist>(),
  CalendarAvailabilityRule<String>(
    resources: <CalendarResource, CalendarAvailability>{ana: hours},
  ),
  CalendarBookingWindowRule<String>(
    resources: <CalendarResource, CalendarBookingWindow>{
      ana: CalendarBookingWindow(
        notice: const Duration(hours: 24),
        horizonDays: 30,
      ),
    },
  ),
]);
final eastern = tz.getLocation("America/New_York");
final store = MemoryCalendarStore<String>(zone: eastern);
final check = CalendarScheduleCheck<String>(
  schedule: CalendarSchedule.of(
    tz.TZDateTime(eastern, 2026, 4, 21, 10),
    tz.TZDateTime(eastern, 2026, 4, 21, 11),
    isAllDay: false,
  ),
  rules: CalendarEditRules<String>(
    policy: policy,
    hours: store.hours,
    slotMinutes: 15,
  ),
  now: CalendarNow(
    time: tz.TZDateTime(eastern, 2026, 4, 20, 8),
    today: tz.TZDateTime(eastern, 2026, 4, 20),
  ),
  resources: <CalendarResource>{ana},
  booked: store,
);
// check.problems holds one CalendarScheduleUnavailable: 10:00 in New York
// is 07:00 in Los Angeles, before Ana's hours.
```

**Repeating hours.** Hours that keep a pattern of their own, such as every
other Friday afternoon, are `CalendarRepeatingHours`, given through
`repeating:`: a recurrence rule, as a series takes, a first date the rule
makes, a `CalendarRecurrenceEnd`, never, on a date or after a count, and the
stretches they add. On each date the rule makes within its ending, their
stretches join that weekday's weekly hours, and the dated exceptions fold
over the union; the entries may be given in any order. A first date the
rule does not make, or an ending before it, throws an `ArgumentError`. A
store tells a changed availability from an unchanged one by `==`, so a rule
kind of your own needs value equality, an `==` and a `hashCode` of its
fields, for an availability holding it to read as unchanged. Repeating hours
only add, so time off on a pattern is written by shaping the hours: weekly
hours without the afternoon, say, and repeating hours that add it back:

```dart
final fridays = CalendarAvailability(
  weekly: CalendarWeeklyHours(
    friday: <CalendarDayHours>[CalendarDayHours(9 * 60, 12 * 60)],
  ),
  repeating: <CalendarRepeatingHours>[
    CalendarRepeatingHours(
      rule: CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[4]),
        interval: 2,
      ),
      firstDate: DateTime(2026, 12, 11),
      hours: <CalendarDayHours>[CalendarDayHours(13 * 60, 17 * 60)],
    ),
  ],
);
// Every Friday from 09:00 to 12:00, and every other Friday from
// 2026-12-11 also from 13:00 to 17:00.
```

**Availability from a data source.** Where your hours live with your
bookings, as on a booking server, your data source can answer them too: a
`CalendarDataSource` that also implements `CalendarAvailabilitySource`
answers `readAvailability` with a `CalendarSourceAvailability`, each
resource's `CalendarAvailability` and the calendar's, as they hold over the
device days a `CachingCalendarStore` asks for. The store asks for them in
the same read as those days' entries, so a day is read once both answers
have arrived, and a failure of either fails the read. A
`CalendarAvailabilityRule` whose `fromReader` is true reads the
availability the store holds beside its own values, each limiting a
change, and a resource neither gives hours for is not limited. Where such
a rule asks about a change, a day of its times whose availability the
store does not know, one it has not read or one it marks `readFailed`,
refuses it with a `CalendarScheduleUnreadDays`; `CalendarEditRules.firstSlot`
and the default slot search below look for slots within the availability
the store holds. Announce a change of the hours on the stream of changes
you give the store, as a `CalendarAvailabilityDaysChanged` of the days it
changed or a `CalendarAvailabilityChanged` of every day, and the store
reads the changed days again:

```dart
/// A data source that keeps your salon's bookings and your stylists' hours,
/// here in memory.
final class SalonSource
    implements CalendarDataSource<String>, CalendarAvailabilitySource {
  SalonSource(this.hours);

  /// Each stylist's hours.
  final Map<CalendarResource, CalendarAvailability> hours;

  final Map<String, CalendarEntry<String>> _entries =
      <String, CalendarEntry<String>>{};
  int _lastId = 0;

  @override
  Future<List<CalendarEntry<String>>> read(
    DateTime first,
    DateTime last,
  ) async {
    final end = CalendarDates.addDays(last, 1);
    return <CalendarEntry<String>>[
      for (final entry in _entries.values)
        if (entry.start.isBefore(end) && entry.end.isAfter(first)) entry,
    ];
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(
    DateTime first,
    DateTime last,
  ) async {
    return CalendarSourceAvailability(resources: hours);
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) async {
    _lastId += 1;
    final entry = draft.copyWith(id: "$_lastId");
    _entries[entry.id!] = entry;
    return entry;
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) async {
    _entries[entry.id!] = entry;
    return entry;
  }

  @override
  Future<void> delete(String id) async {
    _entries.remove(id);
  }
}
```

A search over a store on that source then finds Ana's slots within the
hours the source gives her:

```dart
const ana = Stylist("ana");
final store = CachingCalendarStore<String>(
  dataSource: SalonSource(<CalendarResource, CalendarAvailability>{
    ana: CalendarAvailability(
      weekly: CalendarWeeklyHours.on(
        CalendarWeekdaySet.workweek,
        <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
      ),
    ),
  }),
);
final search = CalendarStoreSlotSearch<String>(
  reader: store,
  rules: CalendarEditRules<String>(
    policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      const NoResourceOverlapsPolicy<String, Stylist>(),
      CalendarAvailabilityRule<String>(fromReader: true),
    ]),
    hours: store.hours,
    slotMinutes: 15,
  ),
  now: () {
    return CalendarNow(
      time: DateTime(2026, 4, 20, 8),
      today: DateTime(2026, 4, 20),
    );
  },
);
final slots = await search.searchSlots(
  CalendarSlotQuery(
    length: const Duration(minutes: 45),
    resources: const <CalendarResource>[ana],
    from: DateTime(2026, 4, 21),
    days: 7,
  ),
);
// slots: Ana at 09:00 on Tuesday, the first hour the source gives her.
```

**Sources on a site's clock.** Where your server keeps its bookings on the
clock of a site rather than the device's, implement `CalendarZonedDataSource`
in place of `CalendarDataSource`, with `CalendarZonedAvailabilitySource`
beside it where it keeps hours too, and give it to
`CachingCalendarStore.zoned` with the site's zone. The store asks it for the
days of the store's zone, each read stated in one `CalendarZonedRead`: the
zone, the day starts of the first and last dates on its clock, and `end`, the
day start after the last, the same instance given to every call of a read.
A read answers the timed entries with a part in the instants from `first` to
`end`, and the all-day entries by their dates, which an all-day entry keeps on every
clock. No day or time passes between the store and the source on the
device's clock: a write sends its entry in `TZDateTime`s of the store's zone,
and every time the source answers is a `TZDateTime`, of any zone, taken at its
instant, an all-day entry on its dates; a plain `DateTime` it answers fails
the read or the write with an `ArgumentError`. Announce a change of the
source's days as a `CalendarZonedDaysChanged`, or of its hours as a
`CalendarZonedAvailabilityDaysChanged`, each naming its zone, and the store
reads again the days of its own clock that those days' instants touch, and
their dates. The store's zone moves to any named zone, whose days the source
is then asked for, but never to the device's clock: its `allowsDeviceZone` is
false, and setting its zone to null throws an `ArgumentError`. Either
constructor throws an `ArgumentError` for a source of both clocks' interfaces.

```dart
/// A data source over your site's server, which keeps its bookings on the
/// site's clock, here in memory.
final class SiteSource implements CalendarZonedDataSource<String> {
  final Map<String, CalendarEntry<String>> _entries =
      <String, CalendarEntry<String>>{};
  int _lastId = 0;

  /// A timed entry by its instants, and an all-day entry by its dates,
  /// which it keeps on every clock.
  @override
  Future<List<CalendarEntry<String>>> read(CalendarZonedRead read) async {
    final firstDay = CalendarDates.dayNumber(read.first);
    final lastDay = CalendarDates.dayNumber(read.last);
    return <CalendarEntry<String>>[
      for (final entry in _entries.values)
        if (entry.isAllDay
            ? CalendarDates.dayNumber(entry.start) <= lastDay &&
                  CalendarDates.dayNumber(entry.end) > firstDay
            : entry.start.isBefore(read.end) && entry.end.isAfter(read.first))
          entry,
    ];
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) async {
    _lastId += 1;
    final entry = draft.copyWith(id: "$_lastId");
    _entries[entry.id!] = entry;
    return entry;
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) async {
    _entries[entry.id!] = entry;
    return entry;
  }

  @override
  Future<void> delete(String id) async {
    _entries.remove(id);
  }
}
```

A create through a store on New York's clock over that source comes back on
that clock:

```dart
final site = tz.getLocation("America/New_York");
final store = CachingCalendarStore<String>.zoned(
  dataSource: SiteSource(),
  zone: site,
);
final opening = await store.create(
  CalendarEntry<String>(
    start: tz.TZDateTime(site, 2026, 3, 9, 9),
    end: tz.TZDateTime(site, 2026, 3, 9, 10),
    title: "Opening",
    color: const Color(0xFF3366CC),
    payload: "site",
  ),
);
// opening.start: 09:00 on New York's clock, as the source stored it,
// whatever zone the device is in.
```

**Slot search.** A `CalendarSlotSearch` answers a `CalendarSlotQuery` with
the first free slots of a length, as `CalendarSlot`s booking one of the
query's resources, or none, on its days, in the order of their starts, two
that start together in the query's resource order. A slot is free where a
create of its times booking its resource is admitted and no entry the
create is tested against shares its time. `CalendarStoreSlotSearch` is the
default over a store and the edit rules: on each day from the later of the
query's first day and today, it searches each resource within the hours
its availability rules give it and its booking windows admit, slot by slot
as a create on the day looks for one, and reads the days it needs through
the store, waiting for the unread ones and failing with the error of a
read that fails. A search of your own, such as one asking your server,
extends `CalendarSlotSearch`:

```dart
/// A slot search that asks your server.
final class ServerSlotSearch extends CalendarSlotSearch {
  const ServerSlotSearch(this.ask);

  /// Sends the query to the server and reads its answer.
  final Future<List<CalendarSlot>> Function(CalendarSlotQuery query) ask;

  @override
  Future<List<CalendarSlot>> searchSlots(CalendarSlotQuery query) {
    return ask(query);
  }
}
```

Give it to `CalendarView` as its `slotSearch`, or to the kit's
`CalendarWorkspace`, and the calendar's controller asks it through
`searchSlots` (`CalendarController.searchSlots`); with none, the controller
asks a `CalendarStoreSlotSearch` over the calendar's store, the rules its
creates ask and its clock. The default runs on a store of its own too:

```dart
const ana = Stylist("ana");
final store = MemoryCalendarStore<String>();
await store.create(
  CalendarEntry<String>(
    start: DateTime(2026, 4, 21, 9),
    end: DateTime(2026, 4, 21, 10),
    title: "Trim",
    color: const Color(0xFF3366CC),
    payload: "salon",
    resources: <CalendarResource>{ana},
  ),
);
final search = CalendarStoreSlotSearch<String>(
  reader: store,
  rules: CalendarEditRules<String>(
    policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      const NoResourceOverlapsPolicy<String, Stylist>(),
      CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{
          ana: CalendarAvailability(
            weekly: CalendarWeeklyHours.on(
              CalendarWeekdaySet.workweek,
              <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
            ),
          ),
        },
      ),
    ]),
    hours: store.hours,
    slotMinutes: 15,
  ),
  now: () {
    return CalendarNow(
      time: DateTime(2026, 4, 20, 8),
      today: DateTime(2026, 4, 20),
    );
  },
);
final slots = await search.searchSlots(
  CalendarSlotQuery(
    length: const Duration(minutes: 45),
    resources: const <CalendarResource>[ana],
    from: DateTime(2026, 4, 21),
    days: 7,
    count: 3,
  ),
);
// slots: Ana at 10:00, 10:15 and 10:30 on Tuesday, after her trim.
```

**Recurrence.** A `CalendarSeries` repeats an entry on a
`CalendarRecurrenceRule`: every n days (`CalendarDailyRecurrence`), chosen
weekdays every n weeks (`CalendarWeeklyRecurrence`), a day of the month every
n months (`CalendarMonthlyRecurrence`), the nth or nth-from-last weekday every
n months (`CalendarMonthlyWeekdayRecurrence`), a month and day every n years
(`CalendarYearlyRecurrence`), or a kind of your own that extends
`CalendarRecurrenceRule`, in a class you declare `final` or `base`, and
implements `firstDayFrom`. A date a month or a year lacks, such as the 31st or
February 29, makes no occurrence. A series ends as its `CalendarRecurrenceEnd`
says: never, on a date, or after a count of the dates its rule makes, a
cancelled one included. You build it from its first occurrence's times, or
from a first date, a start minute and a length in wall minutes
(`CalendarSeries.wall`), on the clock of the zone it names, or else of the
store that holds it. A start the clock skips moves later by the gap's length,
a start it repeats is its first pass, and each occurrence lasts the series'
length in wall minutes.

Give series to a `MemoryCalendarStore` at construction (`series:`) or later
through its `series`. Its reads answer each occurrence as an entry, so
`CalendarView` and the slot search show and read occurrences as they do
entries. An occurrence's entry carries its `occurrenceKey`, a
`CalendarOccurrenceKey` of the series' id and the occurrence's original date,
and the id that key forms, `"<series id>@<yyyy-mm-dd>"`. The id stays the
occurrence's when the series' times of day change in place; a change of the
series' dates gives each occurrence the id of its new date, and a split gives
the occurrences from its first date the new series' id, those before it
keeping theirs. The store's writes of an
occurrence's entry, `create`, `update`, `requestMove` and `requestDelete`,
change that occurrence alone, so the calendar's gestures and the kit's forms
edit one occurrence. `onSeriesChanged` reports each change a write makes to a
series, a write of one occurrence included, and `onChanged` only the writes of
entries the store holds as entries.

Its series writes reach further. `createSeries` stores a new series,
`updateOccurrences` writes a `CalendarOccurrenceEdit`, an occurrence's edited
entry with a `CalendarEditScope` and, where you give them, a new rule and
ending, and `deleteOccurrences` writes a `CalendarOccurrenceDelete`, an
occurrence's id with a scope: `thisOccurrence` reaches the
occurrence alone, `thisAndFollowing` ends the series before the occurrence's
date and starts a new series from it carrying the change, and `all` changes
the series in place. An occurrence keeps what was changed on it alone, and
under a `HistoryLockPolicy` a write of `thisAndFollowing` or `all` applies from
the first occurrence the lock leaves free. Each write checks the occurrences
it writes under the policy and booking rules of its `CalendarSeriesRules`,
through `horizonDays` from the later of today and the first it writes, 365 by
default. A write the rules refuse fails with a
`CalendarSeriesRefusedException` naming each refused occurrence's
`CalendarOccurrenceCheck`, storing nothing of the write; one they admit
completes with a `CalendarSeriesWrite` of the series it stored, changed or
ended, those it removed whole, and the occurrences they warned of. A
`CachingCalendarStore.zoned` over a source that is also a
`CalendarZonedSeriesSource` holds its series, reading them with its entries
and writing them through that source, while any other `CachingCalendarStore`
may hold none: its `allowsSeries` is false, and its series writes fail with an
`UnsupportedError`. A weekly trim, one of its
occurrences moved alone, and the trims from January moved to 10:00:

```dart
const ana = Stylist("ana");
final eastern = tz.getLocation("America/New_York");
final store = MemoryCalendarStore<String>(
  zone: eastern,
  series: <CalendarSeries<String>>[
    CalendarSeries<String>(
      id: "trim",
      start: tz.TZDateTime(eastern, 2026, 12, 7, 9),
      end: tz.TZDateTime(eastern, 2026, 12, 7, 10),
      rule: CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[0]),
      ),
      ending: CalendarRecurrenceEnd.afterCount(10),
      title: "Trim",
      color: const Color(0xFF3366CC),
      payload: "salon",
      resources: <CalendarResource>{ana},
    ),
  ],
);
final second = store.storedEntry("trim@2026-12-14")!;
await store.requestMove(
  second.copyWith(
    start: tz.TZDateTime(eastern, 2026, 12, 14, 11),
    end: tz.TZDateTime(eastern, 2026, 12, 14, 12),
  ),
);
final fifth = store.storedEntry("trim@2027-01-04")!;
final write = await store.updateOccurrences(
  CalendarOccurrenceEdit<String>(
    entry: fifth.copyWith(
      start: tz.TZDateTime(eastern, 2027, 1, 4, 10),
      end: tz.TZDateTime(eastern, 2027, 1, 4, 11),
    ),
    scope: CalendarEditScope.thisAndFollowing,
  ),
  CalendarSeriesRules<String>(
    editRules: CalendarEditRules<String>(
      policy: const NoResourceOverlapsPolicy<String, Stylist>(),
      hours: store.hours,
      slotMinutes: 15,
    ),
    now: CalendarNow(
      time: tz.TZDateTime(eastern, 2026, 12, 6, 12),
      today: tz.TZDateTime(eastern, 2026, 12, 6),
    ),
  ),
);
// December 14's trim alone is at 11:00, its id still "trim@2026-12-14".
// write.series: "trim", now ending on January 3, and "series-1", its
// last six trims, at 10:00 from January 4.
```

Ask a store what it takes before you write. `occurrenceEditOptions` answers,
for a `CalendarOccurrenceEdit` under its `CalendarSeriesRules`, a
`CalendarOccurrenceEditOptions`: the `scopes` under which `updateOccurrences`
would not refuse the edit before checking it, whatever scope the edit names;
`mayChangeRule`, whether a repeat changed from the occurrence may be written;
`movedDays`, the days the write moves the series' dates by; and the series'
`rule` and `ending` from the occurrence on, an ending after a count less the
dates the series makes before the occurrence's date, as a repeat field shows
them. `occurrenceDeleteOptions` answers, for a `CalendarOccurrenceDelete`, a
`CalendarOccurrenceDeleteOptions` of the `scopes` under which
`deleteOccurrences` would not refuse it before checking it.
Each answers synchronously from the steps the write runs, changing nothing
beyond what the store's own reads do, reading nothing through a source and
asking no booking rule: it reads the occurrence as `storedEntry` does, which in
a caching store may report a series rule's throw and, after the call, read
again the days that throw leaves without the series' occurrences. Each is null
where the store may hold no series or holds no live occurrence of the id, a
caching store also where it holds no record of the series. A rule and an
ending an edit gives apply from the written series' first date; with
`repeatFromOccurrence: true` they are stated from the edited occurrence on, as
the answer states them: the series written makes, from the occurrence's moved
date on, the dates they make for a series first on that date, and a write
whose series would not make that date, or whose ending on a date lies before
it, is refused with an `ArgumentError`. A `CalendarStore` of your own that
stores a write within the call writes series by mixing in
`CalendarSeriesTemplate` and implementing its `commitSeriesEdit`, which stores
a `CalendarSeriesEdit` whole, the series it stores, changes or ends, those it
removes and the plain entries it detaches, and notifies: the template's
`createSeries`, `updateOccurrences` and `deleteOccurrences` then refuse, check
and store as those of `MemoryCalendarStore`, which writes through it, and the
options query answers what they take.

**Series on your server.** Where your server stores series, implement
`CalendarZonedSeriesSource` on the object that is your
`CalendarZonedDataSource`, and a `CachingCalendarStore.zoned` over it holds
them: its `allowsSeries` is true, each read asks `readSeries`, given the same
`CalendarZonedRead` as the entries, for every series making a live occurrence
in the read's instants, and the store answers their occurrences as entries, as
the in-memory store does. Each series write, and each `create`, `update`,
`requestMove` or `requestDelete` of an occurrence's entry, sends `writeSeries`
one `CalendarZonedSeriesSourceWrite`: the series the write stores, changes or
ends, whole, a series it adds with no id; the series it removes whole; and the
entries it detaches from their series, each with no id. The source stores the
write whole or nothing, and answers a write of the same kind, giving each
series and entry it added its id, a series' id one it never gave a series
before, a removed one included. `readSeries` answers the series as the source
stored them when the read was sent. Every series passing between them names a
zone, and the times of its occurrences' own changes are `TZDateTime`s. While a
write of a series is in flight, a write on another of its occurrences fails
with a `CalendarWritePendingException`. A series write checks the occurrences
it writes as the in-memory store's does, reading through the source the days
its check needs; a source that checks them too refuses a write by failing with
a `CalendarSeriesRefusedException` of the occurrences that conflict, and the
write fails with it, storing nothing of the write. A source that books each
occurrence only as its day comes within some days of today declares them as
`rollingHorizonDays`, and past them the store's check asks no booking rule
whose `appliesPastRollingHorizon` is false, a booking window among them, and
every other rule as of any occurrence.
A write naming an occurrence the store does not hold, once the store has read
the days around its date, fails with a `CalendarOccurrenceMissingException`.
An id of an occurrence's form, `<series id>@<yyyy-mm-dd>`, names an
occurrence, so give the plain entries you create over a series source ids of
another form.
Announce a change of a series as a `CalendarSeriesPut` of the whole series, or
a `CalendarSeriesRemoved` of its id, which the store applies without a read.

```dart
/// A data source over your studio's server, which keeps its bookings and
/// its series on the studio's clock, here in memory.
final class StudioSource
    implements
        CalendarZonedDataSource<String>,
        CalendarZonedSeriesSource<String> {
  StudioSource(Iterable<CalendarSeries<String>> series) {
    for (final one in series) {
      _series[one.id!] = one;
    }
  }

  final Map<String, CalendarEntry<String>> _entries =
      <String, CalendarEntry<String>>{};
  final Map<String, CalendarSeries<String>> _series =
      <String, CalendarSeries<String>>{};
  int _lastId = 0;

  /// Each write of series it stored, as it answered it.
  final List<CalendarZonedSeriesSourceWrite<String>> written =
      <CalendarZonedSeriesSourceWrite<String>>[];

  String _nextId() {
    _lastId += 1;
    return "$_lastId";
  }

  /// A timed entry by its instants, and an all-day entry by its dates,
  /// which it keeps on every clock.
  @override
  Future<List<CalendarEntry<String>>> read(CalendarZonedRead read) async {
    final firstDay = CalendarDates.dayNumber(read.first);
    final lastDay = CalendarDates.dayNumber(read.last);
    return <CalendarEntry<String>>[
      for (final entry in _entries.values)
        if (entry.isAllDay
            ? CalendarDates.dayNumber(entry.start) <= lastDay &&
                  CalendarDates.dayNumber(entry.end) > firstDay
            : entry.start.isBefore(read.end) && entry.end.isAfter(read.first))
          entry,
    ];
  }

  /// Every series it keeps: a source may answer series with no occurrence
  /// in the read.
  @override
  Future<List<CalendarSeries<String>>> readSeries(
    CalendarZonedRead read,
  ) async {
    return _series.values.toList();
  }

  /// Stores [write] whole, giving an id to each series it adds and to each
  /// entry it detaches, and answers what it stored.
  @override
  Future<CalendarZonedSeriesSourceWrite<String>> writeSeries(
    CalendarZonedSeriesSourceWrite<String> write,
  ) async {
    final stored = CalendarZonedSeriesSourceWrite<String>(
      series: <CalendarSeries<String>>[
        for (final series in write.series)
          series.id == null ? series.copyWith(id: _nextId()) : series,
      ],
      removed: write.removed,
      detached: <CalendarEntry<String>>[
        for (final entry in write.detached) entry.copyWith(id: _nextId()),
      ],
    );
    for (final series in stored.removed) {
      _series.remove(series.id);
    }
    for (final series in stored.series) {
      _series[series.id!] = series;
    }
    for (final entry in stored.detached) {
      _entries[entry.id!] = entry;
    }
    written.add(stored);
    return stored;
  }

  /// None: it books every occurrence when it stores a series.
  @override
  int? get rollingHorizonDays {
    return null;
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) async {
    final entry = draft.copyWith(id: _nextId());
    _entries[entry.id!] = entry;
    return entry;
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) async {
    _entries[entry.id!] = entry;
    return entry;
  }

  @override
  Future<void> delete(String id) async {
    _entries.remove(id);
  }
}
```

A studio's weekly standup, through a store on New York's clock over that
source, with one of its occurrences moved:

```dart
final studio = tz.getLocation("America/New_York");
final standup = CalendarSeries<String>(
  id: "standup",
  start: tz.TZDateTime(studio, 2026, 12, 7, 9),
  end: tz.TZDateTime(studio, 2026, 12, 7, 10),
  rule: CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(const <int>[0]),
  ),
  zone: studio,
  title: "Standup",
  color: const Color(0xFF3366CC),
  payload: "studio",
);
final source = StudioSource(<CalendarSeries<String>>[standup]);
final store = CachingCalendarStore<String>.zoned(
  dataSource: source,
  zone: studio,
);
store.show(DateTime(2026, 12, 7), DateTime(2026, 12, 13));
final moved = await store.requestMove(
  standup
      .occurrenceOn(DateTime(2026, 12, 7))!
      .copyWith(
        start: tz.TZDateTime(studio, 2026, 12, 7, 11),
        end: tz.TZDateTime(studio, 2026, 12, 7, 12),
      ),
);
// moved: standup@2026-12-07 at 11:00 to 12:00 on New York's clock, the
// occurrence's own time. source.written: one write, of the standup
// series holding that change.
```

**Conflict reports.** A `CalendarConflictReport` reports the entries that
conflict with other bookings: its `conflictsBetween` answers a
`CalendarConflictQuery` of a range of days, the occurrences of series alone
or, with `includesPlainEntries`, the plain entries too, with a
`CalendarEntryConflict` of each entry a policy's booking rules refuse as it
stands, the entry and every refusal of it. `CalendarStoreConflictReport` is
the default, over any `CalendarEntryReader`, a store or your own reader over
several, and a policy: it asks each timed entry with a part in a day of the
range the reader has read, as a change keeping its times, of the overlap
rule and every other booking rule, so a capacity or buffer rule reports
what crowds the entry, and where a rule's range holds a day the reader has
not read, the conflict lists it as a `CalendarScheduleUnreadDays`, telling
you which days to read; it answers in the reader's order, and works the
answer out when asked. A store that may hold series (`allowsSeries`)
answers through it: give its `conflictPolicy` a policy, which notifies the
store's listeners when it changes, and `occurrenceConflictsBetween` answers
a `CalendarOccurrenceCheck` of each occurrence the report names, with its
problems, in the order of the occurrences' starts. So under
`NoResourceOverlapsPolicy` an occurrence conflicts with an entry sharing
one of its resources and its time, while under `NoOverlapsPolicy` it
conflicts with every timed entry sharing its time, one booked on no
resource or on another resource included.

## Calendar

`CalendarView` shows your entries in Agenda, Day, Week and Month views,
under a header that names the month and switches between them. It is
experimental: its API may change in any release, a patch release
included, until it is declared stable. Its API is what
`package:widgets_extended/widgets_extended.dart` shows; any other name its
files declare is internal.

An entry is a `CalendarEntry<T>`: an id, null for a draft no store holds
yet, a start and an exclusive end on whole minutes, on the device's clock
or, in a store given a zone, on that zone's clock, a title, a colour, a
payload of your own type, and the resources it is booked on, a set of your
own `CalendarResource` kinds, none by default. An entry is timed unless you
construct it with `isAllDay: true`. An all-day entry's start and end are
the starts of their days, a local midnight on the device's clock and on a
zone's clock the first instant it reads that date, its end the start of the
day after its last day, so one over April 21 runs from
`DateTime(2026, 4, 21)` to `DateTime(2026, 4, 22)`; a timed entry from a
midnight to a midnight stays timed and draws in the grid. The constructor
throws an `ArgumentError`, in a release build as in a debug one, for a
plain UTC or part-minute time, an end not after its start, or an all-day
time that is not the start of its day on its clock. The calendar reads its
entries from a store, which you create and dispose:

```dart
final store = MemoryCalendarStore<String>(
  entries: <CalendarEntry<String>>[
    CalendarEntry<String>(
      id: "standup",
      start: DateTime(2026, 4, 21, 9),
      end: DateTime(2026, 4, 21, 10),
      title: "Standup",
      color: const Color(0xFF3366CC),
      payload: "team",
    ),
  ],
);

// In a build method:
CalendarView<String>(store: store);
```

**All-day entries from other calendars.** Google Calendar gives an all-day
event `start.date` and `end.date` and a timed one `start.dateTime` and
`end.dateTime`; iCalendar (RFC 5545) gives an all-day event DTSTART and
DTEND of value type DATE and a timed one DATE-TIME; Apple EventKit marks an
all-day event with `EKEvent.isAllDay`. The date forms and an
`EKEvent.isAllDay` of true map to `isAllDay: true`, the others to `false`.
An all-day entry ends at the start of the day after its last day on its
store's clock: Google's `end.date` and iCalendar's DATE DTEND are exclusive
ends, that day already, and map as they are; for an all-day `EKEvent`,
whose reference states no such rule for `endDate`, end the entry at the
midnight after the event's last day. Build an all-day entry's start and
end from the dates' year, month and day, `DateTime(year, month, day)`: an
all-day date is a local date, never converted through UTC, and EventKit
returns an all-day event's dates in the default time zone. A timed value
is an instant, converted to local time, or to the store's zone where it
has one.

**Stores.** `MemoryCalendarStore` holds the entries you give it and applies
each write within the call. `CachingCalendarStore` reads by days through
your `CalendarDataSource` (`read`, `create`, `replace` and `delete`), keeps
showing what it holds while it reads changed days again, marks such a day
`readFailed`, which fails the shown range, where that read fails, and
applies the changes a stream of `CalendarSourceChange`s announces, if you
give one; a change of a kind it does not know, such as a
`CalendarSourceChange` subclass of your own, it takes as a
`CalendarAllChanged`;
`invalidate` and `refresh` tell it that entries changed at the source, so
it reads those days again. A store of your own extends `CalendarStore`
and answers entries in the order `compareCalendarEntries` gives. Every
store is a `CalendarEntryReader`, its read side: a reader of your own,
such as one filtering a store, extends `CalendarEntryReader`, forwards
`addStaleDaysListener` and `removeStaleDaysListener` to the readers it
reads, answers `isStale` from theirs, and is created once and kept across
builds, as a store is.
`CalendarDates` holds the civil-date helpers the calendar counts days and
minutes with, such as `addDays` and `dayNumber`.

**Time zones.** A store reads its days, times and hours on the device's
clock unless you give it a `Location` of `package:timezone`, at construction
(`zone:`) or later (`store.zone = location`); it then files, reads, writes and
limits entries on that zone's clock, and another zone refiles its entries and
notifies once. Timed entries read back at the same instants with fields on the
zone's clock, all-day entries stay on their dates, and a `CalendarDataSource`
keeps reading and writing device days and plain local times, so a source needs
no change. A `CalendarZonedDataSource` and a `CalendarZonedAvailabilitySource`
are asked for the days of the store's zone instead, in `TZDateTime`s, and a
store over one refuses a null zone (see **Sources on a site's clock** above).
A time the zone cannot represent fails only the operation that holds it, with
an `ArgumentError`. You import `package:timezone` and load its data yourself:

```dart
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

tz.initializeTimeZones();
final zone = tz.getLocation("America/Havana");
final store = MemoryCalendarStore<String>(zone: zone);
await store.create(
  CalendarEntry<String>(
    id: "standup",
    start: tz.TZDateTime(zone, 2026, 4, 21, 9),
    end: tz.TZDateTime(zone, 2026, 4, 21, 10),
    title: "Standup",
    color: const Color(0xFF3366CC),
    payload: "team",
  ),
);
```

Load `latest.dart` or `latest_all.dart`, not `latest_10y.dart`, which holds
rules only for the five years before and after its release, and pass no zone
rather than `tz.local`, which is UTC after the data loads, not the device's
zone.
`CalendarView` draws on its store's zone: each view files, places and labels
entries and reads the clock on that zone's clock, and the days and times it
reports are `TZDateTime`s of the zone. A zone given later keeps the selected
date, moves today, ends the drags in flight and moves the entries as any store
change does. Over a `CachingCalendarStore`, give a store whose users switch
zones `readAhead: 2`, so it keeps the shown days read across a change once its
reads have answered; with none, the days the new zone's re-read has not
answered show the loading state.

`CalendarZonePanel` is an inline list from which a user picks that zone. Its
first list shows the device's zone, then the zones the user added, which a
`CalendarZoneController` holds; a tap reports a zone through `onChanged`, null
for the device's, and each added zone has a button that removes it. Its pill
opens a second list of every loaded zone, or of the `zones` you give it,
sorted by id and filtered by city and id as the user types, where a tap adds
a zone or removes an added one. The panel draws in the calendar's theme, takes
its words from `CalendarLocalizations` and fills the height its parent gives;
its search field's text menu takes Material's words, as the view menu does
(see **Look and words**). Over a store that refuses the device's zone, such
as a `CachingCalendarStore.zoned`, pass
`offersDeviceZone: store.allowsDeviceZone` and a controller holding the
store's zone: the panel then lists no device row and keeps the zone it marks
from removal, so it reports no null, and the user can return to that zone.
Beside a calendar, rebuilt with the store:

```dart
final zones = CalendarZoneController(
  zones: <Location>[tz.getLocation("Asia/Tokyo")],
);
final store = MemoryCalendarStore<String>();
final app = MaterialApp(
  home: Scaffold(
    body: Row(
      children: <Widget>[
        SizedBox(
          width: 320.0,
          child: ListenableBuilder(
            listenable: store,
            builder: (context, child) {
              return CalendarZonePanel(
                value: store.zone,
                controller: zones,
                onChanged: (zone) {
                  store.zone = zone;
                },
              );
            },
          ),
        ),
        Expanded(child: CalendarView<String>(store: store)),
      ],
    ),
  ),
);
```

`CalendarTimePicker` is an inline panel from which a user picks a time of
day: an Hour column, a Minute column and on the 12-hour clock an AM/PM
column, each scrolling and snapping its selected row onto a pill behind its
centre row, and a Clear, which reports null, where you set `clearable`. The
AM/PM column takes the gestures and keys the other columns take, so Space
and Enter do not switch its half. Set `showMinutes` to false to pick whole
hours, or `showHours` to false to pick minutes within the value's hour, or
`min`'s where the value is null, with no AM/PM column; one of the two must
show. Its value is a minute after
midnight, 0 to 1440, where 1440 is the 24:00 that ends a day, or null for no
time. It offers only the times from `min` to `max` whose hour is a multiple
of its `hourStep` (1 to 23, counted from midnight) and whose minute is a
multiple of its `minuteStep`, and 24:00 whatever the `hourStep`; it draws
the ones your `isEnabled` refuses disabled, always shows its value, and
reports a pick through `onChanged` once its columns come to rest. It opens
no route: put it where your form shows it, a parent that asks its intrinsic
sizes, such as a dialog, included. Its columns share a bounded width
equally, and are otherwise 72 logical pixels wide each, or as wide as the
AM/PM column's rows where they are wider. It draws in the theme
`CalendarTheme.of` gives, the nearest `CalendarTheme` or the built-in one,
and reads no Material theme, so in a Material app put a `CalendarTheme`
above it, of your `CalendarThemeExtension`'s `data` or of
`CalendarThemeExtension.fromColorScheme(scheme).data`.

`CalendarDayPicker` is an inline panel from which a user picks a day: the
calendar card of Agenda and Day, folded into its week row on the week of
`value`, under the month's title, which opens a month picker, and chevrons
that step a week while the card is folded, a month while it is unfolded
and a year in the month picker. The pull tab and a drag down the week row
unfold it into the month, and the pull tab folds it back. A tap on a day,
the selected one included, reports it through `onChanged`, and the picker
shows it selected once you give it as `value`. The chevrons, a swipe of
either strip and a month pick only move the card, unless you set
`headerSelects`, under which a chevron step while folded and a month pick
select a day, as Agenda's do, a pick of the selected day's own month
reporting nothing. A day
before `firstDay` or after `lastDay`, compared by date, or one your
`isEnabled` refuses, draws disabled and takes no tap; the picker asks
`isEnabled` of a day at most once for each predicate and date of `value`,
so give a function not `==` to the last where its answers change. Its
`store` takes a store or any `CalendarEntryReader`: the picker reads its
days and today on the clock of the store's zone, and asks the store to
read the month it shows, so a view over the same store finds those days
read; with no store it reads the device's clock. It shows all
seven weekdays, its weeks starting on the column `firstColumn`, 0 for
Monday to 6 for Sunday, opens no route, and draws in the theme a
`CalendarView` would resolve there, with its words from
`CalendarLocalizations`. A parent that asks its
intrinsic height, such as an `IntrinsicHeight`, gets the height it lays
out at, folded, unfolded or with its month picker open, and as it moves
between them.
By default it pads its sides by 8 logical pixels and centres each day's
circle in its column; set `daysToEdges` to have the circles of the first
and last columns reach its sides instead, so its days line up with the
fields above and below it. It opens on `initialView`, by default folded
with the month picker closed, and reports the view each fold, unfold, and
opening or closing of the month picker turns it to through
`onViewChanged`, as a `CalendarDayPickerView`; keep the last one to open
your next picker on the view the user left.

`CalendarDateTimePicker` is an inline picker of a day and a time of it: a
`CalendarDayPicker`, its date view, and a `CalendarTimePicker` under a row
naming `day`, its time view, which take turns. A control of two segments,
Date and Time, at the end of each view's header switches between them, and
nothing else does: a day picked keeps the date view. Its value is `day` and
`minute`, a minute after midnight on the clock of `store`'s zone, or of the
device without a store, which, as the day picker's, takes a store or any
`CalendarEntryReader`; a tap on a day, the selected one included, reports
that day with the minute through `onChanged`, or with the time of that day
nearest it on
`minuteStep` where the day does not offer the minute, and a pick of a time
reports it with `day`, so take the two together. With a null `minute` it
picks a day alone, showing the date view with no control. Its time view offers the times of `day` from the first
to the last `timeBoundsOf` gives, those `isTimeEnabled` accepts, and of those
the ones the clock reads that day, so a time the clock skips draws disabled.
It opens on the time view where `initialShowsTime` says, reports each switch
through `onShowsTimeChanged`, and takes the day picker's parameters for its
date view, such as `firstDay` and `daysToEdges`, with `isDayEnabled` for
`CalendarDayPicker`'s `isEnabled`. It opens no route: put it where your
form shows it, the content of an `AlertDialog`, which asks its intrinsic
width, included. There, and under an unbounded width, it is as wide as its
views' header rows and time picker need, its days adding nothing; under a
bounded width it takes all of it. It draws in the theme a `CalendarView`
would resolve there, with its words from `CalendarLocalizations`.

**Editing.** With `editable: true`, Week's and Day's blocks move and
resize, and a create gesture reports a `CalendarCreateDetails` through
`onCreateRange`: the range it picked, where its mark is on screen when it
is reported (`globalRect`, in global logical pixels), whether the user
chose the range's length (`userChoseLength`), as a drag in Week or Day
does, the resources the create books (`resources`, the calendar's
`createResources`), and the warnings the policy's booking rules answered
for it (`warnings`). Each view marks a create until that function's future completes:
Week and Day the range, Agenda the gap's row and Month the day. Agenda
has those gap rows, each gap in the hours that no entry covers marked
with a dashed row whose add button reports a create, only with
`showsAgendaGapRows: true` too. A move or
a resize goes to `onMoveRequest`, or, where that is null, straight
to the store's `requestMove`. A tap on an entry in Week, Day or Month
reports through `onEntryTap`, and a card builder of yours that calls
`CalendarCardDetails.onEdit` or `onDelete` reports through
`onEditRequest` or `onDeleteRequest`. The calendar opens no form, and
writes nothing but a move or a resize that no `onMoveRequest` takes. An
`editPolicy` limits the gestures: `HistoryLockPolicy` keeps the past as
it is, `NoOverlapsPolicy` keeps Week's and Day's moves, resizes and
creates off other timed entries' times, `DayLimitPolicy` caps the days a
range covers, and `CalendarEditPolicy.all` combines them. A policy of
your own extends `CalendarEditPolicy`, in a class you declare `final` or
`base`. Its `refusalsOf` refuses a change of a stored entry, given a
`CalendarChange` of the entry and the start, end and kind the change
requests, with one `CalendarScheduleProblem` or more, of a subclass of
your own too: the views keep a move or a resize off the times it
refuses, and `CalendarScheduleCheck.problems` reports its problems.
`admitsChange` answers whether it refuses nothing; a policy overrides
`refusalsOf`, never `admitsChange`, which no view, rule or check asks.
Where its `allowsOverlaps` is false, its `mayOverlap` may still let a
change share time with some entries: the views ask it about each timed
entry a change would share time with, given a `CalendarOverlapCandidate`
of the change's times, the entry it changes and the resources it books;
under the per-resource policy, `NoResourceOverlapsPolicy`, they ask only
about the entries booked on those resources.

**Look and words.** The calendar's Material parts are those of
`package:material_ui`, whose `Theme`, `Material` and
`MaterialLocalizations` are types apart from those of
`package:flutter/material.dart`, so a Material app below is one built on
`material_ui`. A `CalendarThemeData` holds every colour, text style,
motion and icon the views draw. Give it through a `CalendarTheme`, or in a
Material app through a `CalendarThemeExtension`. A Material app with
neither gets one derived from its `ColorScheme`, and any other app the
built-in one: an app still on `package:flutter/material.dart`, whose theme
the calendar cannot read, gives its theme through a `CalendarTheme`.
`CalendarTimePicker`, which stands apart from `CalendarView`, reads only a
`CalendarTheme` above it, and the built-in theme where there is none. In an
app with no `Material` above the calendar, the built-in header puts a
transparent one above itself. The view menu, shown where the calendar lists
more than one view, and the zone panel's search field take Material's few
words of their own, such as Copy and Paste, from the app's
`MaterialLocalizations` of `material_ui`, which a `MaterialApp` gives; in
any other app, one on `package:flutter/material.dart` included, the
calendar puts in US English ones, which an app translates by adding
`material_ui`'s localizations. The block, chip, card, add-button, loading
and failure builders replace what the views draw, and
`CalendarLocalizations` writes every word, in US English by default.

**Testing.** A test drives a real `CalendarController` and fills a
`MemoryCalendarStore` with the entries it needs; a `CachingCalendarStore`
over a fake or mock `CalendarDataSource` tests reads, writes and
failures. `CalendarController`, `CalendarEntryReader`, the stores,
`CalendarEditPolicy` and the localizations are `base` classes, which no
class outside the package implements, so a mock that implements one
does not compile; a spy extends one in a `final` class and overrides what
it records. A store reports a listener's throw through
`FlutterError.reportError` rather than let it fail the call, also in a
plain Dart test with no binding, so a test that expects one sets
`FlutterError.onError`.

`demos/workspace_calendar/` is a complete calendar app on the public API.

## Calendar kit

The calendar kit holds the parts a calendar screen is built from around
`CalendarView`, generic over your entries' payload type. Its barrel,
`package:widgets_extended/calendar_kit/calendar_kit.dart`, is re-exported by
`package:widgets_extended/widgets_extended.dart`. It is experimental: its
API may change in any release, a patch release included, until it is
declared stable.

**Settings.** `CalendarSettings` holds a calendar's settings: the history
lock, whether entries may overlap (they may unless you say otherwise), the
weekdays shown and the one weeks
start on, the hours, the slot and step lengths, the hour labels and Month's
layout. `editPolicyFor<T>()` builds the `CalendarEditPolicy<T>` they give,
with a day limit where you pass one. `showCalendarSettings` opens a
`CalendarSettingsSheet` on them, reporting each change as it is made, so the
calendar behind the sheet shows it. The sheet is six section widgets you can
also place on their own: `CalendarSettingsZoneSection`, whose manage mode
adds and removes the zones of a `CalendarZoneController`, opened and closed
by a `CalendarZoneManagingController` where you hold one, over
`CalendarSettingsDaysSection`, `CalendarSettingsSlotSection`,
`CalendarSettingsStepSection`, `CalendarSettingsHoursSection` and
`CalendarSettingsOverlapSection`.

**Schedules.** `CalendarScheduleEditor<T>` edits an entry's start and end,
or its days for an all-day entry, with the calendar's day and time pickers,
under the rules of a `CalendarScheduleCheck<T>`. Around it,
`CalendarScheduleHeading<T>` shows a form's title, the schedule's length and
its zone, `CalendarScheduleSummary<T>` writes the schedule in a band above
the page while you show it, as a form does once the editor scrolls out of
view, and `CalendarScheduleOverlapNotice<T>` shows the entries the schedule
overlaps, each card in the style your `entryStyleOf` gives its entry.

**Theme.** The parts draw with a `CalendarKitThemeData`: the nearest
`CalendarKitTheme`'s, else a `CalendarKitThemeExtension` in your
`ThemeData`, else defaults derived from the ambient calendar theme and your
`ColorScheme`. Its motions are off where the platform asks for no
animations.

**Words.** Each word the parts show that `CalendarLocalizations` lacks comes
from `CalendarKitLocalizations`, in US English by default
(`DefaultCalendarKitLocalizations`): to change them, extend it in a class you
declare `final` or `base` and add a `LocalizationsDelegate` of it to your
app's delegates. The words the calendar already has, such as the zone search
hint and All day, come from `CalendarLocalizations`.

**Workspace.** `CalendarWorkspace<T>` is the body of a calendar screen: a
`CalendarView` with the built-in header and a settings button, the settings
sheet, the entry forms, the delete confirmation, and snack bars that say why
a create or a write failed. It builds no `Scaffold` or app bar. Its state
that outlives a build is a `CalendarWorkspaceController<T>`, which you make
over your store, or with `CalendarWorkspaceController.caching` over your
data source, or `CalendarWorkspaceController.zoned` over a
`CalendarZonedDataSource` on the zone you name, whose settings sheet then
offers no device zone and marks that zone's chip, and dispose; it holds the
calendar's controller, the zones and the settings, and your add button calls
its `createOnSelectedDay()`. You
supply the store or data source, the payload type, a form delegate, the
entry style and your theme values, with a draft payload and colour for new
entries and the view builders beside them, and you keep your own
`Scaffold`, app bar and add button around it. Where you give
`draftKindsOf`, each create opens on a picker of the `CalendarEntryKind`s
it returns, each a label, a payload, a colour and an optional icon and
description, and a tap on one grows the sheet into the form on a draft of
that kind, headed with the kind's name, whose Back returns to the picker
keeping the times. The form's fields show under their labels, in boxes
like the schedule's Start and End rows, through `CalendarLabeledFormField`,
which a delegate of your own can use for its fields too.

**Recurrence.** Give `CalendarWorkspace`, or `CalendarEntryForm` and its
create and edit openers, `offersRepeat: true`, and over a store that allows
series the create form shows a `CalendarRepeatField`, whose value is a
`CalendarRepeat`; Save then creates the series, checked over
`seriesHorizonDays`. Moving, resizing, saving or deleting an occurrence asks
which occurrences the change reaches through `showCalendarEditScopeChoice`.
`calendarRecurrenceSummaryOf` words a `CalendarRepeat`, and the default and
styled entries mark an occurrence with `CalendarThemeData.repeatIcon`.

`demos/workspace_calendar/` is the reference app built that way: its screen
is a `CalendarWorkspace` in its own `Scaffold`, under its app bar, with its
add button, over its mock API's data source, with its own item types, form
delegate, colours and motions.

## Also in the box

- `maxStickyDepth: 1` pins root rows as sticky headers while scrolling
  through their children (higher values pin deeper levels too).
- `SectionedSliverList`: a two-level header + items convenience built on
  the same engine, with per-kind reorder config.
- `SliverTree` + `TreeController`: the imperative lowest layer, for full
  control over every mutation.

All of it runs on one sliver core: viewport-aware lazy building, dense
integer-indexed state storage, and reorder slides that are paint-only per
frame, so rows glide without relayout, except a move that hides rows under
a collapsed parent or reveals them from one, which eases the list's extent
and lays out on each frame.

## Learn more

- `doc/synced_sliver_tree_tutorial.md` builds one drag-and-drop screen
  from nothing: input modes, the row builder, a custom grip, the
  `onReorder` contract, the drag proxy and the accessibility actions.
- `examples/lib/` holds a runnable program per feature. Point
  `examples/lib/main.dart`'s `home:` at the one you want.
