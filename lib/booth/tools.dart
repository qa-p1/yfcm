import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/depth.dart';
import '../core/film/plays.dart';
import '../core/files/share.dart';
import '../core/moving.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import 'show.dart';

/// Where a new page of these photos is made.
String pageWay(String kind, List<Shot> shots) =>
    Uri(path: '/page', queryParameters: {'kind': kind, 'ids': shots.map((s) => s.id).join(',')}).toString();

String printWay(List<Shot> shots) =>
    Uri(path: '/paper', queryParameters: {'ids': shots.map((s) => s.id).join(',')}).toString();

bool _still(List<Shot> shots) => shots.isNotEmpty && shots.every((s) => !s.isFilm);

/// What this folder makes of photos in the roll.
List<ShotTool> boothTools(Ref ref) {
  final film = ref.watch(writeFilmProvider);
  return [
    ShotTool(
      name: 'Change the page',
      says: 'Its photos, its layout and its words',
      icon: Ph.pencilSimple,
      can: (s) => s.length == 1 && s.single.isPage,
      run: (context, ref, s) async => await context.push('/page?open=${s.single.id}'),
    ),
    ShotTool(
      name: 'Only the film',
      says: 'The moment around a live photo',
      icon: Ph.filmStrip,
      can: (s) => s.length == 1 && s.single.lives,
      run: (context, ref, s) async => await shareFiles([s.single.filmPath]),
    ),
    ShotTool(
      name: 'Collage',
      says: '120 layouts, or laid by hand. Films play on it',
      icon: Ph.layout,
      can: (s) => s.isNotEmpty && s.length <= 16,
      run: (context, ref, s) async => await context.push(pageWay('collage', s)),
    ),
    ShotTool(
      name: 'Story page',
      says: 'Tall, with words, photos and films',
      icon: Ph.deviceMobile,
      can: (s) => s.isNotEmpty && s.length <= 4,
      run: (context, ref, s) async => await context.push(pageWay('story', s)),
    ),
    ShotTool(
      name: 'Strip',
      says: 'Four photos as from a booth',
      icon: Ph.rows,
      can: (s) => s.length > 1 && s.length <= 4,
      run: (context, ref, s) async => await context.push(pageWay('strip', s)),
    ),
    ShotTool(
      name: 'Contact sheet',
      says: 'All of them on film, with a red pencil',
      icon: Ph.gridFour,
      can: (s) => s.length > 3 && s.length <= 60,
      run: (context, ref, s) async => await context.push(pageWay('contact', s)),
    ),
    ShotTool(
      name: 'Before and after',
      says: 'A line slides over the photo, as a film or GIF',
      icon: Ph.splitHorizontal,
      can: _oneLook,
      run: (context, ref, s) => openShow(context, s.single, ShowKind.slide),
    ),
    ShotTool(
      name: 'The look goes on',
      says: 'From plain to finished, as a film or GIF',
      icon: Ph.sparkle,
      can: _oneLook,
      run: (context, ref, s) => openShow(context, s.single, ShowKind.grow),
    ),
    ShotTool(
      name: 'A step to the side',
      says: 'The camera moves a little, made from near and far',
      icon: Ph.cubeFocus,
      can: (s) => _oneLook(s) && s.single.hasDepth,
      run: (context, ref, s) => openShow(context, s.single, ShowKind.side),
    ),
    if (film != null)
      ShotTool(
        name: 'As a film',
        says: 'What moves, with its sound if it has one',
        icon: Ph.filmStrip,
        can: (s) => s.length == 1 && s.single.moves,
        run: (context, ref, s) => shareFilm(context, ref, s.single),
      ),
    ShotTool(
      name: 'Print',
      says: 'On real photo paper, with lines to cut along',
      icon: Ph.printer,
      can: (s) => _still(s) && s.length <= 60,
      run: (context, ref, s) async => await context.push(printWay(s)),
    ),
  ];
}

bool _oneLook(List<Shot> s) => s.length == 1 && !s.single.isPage && !s.single.moves && !s.single.isFilm;
