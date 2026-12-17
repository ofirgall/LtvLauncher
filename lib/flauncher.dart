/*
 * FLauncher
 * Copyright (C) 2021  Étienne Fesser
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */


import 'package:flauncher/actions.dart';
import 'package:flauncher/custom_traversal_policy.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/launcher_state.dart';
import 'package:flauncher/providers/look_settings.dart';
import 'package:flauncher/providers/photo_service.dart';
import 'package:flauncher/providers/playback_service.dart';
import 'package:flauncher/providers/wallpaper_service.dart';
import 'package:flauncher/widgets/apps_grid.dart';
import 'package:flauncher/widgets/category_row.dart';
import 'package:flauncher/widgets/idle_screensaver.dart';
import 'package:flauncher/widgets/launcher_alternative_view.dart';
import 'package:flauncher/widgets/low_rows.dart';
import 'package:flauncher/widgets/photo_background.dart';
import 'package:flauncher/widgets/rows_fade.dart';
import 'package:flauncher/widgets/focus_aware_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flauncher/widgets/continue_watching_row.dart';
import 'package:flauncher/providers/watch_next_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/l10n/app_localizations.dart';

import 'models/category.dart';

class FLauncher extends StatefulWidget {
  const FLauncher({super.key});

  @override
  State<FLauncher> createState() => _FLauncherState();
}

class _FLauncherState extends State<FLauncher> {
  final GlobalKey<FocusAwareAppBarState> _appBarKey = GlobalKey();
  final ValueNotifier<int> _selectedRow = ValueNotifier(0);

  @override
  void dispose() {
    _selectedRow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: <Type, Action<Intent>>{
      MoveFocusToSettingsIntent: CallbackAction<MoveFocusToSettingsIntent>(
        onInvoke: (_) => _appBarKey.currentState?.focusSettings(),
      ),
    },
    child: HiddenRowsKeys(
      child: IdleScreensaver(
        after: context.select<LookSettings?, Duration>((look) => look?.idleScreensaver ?? Duration.zero),
        onIdle: () {
          // With the playback behind the rows, being left alone hides them. Without it, the system screensaver starts.
          final playback = context.read<PlaybackService?>();
          if (playback != null && playback.available) {
            playback.hide();
          } else {
            context.read<AppsService>().startAmbientMode();
          }
        },
        child: _home(context),
      ),
    ),
  );

  Widget _home(BuildContext context) => FocusTraversalGroup(
      policy: RowByRowTraversalPolicy(),
      child: Stack(
        children: [
          RepaintBoundary(
            // Flutter won't raster-cache a plain gradient on its own; this hint keeps the background between frames.
            child: CustomPaint(
              isComplex: true,
              painter: const _NoPainter(),
              child: Consumer<WallpaperService>(
                builder: (context, wallpaperService, __) => _wallpaper(context, wallpaperService)
              ),
            ),
          ),
          RowsFade(child: Consumer<LauncherState>(
            builder: (_, state, child) => Visibility(
              child: child!,
              replacement: const Center(
                child: AlternativeLauncherView()
              ),
              visible: state.launcherVisible
            ),
            child: Scaffold(
              backgroundColor: Colors.transparent,
              appBar: FocusAwareAppBar(key: _appBarKey),
              body: Padding(
                padding: EdgeInsets.zero,
                child: Consumer<AppsService>(
                  builder: (context, appsService, _) {
                    if (appsService.initialized) {
                      return Selector<WatchNextService, bool>(
                        selector: (_, watchNext) => watchNext.programs.isNotEmpty,
                        builder: (context, hasContinuingPrograms, _) =>
                            Selector<SettingsService, ({bool show, int order})>(
                              selector: (_, settings) => (
                                show: settings.showContinueWatching,
                                order: settings.continueWatchingOrder,
                              ),
                              builder: (context, cwSettings, _) =>
                                  // Lazy: only sections near the viewport are
                                  // built. cacheExtent keeps the next row laid
                                  // out so D-pad up/down can find it.
                                  LayoutBuilder(builder: (context, constraints) => ListView(
                                    physics: const ClampingScrollPhysics(),
                                    // Inset inside the list, not around it: the list clips at its
                                    // edge and would cut the focused tile's shadow.
                                    padding: _listPadding(context, constraints.maxHeight, appsService.launcherSections),
                                    cacheExtent: 400,
                                    children: _sections(
                                        appsService.launcherSections,
                                        continueWatchingActive:
                                            cwSettings.show &&
                                            hasContinuingPrograms,
                                        continueWatchingOrder:
                                            cwSettings.order),
                                  )),
                            ),
                    );
                    }
                    else {
                      return _emptyState(context);
                    }
                  }
                )
              )
            )
          ))
        ]
      )
  );

  List<Widget> _sections(
    List<LauncherSection> sections, {
    bool continueWatchingActive = false,
    int continueWatchingOrder = 0,
  }) {
    List<Widget> children = [];
    bool firstCategoryFound = false;
    bool cwInserted = false;

    int sectionIdx = 0;
    for (var section in sections) {
      if (continueWatchingActive && !cwInserted && sectionIdx == continueWatchingOrder) {
        final bool isFirstSection = !firstCategoryFound;
        children.add(ContinueWatchingRow(isFirstSection: isFirstSection));
        cwInserted = true;
        firstCategoryFound = true;
      }

      final Key sectionKey = Key(section.id.toString());

      if (section is LauncherSpacer) {
        children.add(SizedBox(key: sectionKey, height: section.height.toDouble()));
        sectionIdx++;
        continue;
      }

      Category category = section as Category;
      Widget categoryWidget;

      // Pass isFirstSection only to the first category found
      bool isFirstSection = !firstCategoryFound;
      if (isFirstSection) firstCategoryFound = true;

      switch (category.type) {
        case CategoryType.row:
          categoryWidget = CategoryRow(
              key: sectionKey,
              category: category,
              applications: category.applications,
              isFirstSection: isFirstSection
          );
          break;
        case CategoryType.grid:
          categoryWidget = AppsGrid(
              key: sectionKey,
              category: category,
              applications: category.applications,
              isFirstSection: isFirstSection
          );
          break;
      }

      children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: categoryWidget
      ));
      sectionIdx++;
    }

    if (continueWatchingActive && !cwInserted) {
      final bool isFirstSection = !firstCategoryFound;
      children.add(ContinueWatchingRow(isFirstSection: isFirstSection));
      cwInserted = true;
      firstCategoryFound = true;
    }

    final dimmed = context.read<LookSettings?>()?.dimmedRowOpacity ?? 1;
    if (dimmed == 1) return children;
    var row = 0;
    return [
      for (final child in children)
        child is SizedBox ? child : DimmedRow(key: child is Padding ? child.child!.key : child.key,
            selected: _selectedRow, index: row++, opacity: dimmed, child: child),
    ];
  }

  EdgeInsets _listPadding(BuildContext context, double height, List<LauncherSection> sections) {
    final look = context.watch<LookSettings?>();
    if (look == null || !look.lowRowLayout) return const EdgeInsets.fromLTRB(16, 8, 16, 0);
    final rows = sections.whereType<Category>();
    return EdgeInsets.fromLTRB(40, lowRowTopPadding(height, (rows.isEmpty ? 110 : rows.first.rowHeight).toDouble()), 40, 24);
  }

  Widget _wallpaper(BuildContext context, WallpaperService wallpaperService) {
    final shade = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withOpacity(0.35),
            Colors.black.withOpacity(0.15),
            Colors.black.withOpacity(0.45),
          ],
        ),
      ),
    );
    // Aerial Views' playback shows through the see-through window, so only the rows' shading
    // is drawn, and it goes with the rows. Without the playback, the photos and wallpaper are drawn.
    if (context.watch<PlaybackService?>()?.available ?? false) {
      return RowsFade(child: SizedBox.expand(child: shade));
    }

    Widget background;
    if (wallpaperService.wallpaper != null) {
      final physicalSize = MediaQuery.sizeOf(context);
      background = Image(
        image: wallpaperService.wallpaper!,
        key: Key("background_${wallpaperService.version}"),
        fit: BoxFit.cover,
        height: physicalSize.height,
        width: physicalSize.width
      );
    }
    else {
      background = Container(key: const Key("background"), decoration: BoxDecoration(gradient: wallpaperService.gradient.gradient));
    }

    final photos = context.watch<PhotoService?>();
    if (photos?.current != null) {
      background = PhotoBackground(photo: photos!.current!, onUnreadable: photos.reject, placeholder: background);
    }

    return Stack(fit: StackFit.expand, children: [background, shade]);
  }

  Widget _emptyState(BuildContext context) {
    AppLocalizations localizations = AppLocalizations.of(context)!;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(localizations.loading, style: Theme.of(context).textTheme.titleLarge),
        ],
      ),
    );
  }
}

class _NoPainter extends CustomPainter {
  const _NoPainter();

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool shouldRepaint(_NoPainter oldDelegate) => false;
}
