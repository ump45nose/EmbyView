#!/usr/bin/env python3
"""Builds the bundled English–Chinese dictionary asset from ECDICT.

ECDICT (https://github.com/skywind3000/ECDICT, MIT License) is trimmed to the
words a subtitle learner actually needs and written as a gzipped UTF-8 text
file read by `lib/embyview/learning/ecdict_dictionary.dart`.

Usage (the bundled asset was built from ECDICT commit 39cfb967):
    curl -L -o /tmp/ecdict.csv \
      https://raw.githubusercontent.com/skywind3000/ECDICT/39cfb9672c0906b63569e0453c2e6abfb9ab182a/ecdict.csv
    python3 tool/build_ecdict_asset.py /tmp/ecdict.csv [--out assets/dictionary/ecdict.txt.gz]

Kept headwords (single words only, lower-cased):
  * any exam tag (zk/gk/cet4/cet6/ky/toefl/ielts/gre), Collins stars or Oxford 3000;
  * or a frequency rank (frq, else bnc) within the top RANK_LIMIT.
Inflected forms resolve to their lemma through `R` lines built from `exchange`
(and from the `0:` lemma pointer of form entries), so a bare inflection entry
without its own tags/stars is stored only as a pointer. Translations drop
ECDICT's "[网络]" web-sense lines (unless that is all there is) and keep at most
MAX_LINES lines of MAX_LINE_CHARS characters.

Output lines (tab separated, `\\n` inside a translation is the two characters
backslash + n):
  E  word  phonetic  pos  translation  collins  oxford(0/1)  tags  rank  exchange
  R  form  lemma
"""

import argparse
import csv
import gzip
import os
import re
import sys

RANK_LIMIT = 60000
TAG_ORDER = ['gre', 'toefl', 'ielts', 'cet6', 'cet4', 'ky', 'gk', 'zk']
FORM_KEYS = ('p', 'd', 'i', '3', 'r', 't', 's')
WORD_RE = re.compile(r"^[a-z][a-z'\-]*$")
POS_RE = re.compile(r'^(n|v|vt|vi|a|adj|adv|ad|prep|conj|pron|int|interj|num|art|aux|abbr|pref|suf)\.\s*')
POS_DISPLAY = {'a': 'adj.', 'ad': 'adv.', 'int': 'interj.'}
MAX_LINES = 6
MAX_LINE_CHARS = 90


def clean(value):
    return (value or '').replace('\t', ' ').replace('\r', '').strip()


def parse_int(value):
    try:
        return int(value or 0)
    except ValueError:
        return 0


def rank_of(row):
    frq, bnc = parse_int(row['frq']), parse_int(row['bnc'])
    return frq if frq > 0 else (bnc if bnc > 0 else 0)


def exchange_map(raw):
    out = {}
    for part in (raw or '').split('/'):
        if ':' in part:
            key, value = part.split(':', 1)
            if key and value:
                out[key] = value.strip()
    return out


def trim_translation(raw):
    lines = [l.strip() for l in clean(raw).split('\\n') if l.strip()]
    core = [l for l in lines if not l.startswith('[网络]')]
    picked = (core or lines[:1])[:MAX_LINES]
    out = []
    for line in picked:
        line = re.sub(r'^a\.\s*', 'adj. ', line)
        line = re.sub(r'^ad\.\s*', 'adv. ', line)
        if len(line) > MAX_LINE_CHARS:
            cut = line[:MAX_LINE_CHARS]
            comma = max(cut.rfind(', '), cut.rfind('；'), cut.rfind('; '))
            line = (cut[:comma] if comma > MAX_LINE_CHARS // 2 else cut).rstrip(' ,;；') + '…'
        out.append(line)
    return '\\n'.join(out)


def pos_of(translation):
    seen = []
    for line in translation.split('\\n'):
        m = POS_RE.match(line)
        if not m:
            continue
        tag = m.group(1)
        tag = 'v' if tag in ('vt', 'vi') else tag
        label = POS_DISPLAY.get(tag, tag + '.')
        if label not in seen:
            seen.append(label)
    return ' '.join(seen[:3])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('csv')
    ap.add_argument('--out', default='assets/dictionary/ecdict.txt.gz')
    ap.add_argument('--rank-limit', type=int, default=RANK_LIMIT)
    args = ap.parse_args()

    rows = {}
    with open(args.csv, newline='', encoding='utf-8') as f:
        for row in csv.DictReader(f):
            word = clean(row['word'])
            key = word.lower()
            if not WORD_RE.match(key):
                continue
            prev = rows.get(key)
            # Prefer the lower-case spelling, then the more frequent entry.
            if prev is not None:
                prev_lower = prev['word'] == key
                cur_lower = word == key
                if prev_lower and not cur_lower:
                    continue
                if prev_lower == cur_lower and (rank_of(prev) or 10**9) <= (rank_of(row) or 10**9):
                    continue
            rows[key] = row

    def strong(row):
        tags = row['tag'].split()
        return bool(tags) or parse_int(row['collins']) > 0 or parse_int(row['oxford']) > 0

    kept = {}
    for key, row in rows.items():
        rank = rank_of(row)
        if strong(row) or (0 < rank <= args.rank_limit):
            kept[key] = row

    reverse = {}
    # Bare inflections ("perceived") point to their lemma instead of keeping a thin entry.
    for key, row in list(kept.items()):
        lemma = exchange_map(row['exchange']).get('0', '').lower()
        if lemma and lemma != key and lemma in kept and not strong(row):
            reverse[key] = lemma
            del kept[key]
    for key, row in rows.items():
        if key in kept or key in reverse:
            continue
        lemma = exchange_map(row['exchange']).get('0', '').lower()
        if lemma and lemma in kept:
            reverse[key] = lemma
    for key, row in kept.items():
        ex = exchange_map(row['exchange'])
        for fk in FORM_KEYS:
            for form in ex.get(fk, '').split(','):
                form = form.strip().lower()
                if form and form != key and form not in kept and form not in reverse and WORD_RE.match(form):
                    reverse[form] = key

    out_lines = ['#ECDICT\tv1']
    for key in sorted(kept):
        row = kept[key]
        translation = trim_translation(row['translation'])
        if not translation:
            continue
        tags = ' '.join(t for t in TAG_ORDER if t in row['tag'].split())
        ex = exchange_map(row['exchange'])
        exchange = '/'.join(f'{k}:{ex[k]}' for k in ('0', '1') + FORM_KEYS if k in ex)
        out_lines.append('\t'.join([
            'E', key, clean(row['phonetic']), pos_of(translation), translation,
            str(parse_int(row['collins'])), '1' if parse_int(row['oxford']) else '0',
            tags, str(rank_of(row)), exchange,
        ]))
    for form in sorted(reverse):
        out_lines.append('\t'.join(['R', form, reverse[form]]))

    os.makedirs(os.path.dirname(args.out) or '.', exist_ok=True)
    data = ('\n'.join(out_lines) + '\n').encode('utf-8')
    with gzip.GzipFile(args.out, 'wb', compresslevel=9, mtime=0) as gz:
        gz.write(data)
    print(f'entries={len(kept)} forms={len(reverse)} raw={len(data)/1e6:.2f}MB '
          f'gz={os.path.getsize(args.out)/1e6:.2f}MB -> {args.out}', file=sys.stderr)


if __name__ == '__main__':
    main()
