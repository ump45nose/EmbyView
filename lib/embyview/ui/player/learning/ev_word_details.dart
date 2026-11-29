import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_learning_controller.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

/// Word explanation shared by the floating lookup card and the panel drawer:
/// the local dictionary result at once, then the AI supplement below it.
class EvWordLookupContent extends StatelessWidget {
  const EvWordLookupContent({
    super.key,
    required this.controller,
    required this.pal,
    required this.errorColor,
  });

  final EvLearningController controller;
  final EvPanelPalette pal;
  final Color errorColor;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final sub = t.bodyStyle(s.font(0.8125), color: pal.subInk, height: 1.4);
    if (controller.lookupLoading) {
      return Text('正在查词…', style: sub);
    }
    if (controller.lookupError case final error?) {
      return Text(
        error,
        style: t.bodyStyle(s.font(0.8125), color: errorColor),
      );
    }
    final res = controller.wordResult;
    if (res == null) return const SizedBox.shrink();
    final gap = SizedBox(height: s.rem(0.4));
    final main = t.bodyStyle(
      s.font(0.875),
      fontWeight: FontWeight.w500,
      color: pal.ink,
      height: 1.45,
    );

    if (!res.isFastLocal) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (res.contextMeaning.isNotEmpty)
            Text(
              res.contextMeaning,
              style: main.copyWith(fontWeight: FontWeight.w600),
            ),
          if (res.commonMeaning.isNotEmpty &&
              res.commonMeaning != res.contextMeaning)
            Padding(
              padding: EdgeInsets.only(top: s.rem(0.25)),
              child: Text('常见释义：${res.commonMeaning}', style: sub),
            ),
          EvWordAiDetails(result: res, pal: pal, showContext: false),
        ],
      );
    }

    final dictionary = [res.contextMeaning, res.commonMeaning]
        .where((m) => m.trim().isNotEmpty)
        .join('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dictionary.isNotEmpty)
          Text(
            dictionary,
            key: const Key('ev_word_dictionary_meaning'),
            style: main,
          ),
        EvWordFacts(
          tags: res.examTags,
          focus: controller.focusTags,
          collins: res.collins,
          oxford3000: res.oxford3000,
          frequencyRank: res.frequencyRank,
          pal: pal,
        ),
        if (res.forms.isNotEmpty) ...[
          gap,
          EvWordForms(forms: res.forms, pal: pal),
        ],
        if (controller.aiSupplementLoading)
          Padding(
            padding: EdgeInsets.only(top: s.rem(0.5)),
            child: Text(
              'AI 补充中…',
              key: const Key('ev_word_ai_loading'),
              style: sub,
            ),
          )
        else if (controller.aiSupplementNote case final note?)
          Padding(
            padding: EdgeInsets.only(top: s.rem(0.5)),
            child: Text(note, key: const Key('ev_word_ai_note'), style: sub),
          )
        else if (controller.aiSupplement case final ai?)
          EvWordAiDetails(result: ai, pal: pal, showContext: true),
      ],
    );
  }
}

/// Exam tags (only those in [focus], in fixed order), Collins stars, Oxford
/// 3000 and the frequency band. Renders nothing when there are no facts.
class EvWordFacts extends StatelessWidget {
  const EvWordFacts({
    super.key,
    required this.tags,
    required this.focus,
    required this.collins,
    required this.oxford3000,
    required this.frequencyRank,
    required this.pal,
  });

  final List<ExamTag> tags;
  final Set<ExamTag> focus;
  final int collins;
  final bool oxford3000;
  final int? frequencyRank;
  final EvPanelPalette pal;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final visible = visibleExamTags(tags, focus);
    final band = frequencyBandLabel(frequencyRank);
    if (visible.isEmpty && collins <= 0 && !oxford3000 && band == null) {
      return const SizedBox.shrink();
    }
    final style = t.bodyStyle(
      s.font(0.8125),
      fontWeight: FontWeight.w600,
      color: pal.badgeFg,
    );
    Widget chip(Key key, List<Widget> children) => Container(
      key: key,
      padding: EdgeInsets.symmetric(
        horizontal: s.rem(0.45),
        vertical: s.rem(0.12),
      ),
      decoration: BoxDecoration(
        color: pal.badgeBg,
        borderRadius: BorderRadius.circular(s.rem(0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: s.rem(0.3),
        children: children,
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: s.rem(0.45)),
      child: Wrap(
        key: const Key('ev_word_facts'),
        spacing: s.rem(0.3),
        runSpacing: s.rem(0.3),
        children: [
          for (final tag in visible)
            chip(Key('ev_word_tag_${tag.name}'), [Text(tag.label, style: style)]),
          if (collins > 0)
            chip(const Key('ev_word_collins'), [
              Text('柯林斯 ${'★' * collins.clamp(1, 5)}', style: style),
            ]),
          if (oxford3000)
            chip(const Key('ev_word_oxford'), [Text('牛津 3000', style: style)]),
          if (band != null)
            chip(const Key('ev_word_frequency'), [
              Text(band, style: style),
              Text(
                '第 $frequencyRank 位',
                style: t.bodyStyle(s.font(0.8125), color: pal.subInk),
              ),
            ]),
        ],
      ),
    );
  }
}

/// One line of inflected forms: 过去式 perceived · 现在分词 perceiving …
class EvWordForms extends StatelessWidget {
  const EvWordForms({super.key, required this.forms, required this.pal});

  final List<WordForm> forms;
  final EvPanelPalette pal;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    return Text(
      '词形  ${forms.map((f) => '${f.label} ${f.form}').join(' · ')}',
      key: const Key('ev_word_forms'),
      style: t.bodyStyle(s.font(0.8125), color: pal.subInk, height: 1.4),
    );
  }
}

/// AI explanation: in-context meaning, collocations, synonyms/antonyms and
/// examples. Each block appears only when the AI returned it.
class EvWordAiDetails extends StatelessWidget {
  const EvWordAiDetails({
    super.key,
    required this.result,
    required this.pal,
    required this.showContext,
  });

  final WordLookupResult result;
  final EvPanelPalette pal;
  final bool showContext;

  @override
  Widget build(BuildContext context) {
    return EvWordAiBlocks(
      key: const Key('ev_word_ai_details'),
      contextMeaning: showContext ? result.contextMeaning : '',
      collocations: result.collocations,
      synonyms: result.synonyms,
      antonyms: result.antonyms,
      examples: result.examples,
      notes: result.notes,
      pal: pal,
    );
  }
}

/// Shared layout for AI explanation blocks, also used by notebook cards.
class EvWordAiBlocks extends StatelessWidget {
  const EvWordAiBlocks({
    super.key,
    required this.contextMeaning,
    required this.collocations,
    required this.synonyms,
    required this.antonyms,
    required this.examples,
    this.notes = '',
    required this.pal,
  });

  final String contextMeaning;
  final List<String> collocations;
  final List<String> synonyms;
  final List<String> antonyms;
  final List<WordExample> examples;
  final String notes;
  final EvPanelPalette pal;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final ink = t.bodyStyle(s.font(0.8125), color: pal.ink, height: 1.4);
    final sub = t.bodyStyle(s.font(0.8125), color: pal.subInk, height: 1.4);
    final label = t.bodyStyle(
      s.font(0.8125),
      fontWeight: FontWeight.w600,
      color: pal.subInk,
      height: 1.4,
    );
    Widget line(String title, String body) => Padding(
      padding: EdgeInsets.only(top: s.rem(0.3)),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$title  ', style: label),
            TextSpan(text: body, style: ink),
          ],
        ),
      ),
    );
    final relations = [
      if (synonyms.isNotEmpty) '近义 ${synonyms.join(', ')}',
      if (antonyms.isNotEmpty) '反义 ${antonyms.join(', ')}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (contextMeaning.isNotEmpty) line('本句', contextMeaning),
        if (collocations.isNotEmpty) line('搭配', collocations.join(' · ')),
        if (relations.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: s.rem(0.3)),
            child: Text(relations.join('    '), style: ink),
          ),
        for (final ex in examples)
          Padding(
            padding: EdgeInsets.only(top: s.rem(0.35)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ex.en, style: ink.copyWith(fontStyle: FontStyle.italic)),
                if (ex.zh.isNotEmpty) Text(ex.zh, style: sub),
              ],
            ),
          ),
        if (notes.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: s.rem(0.3)),
            child: Text(notes, style: sub),
          ),
      ],
    );
  }
}
