import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';

class MainScaffold extends StatelessWidget {
  final StatefulNavigationShell shell;
  final bool isTeacher;
  const MainScaffold({super.key, required this.shell, required this.isTeacher});

  @override
  Widget build(BuildContext context) {
    final items = isTeacher
        ? const [
            BottomNavigationBarItem(icon: Icon(Icons.home_outlined),           activeIcon: Icon(Icons.home_rounded),           label: ''),
            BottomNavigationBarItem(icon: Icon(Icons.library_books_outlined),  activeIcon: Icon(Icons.library_books_rounded),  label: ''),
            BottomNavigationBarItem(icon: Icon(Icons.person_outline),          activeIcon: Icon(Icons.person_rounded),         label: ''),
          ]
        : const [
            BottomNavigationBarItem(icon: Icon(Icons.home_outlined),           activeIcon: Icon(Icons.home_rounded),           label: ''),
            BottomNavigationBarItem(icon: Icon(Icons.library_books_outlined),  activeIcon: Icon(Icons.library_books_rounded),  label: ''),
            BottomNavigationBarItem(icon: Icon(Icons.fitness_center_outlined), activeIcon: Icon(Icons.fitness_center_rounded), label: ''),
            BottomNavigationBarItem(icon: Icon(Icons.person_outline),          activeIcon: Icon(Icons.person_rounded),         label: ''),
          ];

    return Scaffold(
      extendBody: true,
      backgroundColor: AppTheme.background,
      body: shell,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          gradient: AppTheme.headerGradient,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(28),
            topRight: Radius.circular(28),
          ),
          boxShadow: AppTheme.elevatedShadow,
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(28),
            topRight: Radius.circular(28),
          ),
          child: Theme(
            // Override icon/label colors inside the gradient bar
            data: Theme.of(context).copyWith(
              splashColor: Colors.white.withAlpha(30),
              highlightColor: Colors.white.withAlpha(20),
            ),
            child: BottomNavigationBar(
              currentIndex: shell.currentIndex,
              onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
              selectedItemColor: Colors.white,
              unselectedItemColor: Colors.white.withAlpha(130),
              backgroundColor: Colors.transparent,
              type: BottomNavigationBarType.fixed,
              elevation: 0,
              showSelectedLabels: false,
              showUnselectedLabels: false,
              items: List.generate(items.length, (i) {
                final item = items[i];
                return BottomNavigationBarItem(
                  label: item.label,
                  icon: _NavIcon(icon: item.icon, selected: false),
                  activeIcon: _NavIcon(icon: item.activeIcon, selected: true),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wraps the icon in a white circle when selected.
class _NavIcon extends StatelessWidget {
  final Widget icon;
  final bool selected;
  const _NavIcon({required this.icon, required this.selected});

  @override
  Widget build(BuildContext context) {
    if (!selected) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: IconTheme(
          data: IconThemeData(color: Colors.white.withAlpha(130), size: 24),
          child: icon,
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      width: 44,
      height: 32,
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(45),
        borderRadius: BorderRadius.circular(50),
      ),
      child: Center(
        child: IconTheme(
          data: const IconThemeData(color: Colors.white, size: 22),
          child: icon,
        ),
      ),
    );
  }
}
