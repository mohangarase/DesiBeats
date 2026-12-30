import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../state/player_provider.dart';
import '../folders/folders_screen.dart';
import '../home/home_screen.dart';
import '../library/library_screen.dart';
import '../player/mini_player.dart';
import '../player/now_playing_screen.dart';
import '../search/search_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _selectedIndex = 0;
  PlayerProvider? _player;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextPlayer = context.read<PlayerProvider>();
    if (_player != nextPlayer) {
      _player?.openNowPlayingSignal.removeListener(_onOpenNowPlayingRequested);
      _player = nextPlayer;
      _player!.openNowPlayingSignal.addListener(_onOpenNowPlayingRequested);
    }
  }

  @override
  void dispose() {
    _player?.openNowPlayingSignal.removeListener(_onOpenNowPlayingRequested);
    super.dispose();
  }

  void _onOpenNowPlayingRequested() {
    if (!mounted) return;
    if (!(_player?.hasTrack ?? false)) return;
    if (ModalRoute.of(context)?.isCurrent == true) {
      NowPlayingScreen.open(context);
    }
  }

  void _goToTab(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(
        onNavigateToFolders: () => _goToTab(2),
        onNavigateToSearch: () => _goToTab(1),
      ),
      SearchScreen(
        onNavigateToFolders: () => _goToTab(2),
        onBackToHome: () => _goToTab(0),
      ),
      const FoldersScreen(),
      LibraryScreen(onNavigateToFolders: () => _goToTab(2)),
    ];

    return Scaffold(
      extendBody: true,
      body: Material(
        color: AppColors.backgroundBlack,
        child: IndexedStack(
          index: _selectedIndex,
          children: screens,
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MiniPlayer(),
            _FloatingPillNavBar(
              selectedIndex: _selectedIndex,
              onTap: _goToTab,
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingPillNavBar extends StatelessWidget {
  const _FloatingPillNavBar({
    required this.selectedIndex,
    required this.onTap,
  });

  final int selectedIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    const items = [
      (
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
        label: 'Home',
      ),
      (
        icon: Icons.search_rounded,
        activeIcon: Icons.search_rounded,
        label: 'Search',
      ),
      (
        icon: Icons.folder_outlined,
        activeIcon: Icons.folder_rounded,
        label: 'Folders',
      ),
      (
        icon: Icons.library_music_outlined,
        activeIcon: Icons.library_music_rounded,
        label: 'Library',
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 2, 32, 12),
      child: Container(
        height: 62,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: AppColors.backgroundDarkGrey.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(34),
          border: Border.all(
            color: AppColors.steelBlue.withValues(alpha: 0.5),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(items.length, (index) {
            final item = items[index];
            final selected = index == selectedIndex;
            return Tooltip(
              message: item.label,
              child: GestureDetector(
                key: ValueKey('nav_tab_${item.label}'),
                onTap: () => onTap(index),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: selected
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              AppColors.accentBright,
                              AppColors.steelAccent,
                              AppColors.steelBlue,
                            ],
                          )
                        : null,
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: AppColors.steelAccent.withValues(alpha: 0.55),
                              blurRadius: 16,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    selected ? item.activeIcon : item.icon,
                    size: 23,
                    color: selected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}
