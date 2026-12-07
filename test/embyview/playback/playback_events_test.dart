import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/playback/playback_events.dart';

class ThrowingCache implements BrowseCacheInvalidator {
  @override
  void invalidateBrowseCache() => throw StateError('clear failed');
}

class Cache implements BrowseCacheInvalidator {
  int clears = 0;
  @override
  void invalidateBrowseCache() => clears++;
}

void main() {
  test('emits opening and final targets after clearing cache', () async {
    final cache = Cache();
    final bus = PlaybackEventBus(cache);
    final received = bus.ended.first;
    const event = PlaybackEnded([
      PlayTarget(itemId: 'opening'),
      PlayTarget(itemId: 'episode', seriesId: 'series'),
    ]);
    bus.emit(event);
    expect(cache.clears, 1);
    final result = await received;
    expect(result.targets, hasLength(2));
    expect(result.touches('opening'), isTrue);
    expect(result.touches('series'), isTrue);
    expect(result.touches('other'), isFalse);
    await bus.close();
    bus.emit(event);
    expect(cache.clears, 1);
  });

  test('closing old account bus does not affect new account', () async {
    final old = PlaybackEventBus();
    final next = PlaybackEventBus();
    final done = old.ended.drain<void>();
    await old.close();
    await done;
    final event = next.ended.first;
    next.emit(const PlaybackEnded([PlayTarget(itemId: 'new')]));
    expect((await event).touches('new'), isTrue);
    await next.close();
  });

  test('cache clear failure still delivers the event', () async {
    final bus = PlaybackEventBus(ThrowingCache());
    final received = bus.ended.first;
    bus.emit(const PlaybackEnded([PlayTarget(itemId: 'item')]));
    expect((await received).touches('item'), isTrue);
    await bus.close();
  });
}
