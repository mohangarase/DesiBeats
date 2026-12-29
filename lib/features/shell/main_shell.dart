import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../../core/theme/app_colors.dart';
import '../../state/player_provider.dart';
import '../add_music/add_music_screen.dart';
import '../home/home_screen.dart';
import '../library/library_screen.dart';
import '../player/mini_player.dart';
import '../search/search_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _selectedIndex = 0;

  void _goToTab(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final youtubeController = player.youtubeController;

    final screens = [
      HomeScreen(onNavigateToAddMusic: () => _goToTab(2)),
      SearchScreen(onNavigateToAddMusic: () => _goToTab(2)),
      const AddMusicScreen(),
      LibraryScreen(onNavigateToAddMusic: () => _goToTab(2)),
    ];

    return Scaffold(
      body: Stack(
        children: [
          // Persistent official YouTube embedded player host tucked behind the
          // opaque music-only interface so audio streams continuously across tabs
          // without video feeds or audio extraction.
          if (youtubeController != null)
            Positioned(
              left: 0,
              top: 0,
              child: IgnorePointer(
                child: SizedBox(
                  width: 240,
                  height: 135,
                  child: _EmbeddedAudioHost(controller: youtubeController),
                ),
              ),
            ),

          // Main opaque music-only UI layer
          Positioned.fill(
            child: Material(
              color: AppColors.backgroundBlack,
              child: IndexedStack(
                index: _selectedIndex,
                children: screens,
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.backgroundBlack.withValues(alpha: 0.94),
                  AppColors.midnightNavy,
                ],
              ),
              border: const Border(
                top: BorderSide(color: AppColors.chipBorder, width: 0.8),
              ),
            ),
            child: NavigationBarTheme(
              data: NavigationBarThemeData(
                backgroundColor: Colors.transparent,
                indicatorColor: AppColors.steelAccent.withValues(alpha: 0.35),
                labelTextStyle: WidgetStateProperty.resolveWith((states) {
                  final selected = states.contains(WidgetState.selected);
                  return TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  );
                }),
                iconTheme: WidgetStateProperty.resolveWith((states) {
                  final selected = states.contains(WidgetState.selected);
                  return IconThemeData(
                    size: 24,
                    color: selected
                        ? AppColors.accentSoft
                        : AppColors.textSecondary,
                  );
                }),
              ),
              child: NavigationBar(
                height: 66,
                selectedIndex: _selectedIndex,
                onDestinationSelected: _goToTab,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: 'Home',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.search_rounded),
                    selectedIcon: Icon(Icons.search_rounded),
                    label: 'Search',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.add_circle_outline_rounded),
                    selectedIcon: Icon(Icons.add_circle_rounded),
                    label: 'Add Music',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.library_music_outlined),
                    selectedIcon: Icon(Icons.library_music_rounded),
                    label: 'Library',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmbeddedAudioHost extends StatefulWidget {
  const _EmbeddedAudioHost({required this.controller});

  final YoutubePlayerController controller;

  @override
  State<_EmbeddedAudioHost> createState() => _EmbeddedAudioHostState();
}

class _EmbeddedAudioHostState extends State<_EmbeddedAudioHost> {
  @override
  void initState() {
    super.initState();
    widget.controller.initWithParams(params: widget.controller.params);
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: widget.controller.webViewController);
  }
}
