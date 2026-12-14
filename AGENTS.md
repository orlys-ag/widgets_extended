# AGENTS.md

Instructions for every agent in this repository.

## Project Overview

A Flutter package (`widgets_extended`) providing rich utility widgets, in these modules:

- **sliver_tree**: a high-performance sliver-based tree widget with animated expand/collapse, FLIP reorder slides, node diffing, drag-and-drop reordering, and sticky headers.
- **sectioned_sliver_list**: a sectioned list (sections + items) built on top of the sliver_tree stack (`SectionedListController` wraps a `TreeController` + `TreeSyncController` with section/item-typed keys).
- **board**: a two-axis lattice viewport built on `RenderTwoDimensionalViewport`, with spanning items, overlap lanes, animated enter/exit and slides, drag-and-drop moves and resizes, cell and range selection, and frozen tracks.
- **scheduling**: the scheduling core under `lib/scheduling/`, which the calendar builds on: the dates, entries, policy and store layers, holding civil days on the local wall clock or the clock of a zone a store is given, `CalendarEntry<T>`, the resources it is booked on, the data-source contract and the availability source beside it, with their zoned counterparts, `CalendarZonedDataSource` and `CalendarZonedAvailabilitySource`, asked for the days of the store's zone, the edit policies and rules, the per-resource conflict policy, the booking rules on one range hook, with start limits a slot walk passes over, the overlap rule among them, and their warnings, availability, of weekly hours, repeating hours on a recurrence rule and dated exceptions, on the clock of a zone it names with the availability and notice-and-horizon rules, recurrence rules, which count the dates they make before a day, and the series repeating an entry on one (`CalendarSeries<T>`), whose occurrences are keyed by the series' id and original date, the series source beside the zoned data source, `CalendarZonedSeriesSource`, the stores, the in-memory one holding series and writing them by scope with each written occurrence checked, through the series template a host's own store mixes in to write series (`CalendarSeriesTemplate`), and the caching one over a series source reading and writing its series through it, every store answering before a write, through its options query (`occurrenceEditOptions`, `occurrenceDeleteOptions`), the scopes an occurrence's edit or delete takes, whether the edit may change the rule and the series' repeat from the occurrence on, which an edit may state from the occurrence on, both stores reporting, through the conflict report over any reader, the occurrences that conflict under a policy they are given, and the slot search over the stores, whose rules are in `.claude/rules/scheduling.md` and `.claude/rules/shared-calendar-conventions.md`. Its barrel is `lib/scheduling/scheduling.dart`, it imports nothing of the calendar, and its API is experimental: it may change in any release, a patch release included, until it is declared stable.
- **calendar**: a calendar widget (`CalendarView`) with Agenda, Day, Week and Month views, and an inline zone panel (`CalendarZonePanel`), on the scheduling, board and sliver_tree modules, whose rules are in `.claude/rules/calendar.md` and `.claude/rules/shared-calendar-conventions.md`. Its barrel is `lib/calendar/calendar.dart`, and its API is experimental: it may change in any release, a patch release included, until it is declared stable.
- **calendar_kit**: the calendar kit under `lib/calendar_kit/`, the workspace calendar demo's reusable parts made generic over the entry payload `T`, on the calendar and scheduling modules: the kit theme (`CalendarKitTheme`), the kit strings (`CalendarKitLocalizations`), the settings value (`CalendarSettings`), the settings sheet (`CalendarSettingsSheet`) with its section widgets, the schedule editor (`CalendarScheduleEditor`) with its heading, summary and overlap notice, the entry form (`CalendarEntryForm`) with its delegate, its create's kind picker of `CalendarEntryKind`s, its labeled fields (`CalendarLabeledFormField`) and delete confirmation, the schema delegate (`CalendarSchemaFormDelegate`), the styled entry builders (`CalendarKitEntryBuilders`), the repeat field (`CalendarRepeatField`) with its value (`CalendarRepeat`) and summary (`calendarRecurrenceSummaryOf`), the edit-scope choice (`showCalendarEditScopeChoice`), and the workspace (`CalendarWorkspace`) with its controller (`CalendarWorkspaceController`), whose rules are in `.claude/rules/calendar-kit.md` and `.claude/rules/shared-calendar-conventions.md`. Its barrel is `lib/calendar_kit/calendar_kit.dart`, and its API is experimental: it may change in any release, a patch release included, until it is declared stable.

The barrel file `lib/widgets_extended.dart` re-exports each of them.

`demos/workspace_calendar/` is a tracked demo app, a workspace calendar on
`CalendarView`. It depends on the library by path and is not part of it:
nothing under `lib/` imports it.

## Commands

```bash
flutter test                                              # all tests
flutter test test/sliver_tree/tree_controller_test.dart   # one file
flutter analyze lib test                                  # the package

# examples/: a separate package that uses the library through its barrel, as
# an app does. Git ignores it, so it exists only in a local checkout that
# holds examples/pubspec.yaml. The subshell keeps the shell at the root.
(cd examples && flutter test)
(cd examples && flutter analyze)

# demos/workspace_calendar/: the tracked demo app, on the library by path.
(cd demos/workspace_calendar && flutter test)
(cd demos/workspace_calendar && flutter analyze)

# The scheduling and calendar modules' and the calendar kit's tests, then
# the demo's, in America/Havana, whose clock skips its midnight hour on
# 2026-03-08 and repeats it on 2026-11-01, and in America/Santiago, whose
# clock goes back from 24:00 to 23:00 on 2026-04-04.
# On Windows each script switches the system zone until it exits, and refuses
# to start while another holds it, so run nothing else meanwhile.
bash tool/test_calendar_in_havana.sh
(cd demos/workspace_calendar && bash ../../tool/test_calendar_in_havana.sh test)
bash tool/test_calendar_in_santiago.sh
(cd demos/workspace_calendar && bash ../../tool/test_calendar_in_santiago.sh test)
```

- After a behaviour change under `lib/`, also run the demo's tests and
  analyzer, and the examples' when `examples/pubspec.yaml` exists: they can
  fail where `test/` passes.
- After a change under `lib/calendar/`, `lib/scheduling/` or
  `lib/calendar_kit/`, also run the four zone commands; after one under
  `test/calendar/`, `test/scheduling/`, `test/calendar_kit/` or
  `demos/workspace_calendar/`, the Havana and Santiago ones for that suite.
  The demo's run its whole suite: any of its tests, not only its DST ones, can
  assume a clock these zones do not keep.
- `flutter analyze lib test` and the demo's `flutter analyze` report no issues;
  keep it that way. A plain `flutter analyze` at the root also analyzes
  `examples/`, where neither command reports zero problems, so there compare
  what each reports before and after your change.

## Code Quality

- Code and tests define current behaviour. A plan in `plans/` is proposed work
  until the code and tests agree with it; continuing an unbuilt one is a
  feature-delivery run whose requirements name it.
- Prefer correct, complete implementations over minimal ones. Use appropriate
  data structures and algorithms; do not brute-force what has a known better
  solution.
- Fix a bug at its root cause, not its symptom, and test-first: a repro test
  that fails on the unfixed code, with every new assertion shown to fail
  (`.claude/rules/testing.md`).
- When a diagnosis is uncertain, test one concrete hypothesis, then reassess
  from the evidence. Do not stack speculative fixes.
- A performance claim needs a measurement, such as a debug counter or a timed
  run, not only a plausible mechanism. A timed comparison follows
  `doc/agents/delivery-method.md` section 11.
- Preserve existing work. Change nothing outside the change you were asked to
  make; the working tree may hold uncommitted work that is not yours.
- When a requested change needs error handling or validation to work reliably,
  include it without asking.
- Work governed by an audit, issue or specification closes against that
  original source, never a paraphrase or a derived checklist: each of its
  criteria quoted and marked met, partial or unmet with its evidence, in the
  acceptance document format of `.claude/agents/delivery-reviewer.md`.
- Do not be biased: disagree with the user on any claim that is wrong, and be
  brutally honest at all times.

## Verify before asserting

Assert nothing about code, APIs or behaviour that you have not checked in this
session, in replies, documents, code comments and commit messages alike. Say
"unverified" in the sentence that carries anything you have not checked.

- Cite what you read beside the claim it supports: a `file:line` in replies
  and plans, a symbol in code comments (`.claude/rules/comments.md`). An
  explanation ("because") or an absolute ("always", "never") needs its own
  check.
- Take counts and lists of a symbol's users from a command or the analyzer,
  never from memory; a text search only finds what to read.
- Before changing a shared declaration, find every user, tests included, and
  let `flutter analyze` or a failing test confirm the list.
- Read Flutter and Dart behaviour in the SDK and package source before stating
  it: what a widget builds, what a recognizer fires on disposal, what a default
  resolves to. Recall is a hypothesis.
- Tool and subagent output is a lead until you confirm it in the source.
- Prefer running a check to reasoning toward an answer; a small change that
  the analyzer or a test would judge is made, not argued about.

## Response style

These rules apply to every answer given to the user.

1. Open with the answer, or for a report the outcome.
2. When a question is open, evaluate the options and recommend the best
   design: correct first, then the fitting design pattern, clean structure and
   clear boundaries in the codebase's idiom. Give its reason in one sentence.
3. Follow one line of reasoning, ordered by what the reader needs, not by the
   order the work happened.
4. Write full sentences in plain English, keeping the technical terms the
   answer needs; explain an internal label before using it.
5. Make each point once, and leave out what the reader did not ask for.
6. Use a list only for items that are alike, never nested; use headings only
   in a long reply with separate parts.
7. Report work as what changed, how it was checked, and what is left.
8. Put every question for the user at the end, together.

## Code Style

- Always use double quotes `"` for string literals, except for imports; use single quotes `'` on imports.
- Always create braces for code blocks.
- Always use block bodies where possible.
- Write plain ASCII in code, comments, documents, changelogs, commit messages
  and chat replies: no em or en dashes, arrows, icons, emoji, bullets other
  than Markdown's `-`, or symbols such as trademark, copyright or degree signs.
  In place of a dash, use a colon, semicolon, comma, parentheses or a new
  sentence.
- Never add Claude, Claude Code, or Anthropic as a co-author, author, or attribution anywhere. No `Co-Authored-By` trailers, no "Generated with" lines in commit messages, PR descriptions, changelogs, or file headers.

## Guidance map

Read a row's files before the work its When column names, unless their contents
already appear in your context. A module rule lists its layer rules, and a
layer rule's `paths:` names the files it governs.

| Read | When |
|---|---|
| [sliver_tree architecture](.claude/rules/sliver-tree.md), and the `sliver-tree-*.md` layer rules naming the file | Editing `lib/sliver_tree/**`, `lib/sectioned_sliver_list/**` or their tests |
| [board architecture](.claude/rules/board.md), and the `board-*.md` layer rules naming the file | Editing `lib/board/**` or its tests |
| [scheduling architecture](.claude/rules/scheduling.md), [conventions shared with the calendar](.claude/rules/shared-calendar-conventions.md), and the `scheduling-*.md` rule of the file's layer | Editing `lib/scheduling/**` or `test/scheduling/**`, or changing demo code so it can move into `lib/scheduling/` |
| [calendar architecture](.claude/rules/calendar.md), [conventions shared with the scheduling module](.claude/rules/shared-calendar-conventions.md), and the `calendar-*.md` rule of the file's layer | Editing `lib/calendar/**` or its tests, or changing demo code so it can move into `lib/calendar/` |
| [calendar kit architecture](.claude/rules/calendar-kit.md), and the [conventions shared with the scheduling and calendar modules](.claude/rules/shared-calendar-conventions.md) | Editing `lib/calendar_kit/**` or `test/calendar_kit/**`, or changing demo code so it can move into `lib/calendar_kit/` |
| [Testing patterns](.claude/rules/testing.md) | Writing or changing tests under `test/**` |
| [Comments](.claude/rules/comments.md) | Adding or changing a comment in Dart source under `lib/`, `test/` or `examples/` |
| [Feature delivery method](doc/agents/delivery-method.md) | Writing a plan, or running, resuming or reading a feature-delivery run, whose files are under `plans/delivery/` |
| [Agent configuration](.claude/rules/agent-config.md) | Editing `AGENTS.md`, `CLAUDE.md`, `.claude/`, `doc/agents/` or `plans/check_citations.py` |
