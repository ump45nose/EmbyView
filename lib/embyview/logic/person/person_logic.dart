import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/services.dart';

enum PersonSort { year, score }

final class PersonGroup {
  PersonGroup({
    required this.id,
    required this.title,
    this.role,
    required List<PersonWork> works,
  }) : works = List.unmodifiable(works);
  final String id, title;
  final PersonWorkRole? role;
  final List<PersonWork> works;
}

const _unset = Object();

final class PersonState {
  const PersonState({
    this.person,
    this.loading = true,
    this.error,
    this.filter = 'all',
    this.sort = PersonSort.year,
    this.favorite = false,
    this.savingFavorite = false,
    this.actionError,
  });
  final PersonDetail? person;
  final bool loading;
  final Object? error;
  final String filter;
  final PersonSort sort;
  final bool favorite, savingFavorite;
  final String? actionError;
  List<PersonWork> _sorted(Iterable<PersonWork> input) {
    final result = input.toList()
      ..sort((a, b) {
        if (sort == PersonSort.score) {
          final score = (b.card.score ?? 0).compareTo(a.card.score ?? 0);
          if (score != 0) return score;
        }
        final year = (b.card.year ?? 0).compareTo(a.card.year ?? 0);
        return year != 0 ? year : a.card.title.compareTo(b.card.title);
      });
    return List.unmodifiable(result);
  }

  List<PersonWork> get works {
    final role = PersonWorkRole.values
        .where((r) => r.name == filter)
        .firstOrNull;
    return _sorted(
      (person?.works ?? const <PersonWork>[]).where(
        (w) =>
            filter == 'all' ||
            (filter == 'tv'
                ? w.card.kind == MediaKind.series
                : role != null && w.hasRole(role)),
      ),
    );
  }

  /// Whether the heart can be shown: false until the server has answered.
  bool get favoriteKnown => person?.favorite != null;

  List<PersonGroup> get groups {
    final all = person?.works ?? const <PersonWork>[];
    if (all.isEmpty) return const [];
    final roles = personWorkFilterKinds(all);
    if (roles.length > 1) {
      return List.unmodifiable([
        for (final role in roles)
          PersonGroup(
            id: 'role_${role.name}',
            title: personRoleFilterLabel(role),
            role: role,
            works: _sorted(all.where((w) => w.hasRole(role))),
          ),
      ]);
    }
    final movies = all.where((w) => w.card.kind != MediaKind.series),
        series = all.where((w) => w.card.kind == MediaKind.series);
    if (movies.isNotEmpty && series.isNotEmpty) {
      return List.unmodifiable([
        PersonGroup(id: 'kind_movie', title: '电影', works: _sorted(movies)),
        PersonGroup(id: 'kind_series', title: '剧集', works: _sorted(series)),
      ]);
    }
    final role = roles.firstOrNull;
    return List.unmodifiable([
      PersonGroup(
        id: 'all',
        title: role == null ? '片库作品' : '${personRoleFilterLabel(role)}作品',
        role: role,
        works: _sorted(all),
      ),
    ]);
  }

  PersonState copyWith({
    Object? person = _unset,
    bool? loading,
    Object? error = _unset,
    String? filter,
    PersonSort? sort,
    bool? favorite,
    bool? savingFavorite,
    Object? actionError = _unset,
  }) => PersonState(
    person: identical(person, _unset) ? this.person : person as PersonDetail?,
    loading: loading ?? this.loading,
    error: identical(error, _unset) ? this.error : error,
    filter: filter ?? this.filter,
    sort: sort ?? this.sort,
    favorite: favorite ?? this.favorite,
    savingFavorite: savingFavorite ?? this.savingFavorite,
    actionError: identical(actionError, _unset)
        ? this.actionError
        : actionError as String?,
  );
}

/// Accepts services, personId and optional name, roleHint and sourceItem.
/// [load] fetches the person; [setFilter] and [setSort] update [state].
/// [toggleFavorite] shows the new value at once and restores it on failure.
/// State fields: person, loading, error, filter, sort, works, groups,
/// favorite, savingFavorite and actionError.
/// [PersonState.works] is the Mac filtered list; [PersonState.groups] provides
/// TV role/type groups using the same selected sorting rule.
final class PersonLogic extends ChangeNotifier {
  PersonLogic({
    required EmbyViewServices services,
    required this.personId,
    this.name,
    this.roleHint,
    this.sourceItem,
  }) : _data = services.data;
  final String personId;
  final String? name, roleHint;
  final MediaCard? sourceItem;
  final EmbyViewData? _data;
  int _generation = 0;
  bool _disposed = false;
  Timer? _actionTimer;
  PersonState _state = const PersonState();
  PersonState get state => _state;
  void _emit(PersonState value) {
    if (!_disposed) {
      _state = value;
      notifyListeners();
    }
  }

  Future<void> load() async {
    if (_disposed) return;
    final token = ++_generation, data = _data;
    _actionTimer?.cancel();
    _emit(
      state.copyWith(
        person: null,
        loading: data != null,
        error: null,
        filter: 'all',
        sort: PersonSort.year,
        favorite: false,
        savingFavorite: false,
        actionError: null,
      ),
    );
    if (data == null) return;
    try {
      final p = await data.person(
        personId,
        name: name,
        roleHint: roleHint,
        sourceItem: sourceItem,
      );
      if (_disposed || token != _generation) return;
      final snapshot = PersonDetail(
        id: p.id,
        name: p.name,
        primaryRole: p.primaryRole,
        portrait: p.portrait,
        birthDateUtc: p.birthDateUtc,
        birthPlace: p.birthPlace,
        overview: p.overview,
        works: List.unmodifiable(p.works),
        favorite: p.favorite,
      );
      _emit(
        state.copyWith(
          person: snapshot,
          loading: false,
          favorite: p.favorite ?? false,
        ),
      );
    } catch (e) {
      if (!_disposed && token == _generation) {
        _emit(state.copyWith(loading: false, error: e));
      }
    }
  }

  void setFilter(String value) => _emit(state.copyWith(filter: value));
  void setSort(PersonSort value) => _emit(state.copyWith(sort: value));

  Future<void> toggleFavorite() async {
    final data = _data;
    if (_disposed ||
        data == null ||
        !state.favoriteKnown ||
        state.savingFavorite) {
      return;
    }
    final token = _generation;
    final next = !state.favorite;
    _actionTimer?.cancel();
    _emit(
      state.copyWith(favorite: next, savingFavorite: true, actionError: null),
    );
    try {
      await data.setFavorite(personId, next);
    } catch (e) {
      if (_disposed || token != _generation) return;
      final reason = e is EmbyViewFailure ? e.reason : '请稍后重试';
      _emit(
        state.copyWith(
          favorite: !next,
          savingFavorite: false,
          actionError: '${next ? '收藏' : '取消收藏'}失败：$reason',
        ),
      );
      _actionTimer = Timer(const Duration(seconds: 5), clearActionError);
      return;
    }
    if (_disposed || token != _generation) return;
    _emit(state.copyWith(savingFavorite: false));
  }

  void clearActionError() {
    _actionTimer?.cancel();
    if (state.actionError != null) _emit(state.copyWith(actionError: null));
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    _actionTimer?.cancel();
    super.dispose();
  }
}
