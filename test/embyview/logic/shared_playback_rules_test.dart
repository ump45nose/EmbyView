import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';

const movie = MediaCard(
  id: 'm',
  kind: MediaKind.movie,
  title: '电影',
  duration: Duration(minutes: 100),
);
const e1 = MediaCard(
  id: 'e1',
  kind: MediaKind.episode,
  title: '第一集',
  seriesId: 'show',
  seasonId: 's1',
  seasonNumber: 1,
  episodeNumber: 1,
  duration: Duration(minutes: 50),
);
const e2 = MediaCard(
  id: 'e2',
  kind: MediaKind.episode,
  title: '第二集',
  seriesId: 'show',
  seasonId: 's1',
  seasonNumber: 1,
  episodeNumber: 2,
);
const e3 = MediaCard(
  id: 'e3',
  kind: MediaKind.episode,
  title: '第三集',
  seriesId: 'show',
  seasonId: 's2',
  seasonNumber: 2,
  episodeNumber: 1,
);
const special = MediaCard(
  id: 'sp',
  kind: MediaKind.episode,
  title: '特别篇原名',
  seriesId: 'show',
  seasonNumber: 0,
  episodeNumber: 1,
  duration: Duration(minutes: 50),
);
const s1 = SeasonSummary(id: 's1', name: '第一季', number: 1, total: 2);
const s2 = SeasonSummary(id: 's2', name: '第二季', number: 2, total: 1);
const seasons = [
  SeasonEpisodes(
    season: s1,
    episodes: [
      EpisodeCard(card: e1, episodeNumber: 1, played: true),
      EpisodeCard(
        card: e2,
        episodeNumber: 2,
        resumePosition: Duration(minutes: 2),
      ),
    ],
    playedCount: 1,
  ),
  SeasonEpisodes(
    season: s2,
    episodes: [EpisodeCard(card: e3, episodeNumber: 1)],
    playedCount: 0,
  ),
];
ResumeCard resume(MediaCard card, Duration position, {Duration? duration}) =>
    ResumeCard(
      card: card,
      target: PlayTarget(itemId: card.id),
      position: position,
      duration: duration,
    );

void main() {
  test('单集副标题优先已看，再显示剩余时间或片长', () {
    String caption(MediaCard card, {bool played = false, int minutes = 0}) =>
        episodeCaption(EpisodeCard(
          card: card,
          episodeNumber: 1,
          played: played,
          resumePosition: Duration(minutes: minutes),
        ));
    expect(caption(e1, played: true, minutes: 12), '已看');
    expect(caption(e1, minutes: 12), '剩 38 分钟');
    expect(caption(e1, minutes: 50), '即将看完');
    expect(caption(e1), '50 分钟');
    expect(caption(e2, minutes: 2), '');
    expect(caption(e2), '');
    expect(caption(const MediaCard(
      id: 'long', kind: MediaKind.episode, title: '长集',
      duration: Duration(minutes: 116, seconds: 31),
    )), '117 分钟');
  });

  group('续看文案', () {
    test('电影、剧集、特别篇和小时格式', () {
      expect(
        resumeCaption(resume(movie, const Duration(minutes: 59))),
        '剩 41 分钟',
      );
      expect(
        resumeCaption(resume(e1, const Duration(minutes: 19))),
        'S1 E1 · 剩 31 分钟',
      );
      expect(
        resumeCaption(resume(special, const Duration(minutes: 19))),
        '特别篇原名 · 剩 31 分钟',
      );
      expect(
        resumeCaption(resume(movie, const Duration(minutes: 35))),
        '剩 1 小时 05 分',
      );
      expect(
        resumeCaption(resume(movie, const Duration(minutes: 40))),
        '剩 1 小时',
      );
    });
    test('无进度为空，未知时长不捏造剩余时间', () {
      expect(resumeCaption(null), '');
      expect(resumeCaption(resume(movie, Duration.zero)), '');
      expect(resumeCaption(resume(e2, const Duration(minutes: 5))), 'S1 E2');
    });
  });
  test('下一集零进度保留身份，续看符号只跟真实进度走', () {
    expect(resumeCaption(resume(e1, Duration.zero)), 'S1 E1');
    expect(resumeCaption(resume(special, Duration.zero)), '特别篇原名');
    expect(resumeCaption(resume(e1, const Duration(seconds: -1))), 'S1 E1');
    expect(hasResumeProgress(null), isFalse);
    expect(hasResumeProgress(resume(e1, Duration.zero)), isFalse);
    expect(hasResumeProgress(resume(e1, const Duration(seconds: 1))), isTrue);
  });
  test('季进度覆盖未打开季、当前季、全看完与空季', () {
    const partial = SeasonSummary(
      id: 's',
      name: '季',
      total: 10,
      playedCount: 3,
    );
    const done = SeasonSummary(id: 's', name: '季', total: 10, playedCount: 10);
    const empty = SeasonSummary(id: 's', name: '季', total: 0);
    expect(seasonWatchProgress(partial).progressLabel, isNull);
    expect(seasonWatchProgress(partial, current: true).progressLabel, '3 / 10');
    expect(seasonWatchProgress(done).allWatched, isTrue);
    expect(seasonWatchProgress(done, current: true).progressLabel, isNull);
    expect(seasonWatchProgress(empty).allWatched, isFalse);
    expect(seasonWatchProgress(empty).progressLabel, isNull);
    expect(seasonWatchProgress(s1, current: true).progressLabel, '0 / 2');
    expect(
      seasonWatchProgress(
        partial,
        loaded: const SeasonEpisodes(
          season: done,
          episodes: [],
          playedCount: 10,
        ),
      ).allWatched,
      isTrue,
    );
  });
  group('详情定位', () {
    test('优先服务端目标，跨季同时返回季和首张完整显示的集', () {
      final result = selectDetailNextUp(
        seasons: seasons,
        currentSeasonId: 's1',
        preferredEpisodeId: 'e3',
      );
      expect(result.episode?.card.id, 'e3');
      expect(result.season?.id, 's2');
      expect(result.seasonNumber, 2);
    });
    test('未命中目标时维持当前季的续看、未看、首集优先级', () {
      expect(
        selectDetailNextUp(
          seasons: seasons,
          currentSeasonId: 's1',
        ).episode?.card.id,
        'e2',
      );
      expect(
        selectDetailNextUp(
          seasons: seasons,
          currentSeasonId: 's2',
        ).episode?.card.id,
        'e3',
      );
      expect(
        selectDetailNextUp(
          seasons: const [],
          currentSeasonId: null,
          fallbackSeasonNumber: 3,
        ).seasonNumber,
        3,
      );
    });
  });
  group('下一集目标', () {
    test('同季、跨季、最后一集、电影', () {
      expect(
        nextEpisodeTarget(current: e1, orderedEpisodes: [e1, e2, e3])?.itemId,
        'e2',
      );
      expect(
        nextEpisodeTarget(current: e2, orderedEpisodes: [e1, e2, e3])?.itemId,
        'e3',
      );
      expect(
        nextEpisodeTarget(current: e3, orderedEpisodes: [e1, e2, e3]),
        isNull,
      );
      expect(
        nextEpisodeTarget(current: movie, orderedEpisodes: [movie, e1]),
        isNull,
      );
      expect(nextEpisodeTarget(current: e1, orderedEpisodes: [e2, e3]), isNull);
    });
    test('服务端结果优先，明确没有下一集时不由本地猜测', () {
      expect(
        nextEpisodeTarget(
          current: e1,
          orderedEpisodes: [e1, e2, e3],
          serverNextUpKnown: true,
          serverNextUp: e3,
        )?.itemId,
        'e3',
      );
      expect(
        nextEpisodeTarget(
          current: e1,
          orderedEpisodes: [e1, e2],
          serverNextUpKnown: true,
        ),
        isNull,
      );
    });
  });
}
