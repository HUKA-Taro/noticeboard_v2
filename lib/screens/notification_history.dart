import 'package:flutter/material.dart';

import '../services/notification_history_service.dart';
import '../shared/app_theme.dart';

class NotificationHistoryScreen extends StatefulWidget {
  const NotificationHistoryScreen({super.key});

  @override
  State<NotificationHistoryScreen> createState() =>
      _NotificationHistoryScreenState();
}

class _NotificationHistoryScreenState extends State<NotificationHistoryScreen> {
  final _service = NotificationHistoryService();
  late Future<NotificationHistorySnapshot> _future;

  @override
  void initState() {
    super.initState();
    // Reads begin only when the user opens this history screen.
    _future = _service.load();
  }

  Future<void> _refresh() async {
    final future = _service.load();
    setState(() => _future = future);
    await future;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: context.pageSurface,
        appBar: AppBar(
          title: const Text('Notification history'),
          backgroundColor: context.appBarSurface,
          foregroundColor: context.appBarForeground,
          elevation: 0,
          actions: [
            IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh))
          ],
        ),
        body: FutureBuilder<NotificationHistorySnapshot>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = snapshot.data;
            if (data == null) {
              return const Center(
                  child: Text('Notification history is unavailable.'));
            }
            final all = data.all.toList();
            final pinned = all.where((item) => item.activePin).toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
            final pinKeys =
                pinned.map((item) => '${item.audience}:${item.id}').toSet();
            final broadcast = data.broadcast
                .where(
                    (item) => !pinKeys.contains('${item.audience}:${item.id}'))
                .toList();
            final targeted = data.targeted
                .where(
                    (item) => !pinKeys.contains('${item.audience}:${item.id}'))
                .toList();
            if (all.isEmpty) {
              return const Center(child: Text('No recent notifications.'));
            }
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (pinned.isNotEmpty) ...[
                    _heading('Pinned', pinned.length),
                    for (final item in pinned) _card(context, item),
                  ],
                  if (broadcast.isNotEmpty) ...[
                    _heading('Broadcast', broadcast.length),
                    for (final item in broadcast) _card(context, item),
                  ],
                  if (targeted.isNotEmpty) ...[
                    _heading('For you', targeted.length),
                    for (final item in targeted) _card(context, item),
                  ],
                ],
              ),
            );
          },
        ),
      );

  Widget _heading(String title, int count) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Row(
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Text('$count',
                style: TextStyle(
                    color: context.mutedText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      );

  Widget _card(BuildContext context, HistoryNotification item) {
    final colors = Theme.of(context).colorScheme;
    final metadata = <String>[
      if (item.origin != null && item.origin!.isNotEmpty)
        _sourceLabel(item.origin!),
      _dateLabel(item.createdAt),
    ];

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    item.title.isEmpty ? 'Notification' : item.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                if (item.activePin) ...[
                  const SizedBox(width: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'PINNED',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .3,
                          ),
                    ),
                  ),
                ],
              ],
            ),
            if (item.body.isNotEmpty) ...[
              const SizedBox(height: 7),
              Text(item.body, style: Theme.of(context).textTheme.bodyMedium),
            ],
            const SizedBox(height: 9),
            Text(
              metadata.join('  •  '),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.mutedText,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  String _sourceLabel(String source) => switch (source) {
        'checker' => 'Checker',
        'admin' => 'Admin',
        'demo' => 'Demo',
        'azure' => 'Backend status',
        _ => source,
      };

  String _dateLabel(DateTime date) {
    final ist = date.toUtc().add(const Duration(hours: 5, minutes: 30));
    final two = (int value) => value.toString().padLeft(2, '0');
    final hour = ist.hour % 12 == 0 ? 12 : ist.hour % 12;
    final meridiem = ist.hour < 12 ? 'AM' : 'PM';
    return '${two(ist.day)} ${_month(ist.month)} ${ist.year}, '
        '${two(hour)}:${two(ist.minute)} $meridiem IST';
  }

  String _month(int month) => const [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ][month - 1];
}
