import 'package:moonfin/embyview/ui/icons/ev_icons.dart';

/// TV-specific player vector icons from `.spec/mockups/tv.js` (`DSPEC`).
abstract final class EvTvPlayerIcons {
  static const headphones = EvIconData('tv_headphones', 'a 12,13.4,8,185,355 | R 3.4,13,4.2,7.4 | R 16.4,13,4.2,7.4');
  static const amp = EvIconData('tv_amp', 'r 5,2.8,14,18.4 | C 12,14.6,3.6 | c 12,7.4,1.5');
  static const skip = EvIconData('tv_skip', 'p 5,6 11,12 5,18 | p 12.4,6 18.4,12 12.4,18', cinemaStrokeWidth: 2.2);
  static const speed = EvIconData('tv_speed', 'a 12,14,8,180,360 | p 12,14 16.4,9.4 | d 12,14');
  static const bt = EvIconData('tv_bt', 'p 6.8,7.6 17,16.4 12,20.6 12,3.4 17,7.6 6.8,16.4');
  static const stopEnd = EvIconData('tv_stop_end', 'p 3.6,12 14,12 | p 10.4,8.2 14.2,12 10.4,15.8 | p 18.8,5 18.8,19');
}
