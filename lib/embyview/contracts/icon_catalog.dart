import 'package:flutter/foundation.dart';

/// Vector icon definition ported from `.spec/mockups/proto.js`.
/// Renders crisp duotone strokes in cinema theme and deterministic hand-wobbled
/// doodle strokes with an offset terracotta/accent fill block in paper theme.
/// Icons marked [solid] render identically across both themes.
@immutable
class EvIconData {
  const EvIconData(
    this.key,
    this.spec, {
    this.cinemaSpec,
    this.solid = false,
    this.viewBox = 24.0,
    this.cinemaStrokeWidth = 1.75,
    this.doodleStrokeWidth = 1.7,
  });

  final String key, spec;
  final String? cinemaSpec;
  final bool solid;
  final double viewBox, cinemaStrokeWidth, doodleStrokeWidth;
}

/// Complete EmbyView icon catalog ported from `.spec/mockups/proto.js`.
abstract final class EvIcons {
  // Navigation & default zones
  static const navHome = EvIconData('nav_home', 'p 3.4,11.8 12,4.2 20.6,11.8 | p 6,10.2 6,20 18,20 18,10.2 | R 10,14.2,4,5.8');
  static const navAnime = EvIconData('nav_anime', 'O 12,12,3.2 | c 12,6.6,3.3 | c 17.1,10.3,3.3 | c 15.2,16.4,3.3 | c 8.8,16.4,3.3 | c 6.9,10.3,3.3 | d 12,12', cinemaSpec: 'petals | d 12,12.4');
  static const navMovie = EvIconData('nav_movie', 'R 3.8,10,16.4,10.2 | P 3.4,9.6 19.5,5.4 18.8,2.9 2.8,7.1 | p 7.4,5.9 9,8.3 | p 11.8,4.7 13.4,7.1 | p 16.1,3.6 17.6,6');
  static const navTv = EvIconData('nav_tv', 'r 3,7.5,18,12.6 | p 8.4,3.4 12,7.3 15.6,3.4 | F 5.8,10.3 14,10.3 13.2,17.4 5.8,17.6 | d 18,11.2 | d 18,14.4');
  static const navDoc = EvIconData('nav_doc', 'p 2.8,19.6 9,10.4 13.4,16.2 15.8,13 21.2,19.6 | p 2.4,19.9 21.6,19.9 | C 16.6,6.4,2.5');
  static const navBox = EvIconData('nav_box', 'R 8.4,3.6,7.2,15.6 | p 8.4,5.6 3.4,7.4 5.8,19 8.4,19.2 | p 15.6,5.6 20.6,7.4 18.2,19 15.6,19.2');
  static const navSearch = EvIconData('nav_search', 'O 9.6,9.6,2.6 | c 10.5,10.5,6.6 | p 15.4,15.4 20.6,20.6', cinemaSpec: 'O 10.5,10.5,6.6 | c 10.5,10.5,6.6 | p 15.4,15.4 20.6,20.6');

  // Solid icons (identical in cinema and paper)
  static const play = EvIconData('play', 'solid_play', solid: true);
  static const pause = EvIconData('pause', 'solid_pause', solid: true);
  static const prev = EvIconData('prev', 'solid_prev', solid: true);
  static const next = EvIconData('next', 'solid_next', solid: true);
  static const more = EvIconData('more', 'solid_more', solid: true);
  static const star = EvIconData('star', 'solid_star', solid: true);
  // The player's screen lock, the same shape as on the phone.
  static const screenLock = EvIconData('screen_lock', 'solid_screen_lock', solid: true);
  static const screenUnlock = EvIconData('screen_unlock', 'solid_screen_unlock', solid: true);

  // Actions, player & settings
  static const plus = EvIconData('plus', 'p 12,4.5 12,19.5 | p 4.5,12 19.5,12', cinemaStrokeWidth: 2.3);
  static const check = EvIconData('check', 'p 4.6,12.6 9.6,17.4 19.4,6.6', cinemaStrokeWidth: 2.3);
  static const left = EvIconData('left', 'p 15,4.6 7.6,12 15,19.4', cinemaStrokeWidth: 2.3);
  static const right = EvIconData('right', 'p 9,4.6 16.4,12 9,19.4', cinemaStrokeWidth: 2.3);
  static const down = EvIconData('down', 'p 5.6,9 12,15.4 18.4,9', cinemaStrokeWidth: 2.3);
  static const x = EvIconData('x', 'p 6,6 18,18 | p 18,6 6,18', cinemaStrokeWidth: 2.3);
  static const search = EvIconData('search', 'O 9.6,9.6,2.6 | c 10.5,10.5,6.6 | p 15.4,15.4 20.6,20.6', cinemaSpec: 'O 10.5,10.5,6.6 | c 10.5,10.5,6.6 | p 15.4,15.4 20.6,20.6');
  static const sort = EvIconData('sort', 'p 4,7 20,7 | p 7,12 17,12 | p 10,17 14,17');
  static const filter = EvIconData('filter', 'B 3.5,5.5 20.5,5.5 14,12.8 14,19 10,17 10,12.8');
  static const sortTitle = EvIconData('sort_title', 'p 3.6,18 7.5,6 11.4,18 | p 5,14.4 10,14.4 | p 14.4,7.5 20.4,7.5 | p 14.4,12 20.4,12 | p 14.4,16.5 18.6,16.5');
  static const calendar = EvIconData('calendar', 'R 3.8,5.8,16.4,14.4 | p 3.8,10.6 20.2,10.6 | p 8.2,3.4 8.2,7.2 | p 15.8,3.4 15.8,7.2 | d 8.4,14.6 | d 12,14.6 | d 15.6,14.6');
  static const ratingStar = EvIconData('rating_star', 'B 12,3.2 14.7,8.7 20.8,9.6 16.4,13.9 17.4,20 12,17.1 6.6,20 7.6,13.9 3.2,9.6 9.3,8.7');
  static const arrowUp = EvIconData('arrow_up', 'p 12,19 12,5 | p 6.6,10.4 12,5 17.4,10.4', cinemaStrokeWidth: 2.1);
  static const arrowDown = EvIconData('arrow_down', 'p 12,5 12,19 | p 6.6,13.6 12,19 17.4,13.6', cinemaStrokeWidth: 2.1);
  static const tag = EvIconData('tag', 'B 4.2,4.2 11.4,4.2 20.2,13 13,20.2 4.2,11.4 | d 8.6,8.6');
  static const sun = EvIconData('sun', 'C 12,12,4.2 | p 12,3 12,5.4 | p 12,18.6 12,21 | p 3,12 5.4,12 | p 18.6,12 21,12 | p 5.6,5.6 7.3,7.3 | p 16.7,16.7 18.4,18.4 | p 18.4,5.6 16.7,7.3 | p 7.3,16.7 5.6,18.4');
  static const spark = EvIconData('spark', 'B 12,3 13.9,10.1 21,12 13.9,13.9 12,21 10.1,13.9 3,12 10.1,10.1');
  static const aisub = EvIconData(
    'aisub',
    'openbox_tr | p 7,11.5 14,11.5 | p 7,15 10,15 | p 12.5,15 17,15 | star4 19,5,3.2',
  );
  static const cc = EvIconData('cc', 'r 3,5,18,14 | a 9.6,12,2.6,40,320 | a 15.8,12,2.6,40,320');
  static const audio = EvIconData('audio', 'p 4,10 4,14 | p 8,7 8,17 | p 12,4 12,20 | p 16,8 16,16 | p 20,10.5 20,13.5');
  static const image = EvIconData('image', 'r 3,5,18,14 | C 9,10,1.8 | B 3.4,17.6 9,12.6 12.6,15.6 15.4,13 20.6,17.6');
  static const chapters = EvIconData('chapters', 'd 5,7 | p 9,7 19.5,7 | d 5,12 | p 9,12 19.5,12 | d 5,17 | p 9,17 19.5,17');
  static const vol = EvIconData('vol', 'B 3.8,9.4 7.4,9.4 12,5.4 12,18.6 7.4,14.6 3.8,14.6 | a 12.5,12,4,-45,45 | a 12.5,12,7.6,-48,48');
  static const mute = EvIconData('mute', 'B 3.8,9.4 7.4,9.4 12,5.4 12,18.6 7.4,14.6 3.8,14.6 | p 16.2,9.4 21,14.6 | p 21,9.4 16.2,14.6');
  static const back10 = EvIconData('back10', 'a 12,12,7.8,180,-130 | p 4.2,4.4 4.2,9.2 9,9.2 | lbl 12.4,15.4,6.6,10');
  static const fwd10 = EvIconData('fwd10', 'a 12,12,7.8,0,310 | p 19.8,4.4 19.8,9.2 15,9.2 | lbl 11.6,15.4,6.6,10');
  static const pip = EvIconData(
    'pip',
    'openbox_br | R 13.5,13.5,7.5,5.5 | p 7.5,8.8 11.1,12.4 | p 11.1,9.4 11.1,12.4 8.1,12.4',
  );
  static const full = EvIconData('full', 'p 4,9 4,4 9,4 | p 15,4 20,4 20,9 | p 4,15 4,20 9,20 | p 15,20 20,20 20,15');
  static const gear = EvIconData('gear', 'O 12,12,6.6 | c 12,12,3 | c 12,12,6.6 | p 19,12 21.4,12 | p 16.9,16.9 18.6,18.6 | p 12,19 12,21.4 | p 7.1,16.9 5.4,18.6 | p 5,12 2.6,12 | p 7.1,7.1 5.4,5.4 | p 12,5 12,2.6 | p 16.9,7.1 18.6,5.4');
  static const users = EvIconData('users', 'C 9,8,3.4 | a 9,21.5,6.6,195,345 | c 16.8,8.6,2.7 | a 16.8,20.2,5,235,335');
  static const person = EvIconData('person', 'c 12,8.5,3.6 | a 12,21.5,7.2,195,345');
  static const film = EvIconData('film', 'F 8.5,6 15.5,6 15.5,18 8.5,18 | r 3,4,18,16 | p 7,4 7,20 | p 17,4 17,20 | p 3,9 7,9 | p 3,15 7,15 | p 17,9 21,9 | p 17,15 21,15');
  static const wave = EvIconData('wave', 'p 3,12 5,12 7,7 10,17 13,3.6 16,15 18,12 21,12');
  static const key = EvIconData('key', 'C 8,15.5,4 | p 11,12.5 20,3.5 | p 17,6.5 20,9.5 | p 14.6,8.9 16.6,10.9');
  static const info = EvIconData('info', 'c 12,12,9 | p 12,11 12,17 | d 12,7.6');
  static const shuffle = EvIconData('shuffle', 'p 16,4 20,4 20,8 | p 4,20 20,4 | p 20,16 20,20 16,20 | p 14.6,14.6 20,20 | p 4,4 9.4,9.4');
  static const grid = EvIconData('grid', 'R 4,4,6.5,6.5 | r 13.5,4,6.5,6.5 | r 4,13.5,6.5,6.5 | R 13.5,13.5,6.5,6.5');
  static const eps = EvIconData('eps', 'r 3.5,5,7,6 | r 13.5,5,7,6 | r 3.5,14,7,6 | r 13.5,14,7,6');
  static const ok = EvIconData('ok', 'O 12,12,9 | c 12,12,9 | p 7.6,12.4 10.6,15.4 16.6,9');
  static const a4k = EvIconData(
    'a4k',
    'openbox_tr | lbl 12,15.5,7.6,4K | star4 19,5,3.2',
  );
  static const learn = EvIconData(
    'learn',
    'B 2.5,9.5 12,5 21.5,9.5 12,14 | learn_cap | p 21.5,9.5 21.5,15',
  );
  static const repeat = EvIconData(
    'repeat',
    'p 4,11 4,9 6,6 19,6 16,3 | p 20,13 20,15 18,18 5,18 8,21',
    cinemaSpec: 'repeat_arrows',
  );
  static const endpause = EvIconData('endpause', 'p 4,12 13,12 | p 15,6 15,18 | p 19.5,6 19.5,18');
  static const mask = EvIconData('mask', 'r 3,7,18,10 | p 7,12 9.2,12 | p 11,12 13,12 | p 14.8,12 17,12');
  static const warn = EvIconData('warn', 'B 12,4 21,20 3,20 | p 12,10 12,14.5 | d 12,17.2');
  static const retry = EvIconData('retry', 'a 12,12,7.5,-135,180 | p 4.5,4.5 4.5,8.5 8.5,8.5');
  static const list = EvIconData('list', 'p 5,7 19,7 | p 5,12 19,12 | p 5,17 14,17');
  static const cmp = EvIconData('cmp', 'p 9,6.5 4,12 9,17.5 | p 15,6.5 20,12 15,17.5');
  static const palette = EvIconData('palette', 'O 15.4,15,2.2 | c 12,12,8.8 | d 8,9.4 | d 12,6.8 | d 16,9.2 | d 7.6,14', cinemaSpec: 'palette_shape | d 7.5,11 | d 10.5,7.2 | d 15,7.5');
  static const lang = EvIconData('lang', 'p 3.4,6.4 12.6,6.4 | p 8,4 8,6.4 | p 10.8,6.4 6,15 | p 5.4,9.6 11,15 | B 12.4,20 16.4,10.4 20.6,20 | p 13.8,16.8 19.2,16.8');
  static const stack = EvIconData('stack', 'R 4,9,16,11 | p 6,6.2 18,6.2 | p 8.4,3.6 15.6,3.6');
  static const edit = EvIconData('edit', 'B 4,20 4.6,16 16,4.6 19.4,8 8,19.4 | p 13.8,6.8 17.2,10.2');
  static const zones = EvIconData('zones', 'R 3.5,3.5,7.5,7.5 | r 13,3.5,7.5,7.5 | r 3.5,13,7.5,7.5 | p 16.75,13.4 16.75,20.1 | p 13.4,16.75 20.1,16.75');

  // Additional custom zone icons (20 total in zoneIcons)
  static const heart = EvIconData('heart', 'S 12,20 6.6,15.4 3.6,10.8 4.2,6.8 7.6,4.6 10.6,5.4 12,7.6 13.4,5.4 16.4,4.6 19.8,6.8 20.4,10.8 17.4,15.4');
  static const rocket = EvIconData('rocket', 'S 12,2.6 15,6.8 15.6,13.6 14,17.2 10,17.2 8.4,13.6 9,6.8 | c 12,9.8,1.8 | p 8.6,12.8 5.6,15.6 5.6,18.6 9.2,17.2 | p 15.4,12.8 18.4,15.6 18.4,18.6 14.8,17.2 | p 10.8,19.4 12,21.6 13.2,19.4');
  static const ghost = EvIconData('ghost', 'S 6,19.6 5.8,10.6 7.4,5.6 12,3.6 16.6,5.6 18.2,10.6 18,19.6 15.6,18 13.8,20 12,18.2 10.2,20 8.4,18 | d 9.6,10.6 | d 14.4,10.6');
  static const music = EvIconData('music', 'C 7.6,17.6,2.6 | C 16.6,15.6,2.6 | p 10.2,17.6 10.2,5.6 19.2,3.6 19.2,15.6 | p 10.2,9 19.2,7');
  static const balloon = EvIconData('balloon', 'S 12,3 16.6,5.2 17.6,9.8 15,14.4 12,15.8 9,14.4 6.4,9.8 7.4,5.2 | P 11,16.2 13,16.2 12,17.6 | p 12,17.6 10.8,19.4 12.6,21.4');
  static const ball = EvIconData('ball', 'C 12,12,8.6 | p 3.4,12 20.6,12 | p 12,3.4 12,20.6 | a 4.4,12,6.2,-62,62 | a 19.6,12,6.2,118,242');
  static const book = EvIconData('book', 'B 12,6.6 7.6,4.8 3.4,5.4 3.4,18.4 7.6,17.8 12,19.6 | P 12,6.6 16.4,4.8 20.6,5.4 20.6,18.4 16.4,17.8 12,19.6');
  static const globe = EvIconData('globe', 'C 12,12,8.6 | s 12,3.4 15.4,7.6 15.4,16.4 12,20.6 8.6,16.4 8.6,7.6 | p 3.8,9.2 20.2,9.2 | p 3.8,14.8 20.2,14.8');
  static const crown = EvIconData('crown', 'B 3.6,8 8,12 12,5 16,12 20.4,8 18.6,18 5.4,18 | p 5.4,20.8 18.6,20.8');
  static const clock = EvIconData('clock', 'C 12,12,8.6 | p 12,7 12,12 15.4,14.2');
  static const leaf = EvIconData('leaf', 'S 4.8,19.2 5,11.6 9.4,6.2 19.2,4.8 18,13.4 12.4,18.4 | p 4.8,19.2 14.4,9.6');
  static const flame = EvIconData('flame', 'S 12,2.8 16.4,8.8 17.6,14.2 15.6,19 12,20.8 8.4,19 6.4,14.2 8.2,10.2 10.4,11.8 10.8,7.2 | P 12,20.6 10.2,17.4 12,14.2 13.8,17.4');
  static const cat = EvIconData('cat', 'S 4.8,19.6 4.8,10.6 5.8,4 9.6,7.6 14.4,7.6 18.2,4 19.2,10.6 19.2,19.6 | d 9.4,13 | d 14.6,13 | p 11.2,15.8 12,16.6 12.8,15.8');

  // 48x48 editorial illustrations (ISPEC)
  static const illClock = EvIconData('ill_clock', 'O 24,27,14 | c 24,27,14 | p 24,18 24,27 30.5,31 | p 19,6.5 29,6.5 | p 24,6.5 24,12.5 | p 35,13.5 38.5,10', viewBox: 48, cinemaStrokeWidth: 2.1, doodleStrokeWidth: 2.1);
  static const illTv = EvIconData('ill_tv', 'F 10,16 31,16 29.5,32 10,32 | r 6,12,36,24.5 | p 17,5.5 24,12 31,5.5 | p 14,41 34,41 | B 38,2.5 39.2,6.8 43.5,8 39.2,9.2 38,13.5 36.8,9.2 32.5,8 36.8,6.8', viewBox: 48, cinemaStrokeWidth: 2.1, doodleStrokeWidth: 2.1);
  static const illEmpty = EvIconData('ill_empty', 'O 19,19,8.5 | c 20,20,12.5 | p 29.5,29.5 42,42 | p 14,21 17.5,16.5 21,23 25,17.5', viewBox: 48, cinemaStrokeWidth: 2.1, doodleStrokeWidth: 2.1);
  static const illSofa = EvIconData('ill_sofa', 'R 8,20,32,12 | p 4,32 4,22 8,20 | p 44,32 44,22 40,20 | p 4,32 44,32 | p 8,32 8,38 | p 40,32 40,38 | p 12,20 12,12 36,12 36,20', viewBox: 48, cinemaStrokeWidth: 2.1, doodleStrokeWidth: 2.1);
  static const illDl = EvIconData('ill_dl', 'R 8,30,32,10 | p 24,6 24,26 | p 15,18 24,27 33,18 | B 37.5,4 38.7,7.8 42.5,9 38.7,10.2 37.5,14 36.3,10.2 32.5,9 36.3,7.8', viewBox: 48, cinemaStrokeWidth: 2.1, doodleStrokeWidth: 2.1);
  static const illPlug = EvIconData('ill_plug', 'r 6,14,24,20 | p 30,20 40,20 | p 30,28 40,28 | p 2,24 6,24 | p 12,8 12,14 | p 24,8 24,14 | p 18,34 18,42', viewBox: 48, cinemaStrokeWidth: 2.1, doodleStrokeWidth: 2.1);
  static const illAnki = EvIconData('ill_anki', 'R 6,10,26,30 | r 16,6,26,30 | p 22,16 36,16 | p 22,22 32,22 | B 29,26 30.4,29.6 34,31 30.4,32.4 29,36 27.6,32.4 24,31 27.6,29.6', viewBox: 48, cinemaStrokeWidth: 2.1, doodleStrokeWidth: 2.1);
  static const illPerson = EvIconData('ill_person', 'C 24,17,8 | a 24,46,16,200,340 | p 34,8 42,8 | p 38,4 38,12', viewBox: 48, cinemaStrokeWidth: 2.1, doodleStrokeWidth: 2.1);

  // Paper theme smiley avatars (FSPEC)
  static const faceSfw = EvIconData('face_sfw', 'd 9,10.6 | d 15,10.6 | a 12,12.6,4.6,25,155', cinemaStrokeWidth: 1.5, doodleStrokeWidth: 1.5);
  static const faceFamily = EvIconData('face_family', 'd 9,11.4 | d 15,11.4 | p 9.6,16.2 14.4,16.2 | a 12,13,8.2,205,335', cinemaStrokeWidth: 1.5, doodleStrokeWidth: 1.5);
  static const faceGuest = EvIconData('face_guest', 'a 9,11.6,1.6,200,340 | a 15,11.6,1.6,200,340 | a 12,13.4,3.8,25,155 | p 4.6,7.6 19.4,7.6 | p 7.6,7.6 8.8,3.6 15.2,3.6 16.4,7.6', cinemaStrokeWidth: 1.5, doodleStrokeWidth: 1.5);

  // Stage 7 supplement dual-theme icons (proto.js DSPEC L1469-1480)
  static const server = EvIconData('server', 'R 4,4,16,6.5 | R 4,13.5,16,6.5 | d 7.5,7.2 | d 7.5,16.7 | p 11,7.2 16.5,7.2 | p 11,16.7 16.5,16.7');
  static const folder = EvIconData('folder', 'B 3,6 9.5,6 11.5,8.5 21,8.5 21,19 3,19');
  static const download = EvIconData('download', 'p 12,3.5 12,14.5 | p 7.5,10.5 12,15 16.5,10.5 | p 4,15.5 4,20 20,20 20,15.5');
  static const halfArrowDown = EvIconData(
    'half_arrow_down',
    'p 10,4.5 10,19.5 15.6,13.9',
    cinemaStrokeWidth: 2.1,
    doodleStrokeWidth: 2.0,
  );
  static const lock = EvIconData('lock', 'R 5,10.5,14,10 | a 12,10.5,4.2,180,360 | d 12,15.4');
  static const unlock = EvIconData('unlock', 'R 5,11,14,9.5 | a 12,9.5,4.2,180,315 | d 12,15.6');
  static const prevCue = EvIconData('prev_cue', 'p 6.5,6.5 6.5,17.5 | p 17,6.5 10.5,12 17,17.5', cinemaStrokeWidth: 2.0);
  static const nextCue = EvIconData('next_cue', 'p 17.5,6.5 17.5,17.5 | p 7,6.5 13.5,12 7,17.5', cinemaStrokeWidth: 2.0);
  static const slowSpeed = EvIconData('slow_speed', 'a 12,15,7.8,180,360 | p 12,15 16.4,10.2 | d 12,15');
  static const eye = EvIconData('eye', 'a 12,16.5,10.2,218,322 | a 12,7.5,10.2,38,142 | C 12,12,2.6');
  static const eyeOff = EvIconData('eye_off', 'a 12,16.5,10.2,218,322 | a 12,7.5,10.2,38,142 | c 12,12,2.4 | p 4.5,4.5 19.5,19.5');
  static const pauseCue = EvIconData('pause_cue', 'c 12,12,8.5 | p 9.6,8.8 9.6,15.2 | p 14.4,8.8 14.4,15.2');
  static const panelRight = EvIconData('panel_right', 'r 3.5,4.5,17,15 | p 14.5,4.5 14.5,19.5');
  static const logout = EvIconData('logout', 'p 13,4 5,4 5,20 13,20 | p 10,12 20.5,12 | p 17,8.5 20.5,12 17,15.5');
  static const keyboard = EvIconData('keyboard', 'R 2.5,6,19,12 | d 6.2,9.6 | d 9.8,9.6 | d 13.4,9.6 | d 17,9.6 | p 7,14.4 17,14.4');
  static const nowifi = EvIconData('nowifi', 'a 12,19,13,228,312 | a 12,19,8.5,226,314 | a 12,19,4,222,318 | d 12,19 | p 4,4 20,20');
  static const hourglass = EvIconData('hourglass', 'p 6,3 18,3 | p 6,21 18,21 | p 7.5,3 7.5,6.5 12,12 7.5,17.5 7.5,21 | p 16.5,3 16.5,6.5 12,12 16.5,17.5 16.5,21 | F 9,19.8 15,19.8 12,15.8');
  static const shield = EvIconData('shield', 'B 12,2.8 19.5,5.5 19,13.5 12,21 5,13.5 4.5,5.5 | p 12,8 12,12.6 | d 12,16');
  static const refresh = EvIconData('refresh', 'a 12,12,7.5,40,320 | p 18.6,3.4 17.8,7.3 13.9,6.6');
  static const ccOff = EvIconData('cc_off', 'r 3,5,18,14 | p 4.5,4.5 19.5,19.5');
  static const mic = EvIconData('mic', 'R 9,3.5,6,10 | a 12,11.5,6,0,180 | p 12,17.5 12,20.5 | p 8.8,20.5 15.2,20.5');

  // Android phone design icons (mockups/src/lib.mjs)
  static const wifi = EvIconData('wifi', 'a 12,19.4,13,-135,-45 | a 12,19.4,8.6,-135,-45 | a 12,19.4,4.4,-135,-45 | d 12,19.4');
  static const cell = EvIconData('cell', 'R 3.6,15,3.2,5 | R 8.6,11.4,3.2,8.6 | r 13.6,7.8,3.2,12.2 | r 18.6,4.2,3.2,15.8');
  static const cloud = EvIconData('cloud', 'S 7,18.6 4.2,17 3.4,14 5.2,11.2 7.6,10.6 9,7.4 12.4,5.8 15.8,7.4 17,10.6 19.6,11.6 20.8,14.6 19.4,17.6 16.6,18.6');
  static const undo = EvIconData('undo', 'p 8,4.6 4,8.6 8,12.6 | p 4,8.6 14,8.6 | a 14,13.6,5,-90,90 | p 14,18.6 8,18.6');
  static const trash = EvIconData('trash', 'p 4,6.6 20,6.6 | p 9.4,6.6 9.4,4 14.6,4 14.6,6.6 | P 6,6.6 18,6.6 17,20.4 7,20.4 | p 10.2,10.4 10.2,16.6 | p 13.8,10.4 13.8,16.6');
  static const push = EvIconData('push', 'R 3.4,7,12.4,13.4 | p 18.8,4 18.8,13.6 | p 15.8,7 18.8,4 21.8,7');
  static const user = EvIconData('user', 'C 12,8.4,3.8 | a 12,22.4,8,200,340');
  static const alert = EvIconData('alert', 'P 12,3.6 21,19.6 3,19.6 | p 12,9.6 12,13.8 | d 12,16.8');
  static const wifioff = EvIconData('wifioff', 'a 12,19.4,13,-135,-45 | a 12,19.4,8.6,-135,-45 | d 12,19.4 | p 4,4 20,20');
  static const speed = EvIconData('speed', 'a 12,15,8.4,180,360 | p 12,15 16.4,9.6 | d 12,15');
  static const pause2 = EvIconData('pause2', 'R 6,4.5,4,15 | R 14,4.5,4,15');
  static const drag = EvIconData('drag', 'p 5,8 19,8 | p 5,12 19,12 | p 5,16 19,16');
  static const card = EvIconData('card', 'R 4,4.6,16,14.8 | p 7.6,9.6 16.4,9.6 | p 7.6,13.4 13,13.4');
  static const bell = EvIconData('bell', 'S 12,3.6 15.8,5.6 17,10 17.4,14.6 19.6,17.2 4.4,17.2 6.6,14.6 7,10 8.2,5.6 | a 12,18.6,2.2,0,180');
  static const sortud = EvIconData('sortud', 'p 7.4,4 7.4,20 | p 4,7.4 7.4,4 10.8,7.4 | p 16.6,20 16.6,4 | p 13.2,16.6 16.6,20 20,16.6');
  static const funnel = EvIconData('funnel', 'P 3.6,5 20.4,5 14,12.6 14,19.6 10,17.6 10,12.6');
  static const airplane = EvIconData('airplane', 'B 12,3 13.6,4.8 13.6,9.6 20.6,13.6 20.6,15.4 13.6,13.4 13.4,18 15.8,19.8 15.8,21 12,20 8.2,21 8.2,19.8 10.6,18 10.4,13.4 3.4,15.4 3.4,13.6 10.4,9.6 10.4,4.8');

  /// The 20 selectable icons for custom zones (`ZICONS` in `proto.js`).
  static const List<EvIconData> zoneIcons = [
    navAnime, navMovie, navTv, navDoc, navBox, star, heart, rocket, ghost, music,
    balloon, ball, book, globe, crown, clock, leaf, flame, cat, spark,
  ];

  /// Complete catalog of every defined icon.
  static const List<EvIconData> all = [
    navHome, navAnime, navMovie, navTv, navDoc, navBox, navSearch,
    play, pause, prev, next, more, star, screenLock, screenUnlock, plus, check, left, right, down, x,
    search, sort, filter, sortTitle, calendar, ratingStar, arrowUp, arrowDown, tag, sun, spark, aisub, cc, audio, image, chapters, vol, mute,
    back10, fwd10, pip, full, gear, users, person, film, wave, key, info,
    shuffle, grid, eps, ok, a4k, learn, repeat, endpause, mask, warn, retry, list,
    cmp, palette, lang, stack, edit, zones,
    heart, rocket, ghost, music, balloon, ball, book, globe, crown,
    clock, leaf, flame, cat,
    server, folder, download, halfArrowDown, lock, unlock, prevCue, nextCue, slowSpeed, eye, eyeOff, pauseCue, panelRight, logout, keyboard, nowifi, hourglass, shield, refresh, ccOff, mic,
    wifi, cell, trash, push, user, alert, wifioff, speed, pause2, drag, card, bell, sortud, funnel, airplane,
    illClock, illTv, illEmpty, illSofa, illDl, illPlug, illAnki, illPerson, faceSfw, faceFamily, faceGuest,
  ];

  static final Map<String, EvIconData> _byKey = {
    for (final i in all) i.key: i,
    'no_wifi': nowifi,
    'series': navTv,
    'tvshows': navTv,
    'tv': navTv,
    'movies': navMovie,
    'movie': navMovie,
    'anime': navAnime,
    'boxsets': navBox,
    'collections': navBox,
    'box': navBox,
    'documentaries': navDoc,
    'doc': navDoc,
  };

  /// Looks up an icon by its prototype or contract key, falling back to [film].
  static EvIconData byKey(String key) => _byKey[key] ?? film;

  /// Picks a deterministic smiley avatar face for a profile id.
  static EvIconData faceFor(String id) {
    final direct = _byKey['face_$id'];
    if (direct != null) return direct;
    const faces = [faceSfw, faceFamily, faceGuest];
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return faces[h % faces.length];
  }
}
