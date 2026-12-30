import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/duration_formatter.dart';
import '../../../state/player_provider.dart';

Future<void> showSleepTimerSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.backgroundDarkGrey,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => const _SleepTimerSheet(),
  );
}

class _SleepTimerSheet extends StatefulWidget {
  const _SleepTimerSheet();

  @override
  State<_SleepTimerSheet> createState() => _SleepTimerSheetState();
}

class _SleepTimerSheetState extends State<_SleepTimerSheet> {
  double _customMinutes = 25;
  bool _finishCurrentSong = true;
  bool _fadeOut = true;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final rem = player.sleepTimerRemaining;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bedtime_rounded, color: AppColors.accentBright),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Smart Sleep Timer',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (player.hasActiveSleepTimer)
                TextButton(
                  key: const ValueKey('sleep_timer_cancel_btn'),
                  onPressed: () {
                    player.cancelSleepTimer();
                    Navigator.of(context).pop();
                  },
                  child: const Text('Cancel'),
                ),
            ],
          ),
          if (player.hasActiveSleepTimer) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.oxfordBlue,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.accentBright.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rem != null
                              ? 'Pausing in ${DurationFormatter.format(rem)}'
                              : 'Pausing after current song',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (rem != null && player.sleepTimerEndOfSong)
                          const Text(
                            'Smart finish: completes active song at 0:00',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.accentSoft,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (rem != null)
                    OutlinedButton(
                      onPressed: () =>
                          player.extendSleepTimer(const Duration(minutes: 5)),
                      child: const Text('+5m'),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _finishCurrentSong,
            onChanged: (v) => setState(() => _finishCurrentSong = v),
            activeThumbColor: AppColors.accentSoft,
            activeTrackColor: AppColors.steelAccent,
            title: const Text('Wait for end of current song'),
            subtitle: const Text(
              'Avoid cutting a song midway when the timer ends',
              style: TextStyle(fontSize: 12),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _fadeOut,
            onChanged: (v) => setState(() => _fadeOut = v),
            activeThumbColor: AppColors.accentSoft,
            activeTrackColor: AppColors.steelAccent,
            title: const Text('Smooth 8s volume fade out'),
            subtitle: const Text(
              'Gradually lowers volume before pausing',
              style: TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mins in const [10, 15, 30, 45, 60, 90])
                ActionChip(
                  key: ValueKey('sleep_preset_${mins}m'),
                  label: Text('$mins min'),
                  onPressed: () {
                    player.startSleepTimer(
                      duration: Duration(minutes: mins),
                      finishCurrentSong: _finishCurrentSong,
                      fadeOut: _fadeOut,
                    );
                    Navigator.of(context).pop();
                  },
                ),
              ActionChip(
                key: const ValueKey('sleep_end_of_song_btn'),
                avatar: const Icon(Icons.music_note_rounded, size: 15),
                label: const Text('End of track'),
                onPressed: () {
                  player.startSleepTimer(finishCurrentSong: true);
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Custom Timer: ${_customMinutes.round()} min',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.accentSoft,
                      ),
                    ),
                    Slider(
                      value: _customMinutes,
                      min: 1,
                      max: 180,
                      divisions: 179,
                      onChanged: (v) => setState(() => _customMinutes = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                key: const ValueKey('sleep_custom_set_btn'),
                onPressed: () {
                  player.startSleepTimer(
                    duration: Duration(minutes: _customMinutes.round()),
                    finishCurrentSong: _finishCurrentSong,
                    fadeOut: _fadeOut,
                  );
                  Navigator.of(context).pop();
                },
                child: const Text('Set Timer'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
