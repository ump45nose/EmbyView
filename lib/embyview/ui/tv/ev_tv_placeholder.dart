import 'dart:async';

import 'package:flutter/material.dart';

import '../../embyview.dart' hide ConnectionState;

/// Stage-one verification surface, not the TV browsing design.
class EvTvPlaceholder extends StatefulWidget {
  const EvTvPlaceholder({super.key, required this.services});
  final EmbyViewServices services;
  @override
  State<EvTvPlaceholder> createState() => _EvTvPlaceholderState();
}

class _EvTvPlaceholderState extends State<EvTvPlaceholder> {
  late Future<HomeData> _home;
  void _refresh() {
    _home = widget.services.data!.home(seriesSort: ShelfSort.added);
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant EvTvPlaceholder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.services.data, widget.services.data)) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('EmbyView TV · 服务验证'),
        actions: [
          TextButton(
            onPressed: () => setState(_refresh),
            child: const Text('刷新'),
          ),
          TextButton(
            onPressed: () => unawaited(widget.services.accounts.signOut()),
            child: const Text('退出账号'),
          ),
        ],
      ),
      body: FutureBuilder<HomeData>(
        future: _home,
        builder: (context, result) {
          if (result.hasError)
            return const Center(child: Text('无法加载片库，请刷新重试。'));
          if (result.connectionState != ConnectionState.done ||
              !result.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final home = result.data!;
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text('分区'),
              for (final zone in home.zones)
                ListTile(
                  title: Text(zone.name),
                  subtitle: Text('${zone.total} ${zone.unit}'),
                ),
              const Text('继续观看'),
              for (final item in home.continueWatching)
                ListTile(
                  key: ValueKey(item.card.id),
                  autofocus: identical(item, home.continueWatching.first),
                  title: Text(item.card.title),
                  subtitle: Text('${item.position.inMinutes} 分钟'),
                  onTap: () async {
                    final open = widget.services.openPlayer;
                    if (open == null) return;
                    await open(context, item.target, art: item.card.art);
                    if (mounted) {
                      if (widget.services.data
                          case final BrowseCacheInvalidator invalidator) {
                        invalidator.invalidateBrowseCache();
                      }
                      setState(_refresh);
                    }
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}
