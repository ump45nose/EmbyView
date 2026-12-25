# 共用播放规则

- `resumeCaption(ResumeCard?) -> String`：剧集始终输出季集或特别篇原名，有进度才追加剩余时间；电影只输出剩余时间，无进度为空。首页 `HomeLogic.resumeLine`、详情 `DetailLogic.resumeLine` 可用。缺时长时不猜剩余时间。
- `remainingLabel(Duration) -> String`、`runtimeLabel(Duration?) -> String?`：剩余时间和片长的唯一写法，所有端都用它们，页面里不再自己拼「剩 N 分钟」「N 分钟」。
- `episodeCaption(EpisodeCard) -> String`：单集卡下面那行字，已看 → 剩余时间 → 片长。
- 首页货架的先后看 `logic/home/home_state.dart` 的 `orderedHomeShelves`：跟分区顺序走（用户手动排过的优先，否则按服务器给的顺序），页面里不写死。
- 章节名看 `logic/player/chapter_label.dart`，下一项和选集按钮看 `PlayerFlowState.hasNextItem`、`canSelectEpisodes`。
- `selectDetailNextUp(seasons, currentSeasonId, preferredEpisodeId, fallbackSeasonNumber) -> DetailNextUp`：从已加载的季和集里优先找服务端给出的目标，否则在当前季依次找有进度未看、未看、首集；返回季、要作为首张完整显示的集及季号。`DetailLogic.nextUpEpisode` 和 `nextUpSeasonNumber` 使用它；异步装载与用户当前选择保留原有行为。
- `nextEpisodeTarget(current, orderedEpisodes, serverNextUpKnown, serverNextUp) -> PlayTarget?`：电影、当前项不在队列、最后一集返回空；按已完整加载的播放顺序返回相邻剧集，允许跨季。明确传入已知服务端结果时优先该结果，包括服务端明确无结果。首页、详情提供 `nextEpisodeAfter`，播放器状态提供 `nextEpisodeTargetInQueue`。调用方负责取得完整、有序且同剧的列表，不能把部分季当成完整剧集队列。

## 与现有服务的区别

播放器的 `playback.nextEpisode` 来自 `queueService.peekNext`：队列优先按播放目标 `queueItemIds`，否则按服务端 `getEpisodes(series)` 的返回顺序构建；失败时只剩当前项。播放操作仍由现有队列执行，未替换播放会话。详情接口的 `NextUp` 按剧集与当前用户查询续看／未看目标，它不带“当前播放集”参数，不能直接证明是当前集的下一集，可能与播放器队列不同。本阶段没有可提供针对当前播放集的服务端下一集接口；若调用方拿到可信的服务端下一集结果，可通过 `serverNextUpKnown` 传入。暂未把详情的 NextUp 当成任意播放集的下一集，也未改写播放器队列；需要门面和播放会话后续配合才能真正统一服务端优先的实际切集。

- `hasResumeProgress(ResumeCard?) -> bool`：首页和详情的续看符号只在真实进度大于零时显示。
- `seasonWatchProgress(season, current:, loaded:)`：未打开的季使用服务端已看数，已加载的季优先用刷新后的数；全部看完返回 `allWatched`，当前未看完季返回 `progressLabel`（含 0 / 总集数）。
- 首页的 `ResumeCard.card` 保留剧集浏览身份（剧名与详情入口），`episode` 携带实际单集；共用续看文案优先读 `episode`。详情的 `resume.card` 直接是单集。
