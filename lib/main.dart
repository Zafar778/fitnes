import 'dart:convert';
import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.init();
  runApp(AppScope(state: state, child: const AppRoot()));
}

/* =========================================================
  DATA MODELS
========================================================= */

enum ActivityType { walking, running, cycling, stretching }

extension ActivityTypeX on ActivityType {
  String get title {
    switch (this) {
      case ActivityType.walking:
        return "Walking";
      case ActivityType.running:
        return "Running";
      case ActivityType.cycling:
        return "Cycling";
      case ActivityType.stretching:
        return "Stretching";
    }
  }

  IconData get icon {
    switch (this) {
      case ActivityType.walking:
        return Icons.directions_walk_rounded;
      case ActivityType.running:
        return Icons.directions_run_rounded;
      case ActivityType.cycling:
        return Icons.pedal_bike_rounded;
      case ActivityType.stretching:
        return Icons.self_improvement_rounded;
    }
  }

  Color get accent {
    // accent ranglari UI dagi orange bilan uyg‘un
    switch (this) {
      case ActivityType.walking:
        return const Color(0xFFFF7A00);
      case ActivityType.running:
        return const Color(0xFFFF8A2B);
      case ActivityType.cycling:
        return const Color(0xFFFFB24A);
      case ActivityType.stretching:
        return const Color(0xFFFFA000);
    }
  }
}

class ActivityEntry {
  final String id;
  final ActivityType type;
  final DateTime startAt;
  final int durationMin;
  final int distanceMeters;
  final int calories;
  final int? bpmAvg;

  const ActivityEntry({
    required this.id,
    required this.type,
    required this.startAt,
    required this.durationMin,
    required this.distanceMeters,
    required this.calories,
    this.bpmAvg,
  });

  DateTime get day => DateTime(startAt.year, startAt.month, startAt.day);

  Map<String, dynamic> toJson() => {
    "id": id,
    "type": type.name,
    "startAt": startAt.toIso8601String(),
    "durationMin": durationMin,
    "distanceMeters": distanceMeters,
    "calories": calories,
    "bpmAvg": bpmAvg,
  };

  static ActivityEntry fromJson(Map<String, dynamic> j) => ActivityEntry(
    id: j["id"],
    type: ActivityType.values.firstWhere((e) => e.name == j["type"]),
    startAt: DateTime.parse(j["startAt"]),
    durationMin: (j["durationMin"] as num).toInt(),
    distanceMeters: (j["distanceMeters"] as num).toInt(),
    calories: (j["calories"] as num).toInt(),
    bpmAvg: j["bpmAvg"] == null ? null : (j["bpmAvg"] as num).toInt(),
  );
}

/* =========================================================
  APP STATE + STORAGE
========================================================= */

class AppState extends ChangeNotifier {
  static const _kActivitiesKey = "activities_v1";
  static const _kGoalsKey = "goals_v1";
  static const _kThemeKey = "theme_v1";

  final List<ActivityEntry> _activities = [];
  int goalCalories = 2000;
  int goalSteps = 10000;
  bool darkMode = true;

  DateTime selectedDay = DateTime.now();
  DateTime monthCursor = DateTime(DateTime.now().year, DateTime.now().month);

  List<ActivityEntry> get activities => List.unmodifiable(_activities);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();

    // theme
    darkMode = prefs.getBool(_kThemeKey) ?? true;

    // goals
    final goalsRaw = prefs.getString(_kGoalsKey);
    if (goalsRaw != null && goalsRaw.isNotEmpty) {
      final m = jsonDecode(goalsRaw) as Map<String, dynamic>;
      goalCalories = (m["goalCalories"] as num?)?.toInt() ?? 2000;
      goalSteps = (m["goalSteps"] as num?)?.toInt() ?? 10000;
    }

    // activities
    final raw = prefs.getString(_kActivitiesKey);
    if (raw != null && raw.isNotEmpty) {
      final list = jsonDecode(raw) as List;
      _activities
        ..clear()
        ..addAll(list.map((e) => ActivityEntry.fromJson(e as Map<String, dynamic>)));
    } else {
      // demo data (chiroyli ko‘rinsin)
      _seedDemo();
      await _persistActivities();
    }

    notifyListeners();
  }

  void _seedDemo() {
    final now = DateTime.now();
    final rnd = Random(7);
    _activities.clear();

    // so‘nggi 14 kun activity
    for (int i = 0; i < 14; i++) {
      final d = now.subtract(Duration(days: i));
      final has = rnd.nextBool();
      if (!has) continue;
      final type = ActivityType.values[rnd.nextInt(ActivityType.values.length)];
      final dur = 20 + rnd.nextInt(55);
      final dist = (1500 + rnd.nextInt(7000));
      final cal = (120 + rnd.nextInt(650));
      final bpm = (95 + rnd.nextInt(45));
      _activities.add(ActivityEntry(
        id: "demo_$i",
        type: type,
        startAt: DateTime(d.year, d.month, d.day, 7 + rnd.nextInt(10), rnd.nextInt(50)),
        durationMin: dur,
        distanceMeters: dist,
        calories: cal,
        bpmAvg: bpm,
      ));
    }
  }

  Future<void> addActivity(ActivityEntry a) async {
    _activities.add(a);
    _activities.sort((a, b) => b.startAt.compareTo(a.startAt));
    await _persistActivities();
    notifyListeners();
  }

  Future<void> deleteActivity(String id) async {
    _activities.removeWhere((e) => e.id == id);
    await _persistActivities();
    notifyListeners();
  }

  Future<void> setGoals({required int calories, required int steps}) async {
    goalCalories = calories;
    goalSteps = steps;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kGoalsKey, jsonEncode({"goalCalories": goalCalories, "goalSteps": goalSteps}));
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    darkMode = !darkMode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kThemeKey, darkMode);
    notifyListeners();
  }

  void setSelectedDay(DateTime d) {
    selectedDay = DateTime(d.year, d.month, d.day);
    notifyListeners();
  }

  void shiftMonth(int delta) {
    monthCursor = DateTime(monthCursor.year, monthCursor.month + delta);
    notifyListeners();
  }

  Future<void> _persistActivities() async {
    final prefs = await SharedPreferences.getInstance();
    final list = _activities.map((e) => e.toJson()).toList();
    await prefs.setString(_kActivitiesKey, jsonEncode(list));
  }

  // ===== helpers =====

  int totalCaloriesForDay(DateTime d) =>
      _activities.where((e) => _isSameDay(e.day, d)).fold(0, (p, e) => p + e.calories);

  int totalDistanceForDay(DateTime d) =>
      _activities.where((e) => _isSameDay(e.day, d)).fold(0, (p, e) => p + e.distanceMeters);

  int totalStepsForDay(DateTime d) {
    // sensor bo‘lmasa, distance -> steps approximate (0.75m/step)
    final meters = totalDistanceForDay(d);
    return (meters / 0.75).round();
  }

  int totalWorkoutMinutesForDay(DateTime d) =>
      _activities.where((e) => _isSameDay(e.day, d)).fold(0, (p, e) => p + e.durationMin);

  double caloriesProgress(DateTime d) {
    final v = totalCaloriesForDay(d);
    return goalCalories <= 0 ? 0 : (v / goalCalories).clamp(0, 1);
  }

  bool hasActivityOnDay(DateTime d) => _activities.any((e) => _isSameDay(e.day, d));

  List<ActivityEntry> activitiesForDay(DateTime d) =>
      _activities.where((e) => _isSameDay(e.day, d)).toList()..sort((a, b) => b.startAt.compareTo(a.startAt));

  List<int> last7DaysCalories() {
    final now = DateTime.now();
    final list = <int>[];
    for (int i = 6; i >= 0; i--) {
      final d = DateTime(now.year, now.month, now.day).subtract(Duration(days: i));
      list.add(totalCaloriesForDay(d));
    }
    return list;
  }

  List<int> last7DaysWorkoutMinutes() {
    final now = DateTime.now();
    final list = <int>[];
    for (int i = 6; i >= 0; i--) {
      final d = DateTime(now.year, now.month, now.day).subtract(Duration(days: i));
      list.add(totalWorkoutMinutesForDay(d));
    }
    return list;
  }

  List<int> last7DaysBpmAvg() {
    final now = DateTime.now();
    final out = <int>[];
    for (int i = 6; i >= 0; i--) {
      final d = DateTime(now.year, now.month, now.day).subtract(Duration(days: i));
      final dayActs = activitiesForDay(d).where((e) => e.bpmAvg != null).toList();
      if (dayActs.isEmpty) {
        out.add(0);
      } else {
        final avg = dayActs.fold<int>(0, (p, e) => p + (e.bpmAvg ?? 0)) / dayActs.length;
        out.add(avg.round());
      }
    }
    return out;
  }

  static bool _isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required Widget child}) : super(notifier: state, child: child);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/* =========================================================
  ROOT
========================================================= */

class AppRoot extends StatelessWidget {
  const AppRoot({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);

    final dark = ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF1B1B1B),
      fontFamily: null,
      useMaterial3: true,
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFFFF7A00),
        secondary: Color(0xFFFF7A00),
        surface: Color(0xFF222222),
      ),
    );

    final light = ThemeData(
      brightness: Brightness.light,
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF7A00)),
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: light,
      darkTheme: dark,
      themeMode: st.darkMode ? ThemeMode.dark : ThemeMode.light,
      home: const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);

    final pages = [
      const DashboardPage(),
      const HealthPage(),
      const CalendarPage(),
      const SettingsPage(),
    ];

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: pages[index],
        ),
      ),
      bottomNavigationBar: _NeumoBottomBar(
        current: index,
        onTap: (i) async {
          if (i == 2) {
            // + (New Activity)
            await showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (_) => const _AddActivitySheet(),
            );
            return;
          }
          setState(() => index = i >= 2 ? i - 1 : i); // because middle is "+"
        },
      ),
      floatingActionButton: index == 0
          ? _GlowFab(
        label: "LOREM",
        onPressed: () async {
          await showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => const _AddActivitySheet(),
          );
        },
      )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }
}

/* =========================================================
  PAGES
========================================================= */

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final today = DateTime.now();
    final kcal = st.totalCaloriesForDay(today);
    final steps = st.totalStepsForDay(today);
    final dist = st.totalDistanceForDay(today);
    final progress = st.caloriesProgress(today);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(
          title: "",
          leftIcon: Icons.notifications_none_rounded,
          leftBadge: 3,
          rightIcon: Icons.menu_rounded,
          onLeft: () => _toast(context, "Notifications (demo)"),
          onRight: () => _toast(context, "Menu (demo)"),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _NeumoCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _formatInt(kcal == 0 ? 1560 : kcal),
                            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(width: 8),
                          const Text("Kcal", style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFFF7A00))),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _TinyStat(
                              labelLeft: "Ipsum",
                              valueLeft: "${(progress * 100).round()}%",
                              labelRight: "Dolor",
                              valueRight: "${(dist / 1000).toStringAsFixed(1)} km",
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _NeumoInner(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text("Lorem ipsum", style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 140,
                                child: _Bar7Days(values: st.last7DaysCalories()),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _MiniHint(text: "Steps today: ${_formatInt(steps)}"),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class HealthPage extends StatelessWidget {
  const HealthPage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final bpm7 = st.last7DaysBpmAvg();
    final mins7 = st.last7DaysWorkoutMinutes();
    final bpmToday = st.activitiesForDay(DateTime.now()).where((e) => e.bpmAvg != null).isEmpty
        ? 117
        : (st.activitiesForDay(DateTime.now()).where((e) => e.bpmAvg != null).map((e) => e.bpmAvg!).reduce((a, b) => a + b) /
        st.activitiesForDay(DateTime.now()).where((e) => e.bpmAvg != null).length)
        .round();

    final durationToday = st.totalWorkoutMinutesForDay(DateTime.now());
    final durLabel = durationToday == 0 ? "7 h 23 m" : _humanDuration(durationToday);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(
          title: "",
          leftIcon: Icons.notifications_none_rounded,
          leftBadge: 3,
          rightIcon: Icons.menu_rounded,
          onLeft: () => _toast(context, "Notifications (demo)"),
          onRight: () => _toast(context, "Menu (demo)"),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _NeumoCard(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.favorite_rounded, color: Colors.white),
                            const SizedBox(height: 8),
                            Text("$bpmToday", style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                            const Text("bpm", style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            SizedBox(height: 64, child: _Line7Days(values: bpm7)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _NeumoCard(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.timer_rounded, color: Colors.white),
                            const SizedBox(height: 8),
                            Text(durLabel, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                            const Text("time", style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            SizedBox(height: 64, child: _Bar7Days(values: mins7, compact: true)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _ActivityCard(
                icon: ActivityType.cycling.icon,
                title: "Lorem ipsum",
                subtitle: "Lorem ipsum dolor sit amet,\nconsectetur adipisicing elit, sed diam\nnonummy nibh euismod",
                accent: ActivityType.cycling.accent,
              ),
              const SizedBox(height: 12),
              _ActivityCard(
                icon: ActivityType.stretching.icon,
                title: "Lorem ipsum",
                subtitle: "Lorem ipsum dolor sit amet,\nconsectetur adipisicing elit, sed diam\nnonummy nibh euismod",
                accent: ActivityType.stretching.accent,
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ],
    );
  }
}

class CalendarPage extends StatelessWidget {
  const CalendarPage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);

    final month = st.monthCursor;
    final monthName = DateFormat.MMMM().format(month).toUpperCase();
    final selected = st.selectedDay;

    final dayActs = st.activitiesForDay(selected);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(
          title: "",
          leftIcon: Icons.notifications_none_rounded,
          leftBadge: 3,
          rightIcon: Icons.menu_rounded,
          onLeft: () => _toast(context, "Notifications (demo)"),
          onRight: () => _toast(context, "Menu (demo)"),
        ),
        const SizedBox(height: 14),
        _NeumoCard(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    _NeumoIconButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: () => st.shiftMonth(-1),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Center(
                        child: Text(
                          monthName,
                          style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.1),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _NeumoIconButton(
                      icon: Icons.arrow_forward_ios_rounded,
                      onTap: () => st.shiftMonth(1),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _MonthGrid(
                  month: month,
                  selectedDay: selected,
                  hasActivity: (d) => st.hasActivityOnDay(d),
                  onSelect: (d) => st.setSelectedDay(d),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text("Dolor sit", style: TextStyle(fontWeight: FontWeight.w900)),
            const Spacer(),
            _NeumoChip(
              label: "All",
              icon: Icons.chevron_right_rounded,
              onTap: () => _toast(context, "Filter (demo)"),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
          itemCount: dayActs.isEmpty ? 2 : dayActs.length,

            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              if (dayActs.isEmpty) {
                // UI dagidek 2 ta dummy row ko‘rsatib turamiz
                final d = selected;
                return _HistoryRow(
                  title: "Lorem",
                  date: DateFormat("dd MMM yyyy").format(d),
                  distanceMeters: 8566,
                  durationMin: 44,
                  onDelete: null,
                );
              }
              final a = dayActs[i];
              return _HistoryRow(
                title: a.type.title,
                date: DateFormat("dd MMM yyyy").format(a.startAt),
                distanceMeters: a.distanceMeters,
                durationMin: a.durationMin,
                onDelete: () => _confirmDelete(context, a.id),
              );
            },
          ),
        ),
      ],
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);

    final kcalCtrl = TextEditingController(text: st.goalCalories.toString());
    final stepsCtrl = TextEditingController(text: st.goalSteps.toString());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(
          title: "",
          leftIcon: Icons.notifications_none_rounded,
          leftBadge: 3,
          rightIcon: Icons.menu_rounded,
          onLeft: () => _toast(context, "Notifications (demo)"),
          onRight: () => _toast(context, "Menu (demo)"),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _NeumoCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Settings", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                      const SizedBox(height: 12),
                      _SettingRow(
                        title: "Dark mode",
                        subtitle: "UI style like your design",
                        trailing: Switch(
                          value: st.darkMode,
                          onChanged: (_) => st.toggleTheme(),
                          activeColor: const Color(0xFFFF7A00),
                        ),
                      ),
                      const Divider(height: 18),
                      const Text("Goals", style: TextStyle(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 10),
                      _NeumoInner(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              _NeumoTextField(
                                controller: kcalCtrl,
                                label: "Goal calories (kcal/day)",
                                icon: Icons.local_fire_department_rounded,
                                keyboardType: TextInputType.number,
                              ),
                              const SizedBox(height: 10),
                              _NeumoTextField(
                                controller: stepsCtrl,
                                label: "Goal steps (steps/day)",
                                icon: Icons.directions_walk_rounded,
                                keyboardType: TextInputType.number,
                              ),
                              const SizedBox(height: 12),
                              Align(
                                alignment: Alignment.centerRight,
                                child: _GlowButton(
                                  label: "Save",
                                  onPressed: () async {
                                    final kcal = int.tryParse(kcalCtrl.text.trim()) ?? st.goalCalories;
                                    final steps = int.tryParse(stepsCtrl.text.trim()) ?? st.goalSteps;
                                    await st.setGoals(calories: kcal, steps: steps);
                                    _toast(context, "Saved ✅");
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _NeumoCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("About", style: TextStyle(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      const Text(
                        "This is a real working MVP: Activities + Charts + Calendar + Local Storage.\n"
                            "Keyin xohlasang Firebase/Google Fit ulab beramiz.",
                        style: TextStyle(color: Colors.white70, height: 1.35),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/* =========================================================
  ADD ACTIVITY SHEET
========================================================= */

class _AddActivitySheet extends StatefulWidget {
  const _AddActivitySheet();

  @override
  State<_AddActivitySheet> createState() => _AddActivitySheetState();
}

class _AddActivitySheetState extends State<_AddActivitySheet> {
  ActivityType type = ActivityType.walking;
  final distCtrl = TextEditingController(text: "2500");
  final durCtrl = TextEditingController(text: "30");
  final kcalCtrl = TextEditingController(text: "220");
  final bpmCtrl = TextEditingController(text: "117");

  DateTime date = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final pad = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: pad),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: const [BoxShadow(blurRadius: 30, color: Colors.black54, offset: Offset(0, -10))],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 4,
                width: 46,
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text("New Activity", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  const Spacer(),
                  _NeumoIconButton(icon: Icons.close_rounded, onTap: () => Navigator.pop(context)),
                ],
              ),
              const SizedBox(height: 12),
              _NeumoInner(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: ActivityType.values.map((t) {
                          final selected = t == type;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: GestureDetector(
                                onTap: () => setState(() => type = t),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  decoration: BoxDecoration(
                                    color: selected ? const Color(0xFFFF7A00).withOpacity(0.15) : Colors.transparent,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: selected ? const Color(0xFFFF7A00) : Colors.white12),
                                  ),
                                  child: Column(
                                    children: [
                                      Icon(t.icon, color: selected ? const Color(0xFFFF7A00) : Colors.white70),
                                      const SizedBox(height: 6),
                                      Text(t.title, style: TextStyle(fontSize: 11, color: selected ? Colors.white : Colors.white70)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _NeumoTextField(
                              controller: distCtrl,
                              label: "Distance (m)",
                              icon: Icons.straighten_rounded,
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _NeumoTextField(
                              controller: durCtrl,
                              label: "Duration (min)",
                              icon: Icons.timer_rounded,
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _NeumoTextField(
                              controller: kcalCtrl,
                              label: "Calories (kcal)",
                              icon: Icons.local_fire_department_rounded,
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _NeumoTextField(
                              controller: bpmCtrl,
                              label: "BPM avg",
                              icon: Icons.favorite_rounded,
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(Icons.calendar_month_rounded, color: Colors.white70),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              DateFormat("dd MMM yyyy").format(date),
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          _NeumoChip(
                            label: "Change",
                            icon: Icons.edit_rounded,
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: date,
                                firstDate: DateTime.now().subtract(const Duration(days: 365 * 2)),
                                lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
                              );
                              if (picked != null) setState(() => date = picked);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Align(
                        alignment: Alignment.centerRight,
                        child: _GlowButton(
                          label: "Save",
                          onPressed: () async {
                            final dist = int.tryParse(distCtrl.text.trim()) ?? 0;
                            final dur = int.tryParse(durCtrl.text.trim()) ?? 0;
                            final kcal = int.tryParse(kcalCtrl.text.trim()) ?? 0;
                            final bpm = int.tryParse(bpmCtrl.text.trim());
                            final now = DateTime.now();
                            final startAt = DateTime(date.year, date.month, date.day, now.hour, now.minute);

                            final a = ActivityEntry(
                              id: "a_${DateTime.now().millisecondsSinceEpoch}",
                              type: type,
                              startAt: startAt,
                              durationMin: max(0, dur),
                              distanceMeters: max(0, dist),
                              calories: max(0, kcal),
                              bpmAvg: bpm == null ? null : max(0, bpm),
                            );
                            await st.addActivity(a);
                            st.setSelectedDay(date);
                            Navigator.pop(context);
                            _toast(context, "Activity saved ✅");
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/* =========================================================
  UI COMPONENTS (NEUMORPHISM)
========================================================= */

class _NeumoCard extends StatelessWidget {
  final Widget child;
  const _NeumoCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surface;
    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(8, 10)),
          BoxShadow(color: Colors.white10, blurRadius: 14, offset: Offset(-6, -6)),
        ],
      ),
      child: child,
    );
  }
}

class _NeumoInner extends StatelessWidget {
  final Widget child;
  const _NeumoInner({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(4, 6)),
          BoxShadow(color: Colors.white10, blurRadius: 10, offset: Offset(-3, -3)),
        ],
        border: Border.all(color: Colors.white10),
      ),
      child: child,
    );
  }
}

class _TopBar extends StatelessWidget {
  final String title;
  final IconData leftIcon;
  final int leftBadge;
  final IconData rightIcon;
  final VoidCallback onLeft;
  final VoidCallback onRight;

  const _TopBar({
    required this.title,
    required this.leftIcon,
    required this.leftBadge,
    required this.rightIcon,
    required this.onLeft,
    required this.onRight,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _BadgeIconButton(icon: leftIcon, badge: leftBadge, onTap: onLeft),
        const Spacer(),
        if (title.isNotEmpty) Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
        const Spacer(),
        _BadgeIconButton(icon: rightIcon, badge: 0, onTap: onRight),
      ],
    );
  }
}

class _BadgeIconButton extends StatelessWidget {
  final IconData icon;
  final int badge;
  final VoidCallback onTap;

  const _BadgeIconButton({required this.icon, required this.badge, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _NeumoIconButton(icon: icon, onTap: onTap),
        if (badge > 0)
          Positioned(
            top: -3,
            right: -3,
            child: Container(
              width: 16,
              height: 16,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Color(0xFFFF7A00),
                shape: BoxShape.circle,
              ),
              child: Text(
                "$badge",
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.black),
              ),
            ),
          ),
      ],
    );
  }
}

class _NeumoIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _NeumoIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: const Color(0xFF252525),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(4, 6)),
            BoxShadow(color: Colors.white10, blurRadius: 10, offset: Offset(-3, -3)),
          ],
        ),
        child: Icon(icon, color: const Color(0xFFFF7A00)),
      ),
    );
  }
}

class _TinyStat extends StatelessWidget {
  final String labelLeft, valueLeft, labelRight, valueRight;
  const _TinyStat({
    required this.labelLeft,
    required this.valueLeft,
    required this.labelRight,
    required this.valueRight,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: _MiniKV(label: labelLeft, value: valueLeft)),
        Expanded(child: _MiniKV(label: labelRight, value: valueRight)),
      ],
    );
  }
}

class _MiniKV extends StatelessWidget {
  final String label, value;
  const _MiniKV({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Color(0xFFFF7A00), fontWeight: FontWeight.w800, fontSize: 12)),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
      ],
    );
  }
}

class _MiniHint extends StatelessWidget {
  final String text;
  const _MiniHint({required this.text});

  @override
  Widget build(BuildContext context) {
    return Text(text, style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w700, fontSize: 12));
  }
}

class _GlowFab extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _GlowFab({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return _GlowButton(label: label, onPressed: onPressed, big: true);
  }
}

class _GlowButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final bool big;

  const _GlowButton({required this.label, required this.onPressed, this.big = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: big ? 40 : 22, vertical: big ? 14 : 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFF7A00),
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [
            BoxShadow(color: Color(0x55FF7A00), blurRadius: 20, offset: Offset(0, 10)),
            BoxShadow(color: Color(0x33FF7A00), blurRadius: 40, offset: Offset(0, 14)),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w900, color: Colors.black, letterSpacing: 0.8),
        ),
      ),
    );
  }
}

class _NeumoChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _NeumoChip({required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF252525),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(4, 6)),
            BoxShadow(color: Colors.white10, blurRadius: 10, offset: Offset(-3, -3)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(width: 4),
            Icon(icon, size: 18, color: const Color(0xFFFF7A00)),
          ],
        ),
      ),
    );
  }
}

class _NeumoTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final TextInputType keyboardType;

  const _NeumoTextField({
    required this.controller,
    required this.label,
    required this.icon,
    required this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      style: const TextStyle(fontWeight: FontWeight.w800),
      decoration: InputDecoration(
        prefixIcon: Icon(icon, color: const Color(0xFFFF7A00)),
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60, fontWeight: FontWeight.w700),
        filled: true,
        fillColor: const Color(0xFF252525),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget trailing;

  const _SettingRow({required this.title, required this.subtitle, required this.trailing});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(subtitle, style: const TextStyle(color: Colors.white60)),
          ]),
        ),
        trailing,
      ],
    );
  }
}

class _ActivityCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;

  const _ActivityCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return _NeumoCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: accent.withOpacity(0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withOpacity(0.35)),
              ),
              child: Icon(icon, color: accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Text(subtitle, style: const TextStyle(color: Colors.white60, height: 1.25, fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final String title;
  final String date;
  final int distanceMeters;
  final int durationMin;
  final VoidCallback? onDelete;

  const _HistoryRow({
    required this.title,
    required this.date,
    required this.distanceMeters,
    required this.durationMin,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return _NeumoCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text(date, style: const TextStyle(color: Colors.white60, fontSize: 12)),
              ]),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text("${_formatInt(distanceMeters)} m", style: const TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text("${durationMin.toStringAsFixed(0)}:${(durationMin * 60 % 60).toString().padLeft(2, "0")} min",
                    style: const TextStyle(color: Colors.white60, fontSize: 12)),
              ],
            ),
            const SizedBox(width: 10),
            if (onDelete != null)
              GestureDetector(
                onTap: onDelete,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFF252525),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [
                      BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(4, 6)),
                      BoxShadow(color: Colors.white10, blurRadius: 10, offset: Offset(-3, -3)),
                    ],
                  ),
                  child: const Icon(Icons.delete_rounded, color: Color(0xFFFF7A00)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/* =========================================================
  BOTTOM BAR (like design)
========================================================= */

class _NeumoBottomBar extends StatelessWidget {
  final int current;
  final ValueChanged<int> onTap;

  const _NeumoBottomBar({required this.current, required this.onTap});

  @override
  Widget build(BuildContext context) {
    // 0 Dashboard, 1 Health, 2 +, 3 Calendar, 4 Settings  (Shell maps)
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
      decoration: const BoxDecoration(color: Color(0xFF1B1B1B)),
      child: _NeumoInner(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _NavIcon(
                icon: Icons.settings_rounded,
                active: current == 3, // settings page index in Shell (last)
                onTap: () => onTap(4),
              ),
              _NavIcon(
                icon: Icons.calendar_month_rounded,
                active: current == 2, // calendar page index in Shell
                onTap: () => onTap(3),
              ),
              _NavPlus(onTap: () => onTap(2)),
              _NavIcon(
                icon: Icons.show_chart_rounded,
                active: current == 1, // health page index
                onTap: () => onTap(1),
              ),
              _NavIcon(
                icon: Icons.favorite_rounded,
                active: current == 0, // dashboard index
                onTap: () => onTap(0),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavIcon extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _NavIcon({required this.icon, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = active ? const Color(0xFFFF7A00) : Colors.white30;
    return GestureDetector(
      onTap: onTap,
      child: Icon(icon, color: color, size: 26),
    );
  }
}

class _NavPlus extends StatelessWidget {
  final VoidCallback onTap;
  const _NavPlus({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: const Color(0xFF252525),
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(4, 6)),
            BoxShadow(color: Colors.white10, blurRadius: 10, offset: Offset(-3, -3)),
          ],
          border: Border.all(color: const Color(0xFFFF7A00).withOpacity(0.25)),
        ),
        child: const Icon(Icons.add_rounded, color: Color(0xFFFF7A00)),
      ),
    );
  }
}

/* =========================================================
  CHARTS
========================================================= */

class _Bar7Days extends StatelessWidget {
  final List<int> values;
  final bool compact;

  const _Bar7Days({required this.values, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final maxV = max(1, values.fold<int>(0, (p, e) => max(p, e)));
    return BarChart(
      BarChartData(
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          show: !compact,
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: !compact,
              getTitlesWidget: (v, meta) {
                final idx = v.toInt();
                if (idx < 0 || idx >= 7) return const SizedBox.shrink();
                final d = DateTime.now().subtract(Duration(days: 6 - idx));
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text("${d.day}", style: const TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.w800)),
                );
              },
            ),
          ),
        ),
        barGroups: List.generate(7, (i) {
          final y = values[i].toDouble();
          return BarChartGroupData(
            x: i,
            barRods: [
              BarChartRodData(
                toY: y,
                width: compact ? 7 : 12,
                borderRadius: BorderRadius.circular(8),
                color: const Color(0xFFFF7A00),
                backDrawRodData: BackgroundBarChartRodData(show: true, toY: maxV.toDouble(), color: Colors.white10),
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _Line7Days extends StatelessWidget {
  final List<int> values;
  const _Line7Days({required this.values});

  @override
  Widget build(BuildContext context) {
    final maxV = max(1, values.fold<int>(0, (p, e) => max(p, e)));
    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: const FlTitlesData(show: false),
        minY: 0,
        maxY: maxV.toDouble(),
        lineBarsData: [
          LineChartBarData(
            isCurved: true,
            color: const Color(0xFFFF7A00),
            barWidth: 3,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(show: true, color: const Color(0x22FF7A00)),
            spots: List.generate(values.length, (i) => FlSpot(i.toDouble(), values[i].toDouble())),
          ),
        ],
      ),
    );
  }
}

/* =========================================================
  CALENDAR (CUSTOM MONTH GRID)
========================================================= */

class _MonthGrid extends StatelessWidget {
  final DateTime month;
  final DateTime selectedDay;
  final bool Function(DateTime day) hasActivity;
  final ValueChanged<DateTime> onSelect;

  const _MonthGrid({
    required this.month,
    required this.selectedDay,
    required this.hasActivity,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1);
    final last = DateTime(month.year, month.month + 1, 0);
    final startWeekday = (first.weekday % 7); // Sun=0
    final totalDays = last.day;

    final cells = <DateTime?>[];
    for (int i = 0; i < startWeekday; i++) cells.add(null);
    for (int d = 1; d <= totalDays; d++) {
      cells.add(DateTime(month.year, month.month, d));
    }
    while (cells.length % 7 != 0) cells.add(null);

    const week = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"];

    return Column(
      children: [
        Row(
          children: week
              .map((w) => Expanded(
            child: Center(
              child: Text(w, style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w800, fontSize: 11)),
            ),
          ))
              .toList(),
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: cells.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemBuilder: (context, i) {
            final d = cells[i];
            if (d == null) return const SizedBox.shrink();

            final isSel = d.year == selectedDay.year && d.month == selectedDay.month && d.day == selectedDay.day;
            final active = hasActivity(d);

            return GestureDetector(
              onTap: () => onSelect(d),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSel ? const Color(0xFFFF7A00).withOpacity(0.18) : const Color(0xFF252525),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: isSel ? const Color(0xFFFF7A00) : Colors.white10),
                  boxShadow: const [
                    BoxShadow(color: Colors.black87, blurRadius: 8, offset: Offset(3, 5)),
                    BoxShadow(color: Colors.white10, blurRadius: 8, offset: Offset(-3, -3)),
                  ],
                ),
                child: Stack(
                  children: [
                    Center(
                      child: Text(
                        "${d.day}",
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: isSel ? Colors.white : Colors.white70,
                        ),
                      ),
                    ),
                    if (active)
                      Positioned(
                        bottom: 6,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(color: Color(0xFFFF7A00), shape: BoxShape.circle),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/* =========================================================
  HELPERS
========================================================= */

String _formatInt(int n) {
  final s = n.toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    final j = s.length - 1 - i;
    buf.write(s[j]);
    if (i % 3 == 2 && j != 0) buf.write(" ");
  }
  return buf.toString().split("").reversed.join();
}

String _humanDuration(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h <= 0) return "$m min";
  return "$h h ${m.toString().padLeft(2, "0")} m";
}

Future<void> _confirmDelete(BuildContext context, String id) async {
  final st = AppScope.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: const Color(0xFF252525),
      title: const Text("Delete activity?"),
      content: const Text("This action cannot be undone."),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text("Cancel")),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text("Delete", style: TextStyle(color: Color(0xFFFF7A00), fontWeight: FontWeight.w900)),
        ),
      ],
    ),
  );

  if (ok == true) {
    await st.deleteActivity(id);
    if (context.mounted) _toast(context, "Deleted ✅");
  }
}

void _toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w800)),
      backgroundColor: const Color(0xFF252525),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(milliseconds: 900),
    ),
  );
}
