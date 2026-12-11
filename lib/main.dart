import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:installed_apps/installed_apps.dart';
import 'package:installed_apps/app_info.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(home: AppListScreen());
  }
}

class AppListScreen extends StatefulWidget {
  const AppListScreen({super.key});

  @override
  State<AppListScreen> createState() => _AppListScreenState();
}

class _AppListScreenState extends State<AppListScreen> {
  // Loaded once, so the countdown's setState() does not reload the apps
  late final Future<List<AppInfo>> _appsFuture;

  final _nameController = TextEditingController();
  final _durationController = TextEditingController();
  final _timeController = TextEditingController();
  TimeOfDay? _selectedTime;

  Timer? _timer;
  Duration _remaining = Duration.zero;
  AppInfo? _scheduledApp;

  @override
  void initState() {
    super.initState();
    _appsFuture = _getInstalledApps();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _nameController.dispose();
    _durationController.dispose();
    _timeController.dispose();
    super.dispose();
  }

  // Method to fetch installed apps using the new package
  Future<List<AppInfo>> _getInstalledApps() async {
    return await InstalledApps.getInstalledApps(
      excludeSystemApps: true, // Skips default system tools
      excludeNonLaunchableApps: true, // Keeps only apps that can be opened
      withIcon: true, // Fetches the visual app icon
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // Parses "mm:ss". Returns null if the text is invalid or zero.
  Duration? _parseDuration(String text) {
    final match = RegExp(r'^(\d{1,3}):([0-5]?\d)$').firstMatch(text.trim());
    if (match == null) return null;

    final duration = Duration(
      minutes: int.parse(match.group(1)!),
      seconds: int.parse(match.group(2)!),
    );
    return duration > Duration.zero ? duration : null;
  }

  Future<void> _pickTime() async {
    FocusScope.of(context).unfocus();

    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime ?? TimeOfDay.now(),
    );
    if (picked == null || !mounted) return;

    setState(() {
      _selectedTime = picked;
      _timeController.text = picked.format(context);
      _durationController.clear(); // Only one of the two is used
    });
  }

  void _clearTime() {
    setState(() {
      _selectedTime = null;
      _timeController.clear();
    });
  }

  // The next time the clock shows this time: today, otherwise tomorrow
  DateTime _nextOccurrence(TimeOfDay time) {
    final now = DateTime.now();
    final today =
    DateTime(now.year, now.month, now.day, time.hour, time.minute);
    if (today.isAfter(now)) return today;
    return DateTime(
        now.year, now.month, now.day + 1, time.hour, time.minute);
  }

  String _formatDuration(Duration d) {
    // Round up, so 00:00 only shows when the time is really over
    final total = (d.inMilliseconds / 1000).ceil();
    final hours = total ~/ 3600;
    final minutes = ((total % 3600) ~/ 60).toString().padLeft(2, '0');
    final seconds = (total % 60).toString().padLeft(2, '0');
    // Hours are shown only for long countdowns
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  // Exact name match first (ignoring case), then partial match
  List<AppInfo> _findApps(List<AppInfo> apps, String query) {
    final q = query.toLowerCase();
    final exact =
    apps.where((app) => '${app.name}'.toLowerCase() == q).toList();
    if (exact.isNotEmpty) return exact;
    return apps
        .where((app) => '${app.name}'.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _schedule() async {
    FocusScope.of(context).unfocus();

    final name = _nameController.text.trim();
    final duration = _parseDuration(_durationController.text);

    if (name.isEmpty) {
      _showMessage('Enter an app name.');
      return;
    }
    final time = _selectedTime;
    if (time == null && duration == null) {
      _showMessage('Enter a duration (e.g. 01:30) or choose a time.');
      return;
    }

    final List<AppInfo> apps;
    try {
      apps = await _appsFuture;
    } catch (e) {
      _showMessage('Could not load the app list: $e');
      return;
    }
    if (!mounted) return;

    final matches = _findApps(apps, name);
    if (matches.isEmpty) {
      _showMessage('No app found with the name "$name".');
      return;
    }
    if (matches.length > 1) {
      final names = matches.take(4).map((app) => app.name).join(', ');
      _showMessage('Several apps match: $names. Type the full name.');
      return;
    }

    // Calculated here so the end time is based on the current clock
    final endTime =
    time != null ? _nextOccurrence(time) : DateTime.now().add(duration!);

    _startCountdown(matches.first, endTime);
  }

  // A fixed end time means delayed ticks do not add up
  void _startCountdown(AppInfo app, DateTime endTime) {
    _timer?.cancel();

    setState(() {
      _scheduledApp = app;
      _remaining = endTime.difference(DateTime.now());
    });

    _timer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
      final left = endTime.difference(DateTime.now());

      if (left <= Duration.zero) {
        timer.cancel();
        setState(() {
          _scheduledApp = null;
          _remaining = Duration.zero;
        });
        _openApp(app);
      } else {
        setState(() => _remaining = left);
      }
    });
  }

  void _cancelCountdown() {
    _timer?.cancel();
    setState(() {
      _scheduledApp = null;
      _remaining = Duration.zero;
    });
  }

  Future<void> _openApp(AppInfo app) async {
    // Launch the app using its package name
    bool? isOpened = await InstalledApps.startApp(app.packageName);

    if (isOpened != true) {
      _showMessage('Could not open ${app.name}');
    }
  }

  Widget _buildScheduleSection() {
    final isRunning = _scheduledApp != null;

    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Open an app later',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              enabled: !isRunning,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'App name',
                prefixIcon: Icon(Icons.apps),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _durationController,
              enabled: !isRunning,
              keyboardType: TextInputType.datetime,
              onSubmitted: (_) => _schedule(),
              // Typing a duration replaces the chosen time
              onChanged: (value) {
                if (value.isNotEmpty && _selectedTime != null) _clearTime();
              },
              decoration: const InputDecoration(
                labelText: 'Duration (minutes:seconds)',
                hintText: '01:30',
                prefixIcon: Icon(Icons.timer),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _timeController,
              enabled: !isRunning,
              readOnly: true, // The value comes from the time picker
              onTap: _pickTime,
              decoration: InputDecoration(
                labelText: 'Or open at a specific time',
                prefixIcon: const Icon(Icons.schedule),
                suffixIcon: _selectedTime != null && !isRunning
                    ? IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: _clearTime,
                )
                    : null,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (isRunning) ...[
              // Countdown label, shown after Apply is pressed
              Text(
                'Opening ${_scheduledApp!.name} in',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
              Text(
                _formatDuration(_remaining),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 48,
                  fontWeight: FontWeight.bold,
                  // Keeps the digits from shifting while counting
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _cancelCountdown,
                icon: const Icon(Icons.close),
                label: const Text('Cancel'),
              ),
            ] else
              ElevatedButton.icon(
                onPressed: _schedule,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Apply'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAppList() {
    return FutureBuilder<List<AppInfo>>(
      future: _appsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        } else if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return const Center(child: Text('No launchable apps found.'));
        }

        final apps = snapshot.data!;

        return ListView.builder(
          itemCount: apps.length,
          itemBuilder: (context, index) {
            AppInfo app = apps[index];

            return ListTile(
              // The icon comes as a Uint8List, render using Image.memory
              leading:
              app.icon != null
                  ? Image.memory(app.icon!, width: 40, height: 40)
                  : const Icon(Icons.android, size: 40),
              title: Text(app.name ?? 'Unknown App'),
              subtitle: Text(app.packageName),
              onTap: () => _openApp(app),
              // Long press copies the name into the input field
              onLongPress: () {
                if (_scheduledApp != null) {
                  _showMessage('Cancel the countdown to choose another app.');
                  return;
                }
                _nameController.text = '${app.name}';
                _showMessage('"${app.name}" added to the app name field');
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Installed Apps')),
      body: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            // The form scrolls on small screens or with the keyboard open
            ConstrainedBox(
              constraints:
              BoxConstraints(maxHeight: constraints.maxHeight * 0.65),
              child: SingleChildScrollView(child: _buildScheduleSection()),
            ),
            Expanded(child: _buildAppList()),
          ],
        ),
      ),
    );
  }
}