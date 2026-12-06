import '../../contracts/media.dart';
import '../../contracts/subtitles.dart';
import '../../contracts/playback.dart';

// Ported from the existing Mac track-language helper and its ISO tables.
// Keep the rules identical until the UI migration can delete the old helper.

const Map<String, String> _iso6391To6392 = {
  'aa': 'aar',
  'ab': 'abk',
  'af': 'afr',
  'ak': 'aka',
  'am': 'amh',
  'an': 'arg',
  'ar': 'ara',
  'as': 'asm',
  'av': 'ava',
  'ae': 'ave',
  'ay': 'aym',
  'az': 'aze',
  'ba': 'bak',
  'bm': 'bam',
  'be': 'bel',
  'bn': 'ben',
  'bh': 'bih',
  'bi': 'bis',
  'bo': 'bod',
  'bs': 'bos',
  'br': 'bre',
  'bg': 'bul',
  'ca': 'cat',
  'cs': 'ces',
  'ch': 'cha',
  'ce': 'che',
  'cu': 'chu',
  'cv': 'chv',
  'kw': 'cor',
  'co': 'cos',
  'cr': 'cre',
  'cy': 'cym',
  'da': 'dan',
  'de': 'deu',
  'dv': 'div',
  'dz': 'dzo',
  'el': 'ell',
  'en': 'eng',
  'eo': 'epo',
  'et': 'est',
  'eu': 'eus',
  'ee': 'ewe',
  'fo': 'fao',
  'fa': 'fas',
  'fj': 'fij',
  'fi': 'fin',
  'fr': 'fra',
  'fy': 'fry',
  'ff': 'ful',
  'gd': 'gla',
  'ga': 'gle',
  'gl': 'glg',
  'gv': 'glv',
  'gn': 'grn',
  'gu': 'guj',
  'ht': 'hat',
  'ha': 'hau',
  'he': 'heb',
  'hz': 'her',
  'hi': 'hin',
  'ho': 'hmo',
  'hr': 'hrv',
  'hu': 'hun',
  'hy': 'hye',
  'ig': 'ibo',
  'is': 'isl',
  'io': 'ido',
  'ii': 'iii',
  'iu': 'iku',
  'ie': 'ile',
  'ia': 'ina',
  'id': 'ind',
  'ik': 'ipk',
  'it': 'ita',
  'jv': 'jav',
  'ja': 'jpn',
  'kl': 'kal',
  'kn': 'kan',
  'ks': 'kas',
  'ka': 'kat',
  'kr': 'kau',
  'kk': 'kaz',
  'km': 'khm',
  'ki': 'kik',
  'rw': 'kin',
  'ky': 'kir',
  'kv': 'kom',
  'kg': 'kon',
  'ko': 'kor',
  'kj': 'kua',
  'ku': 'kur',
  'lo': 'lao',
  'la': 'lat',
  'lv': 'lav',
  'li': 'lim',
  'ln': 'lin',
  'lt': 'lit',
  'lb': 'ltz',
  'lu': 'lub',
  'lg': 'lug',
  'mh': 'mah',
  'ml': 'mal',
  'mr': 'mar',
  'mk': 'mkd',
  'mg': 'mlg',
  'mt': 'mlt',
  'mn': 'mon',
  'mi': 'mri',
  'ms': 'msa',
  'my': 'mya',
  'na': 'nau',
  'nv': 'nav',
  'nr': 'nbl',
  'nd': 'nde',
  'ng': 'ndo',
  'ne': 'nep',
  'nl': 'nld',
  'nn': 'nno',
  'nb': 'nob',
  'no': 'nor',
  'ny': 'nya',
  'oc': 'oci',
  'oj': 'oji',
  'or': 'ori',
  'om': 'orm',
  'os': 'oss',
  'pa': 'pan',
  'pi': 'pli',
  'pl': 'pol',
  'pt': 'por',
  'ps': 'pus',
  'qu': 'que',
  'rm': 'roh',
  'ro': 'ron',
  'rn': 'run',
  'ru': 'rus',
  'sg': 'sag',
  'sa': 'san',
  'sr': 'srp',
  'si': 'sin',
  'sk': 'slk',
  'sl': 'slv',
  'se': 'sme',
  'sm': 'smo',
  'sn': 'sna',
  'sd': 'snd',
  'so': 'som',
  'st': 'sot',
  'es': 'spa',
  'sq': 'sqi',
  'sc': 'srd',
  'ss': 'ssw',
  'su': 'sun',
  'sw': 'swa',
  'sv': 'swe',
  'ty': 'tah',
  'ta': 'tam',
  'tt': 'tat',
  'te': 'tel',
  'tg': 'tgk',
  'tl': 'tgl',
  'th': 'tha',
  'ti': 'tir',
  'to': 'ton',
  'tn': 'tsn',
  'ts': 'tso',
  'tk': 'tuk',
  'tr': 'tur',
  'tw': 'twi',
  'ug': 'uig',
  'uk': 'ukr',
  'ur': 'urd',
  'uz': 'uzb',
  've': 'ven',
  'vi': 'vie',
  'vo': 'vol',
  'wa': 'wln',
  'wo': 'wol',
  'xh': 'xho',
  'yi': 'yid',
  'yo': 'yor',
  'za': 'zha',
  'zh': 'zho',
  'zu': 'zul',
};

const Map<String, String> _iso6392Languages = {
  'ara': 'Arabic',
  'dan': 'Danish',
  'deu': 'German',
  'eng': 'English',
  'fin': 'Finnish',
  'fra': 'French',
  'hin': 'Hindi',
  'ita': 'Italian',
  'jpn': 'Japanese',
  'kor': 'Korean',
  'nld': 'Dutch',
  'nor': 'Norwegian',
  'pol': 'Polish',
  'por': 'Portuguese',
  'rus': 'Russian',
  'spa': 'Spanish',
  'swe': 'Swedish',
  'tha': 'Thai',
  'tur': 'Turkish',
  'zho': 'Chinese',

  'afr': 'Afrikaans',
  'aka': 'Akan',
  'amh': 'Amharic',
  'asm': 'Assamese',
  'aze': 'Azerbaijani',
  'bak': 'Bashkir',
  'bel': 'Belarusian',
  'bem': 'Bemba',
  'ben': 'Bengali',
  'bod': 'Tibetan',
  'bos': 'Bosnian',
  'bre': 'Breton',
  'bul': 'Bulgarian',
  'cat': 'Catalan',
  'ces': 'Czech',
  'cha': 'Chamorro',
  'che': 'Chechen',
  'chv': 'Chuvash',
  'cos': 'Corsican',
  'cre': 'Cree',
  'crh': 'Crimean Tatar',
  'cym': 'Welsh',
  'div': 'Divehi',
  'dzo': 'Dzongkha',
  'ell': 'Greek',
  'est': 'Estonian',
  'eus': 'Basque',
  'ewe': 'Ewe',
  'fao': 'Faroese',
  'fas': 'Persian',
  'fij': 'Fijian',
  'fil': 'Filipino',
  'frc': 'French (Canada)',
  'ful': 'Fulah',
  'gla': 'Scottish Gaelic',
  'gle': 'Irish',
  'glg': 'Galician',
  'grn': 'Guarani',
  'guj': 'Gujarati',
  'hat': 'Haitian Creole',
  'hau': 'Hausa',
  'haw': 'Hawaiian',
  'heb': 'Hebrew',
  'hil': 'Hiligaynon',
  'hmn': 'Hmong',
  'hrv': 'Croatian',
  'hun': 'Hungarian',
  'hye': 'Armenian',
  'ibo': 'Igbo',
  'iii': 'Sichuan Yi',
  'iku': 'Inuktitut',
  'ind': 'Indonesian',
  'isl': 'Icelandic',
  'jav': 'Javanese',
  'kal': 'Kalaallisut',
  'kan': 'Kannada',
  'kas': 'Kashmiri',
  'kat': 'Georgian',
  'kau': 'Kanuri',
  'kaz': 'Kazakh',
  'khm': 'Khmer',
  'kik': 'Kikuyu',
  'kin': 'Kinyarwanda',
  'kir': 'Kyrgyz',
  'kok': 'Konkani',
  'kom': 'Komi',
  'kon': 'Kongo',
  'kua': 'Kuanyama',
  'kur': 'Kurdish',
  'lao': 'Lao',
  'lat': 'Latin',
  'lav': 'Latvian',
  'lim': 'Limburgish',
  'lin': 'Lingala',
  'lit': 'Lithuanian',
  'ltz': 'Luxembourgish',
  'lug': 'Ganda',
  'luo': 'Luo',
  'mal': 'Malayalam',
  'mar': 'Marathi',
  'mkd': 'Macedonian',
  'mlg': 'Malagasy',
  'mlt': 'Maltese',
  'mon': 'Mongolian',
  'mri': 'Maori',
  'msa': 'Malay',
  'mya': 'Burmese',
  'nav': 'Navajo',
  'nbl': 'South Ndebele',
  'nde': 'North Ndebele',
  'ndo': 'Ndonga',
  'nds': 'Low German',
  'nep': 'Nepali',
  'new': 'Newari',
  'nno': 'Norwegian Nynorsk',
  'nob': 'Norwegian Bokmål',
  'nya': 'Chichewa',
  'oci': 'Occitan',
  'oji': 'Ojibwa',
  'ori': 'Oriya',
  'orm': 'Oromo',
  'oss': 'Ossetian',
  'pan': 'Punjabi',
  'pus': 'Pashto',
  'que': 'Quechua',
  'roh': 'Romansh',
  'ron': 'Romanian',
  'run': 'Rundi',
  'san': 'Sanskrit',
  'sin': 'Sinhala',
  'slk': 'Slovak',
  'slv': 'Slovenian',
  'sme': 'Northern Sami',
  'sna': 'Shona',
  'snd': 'Sindhi',
  'som': 'Somali',
  'sot': 'Southern Sotho',
  'sqi': 'Albanian',
  'srd': 'Sardinian',
  'srp': 'Serbian',
  'ssw': 'Swati',
  'sun': 'Sundanese',
  'swa': 'Swahili',
  'syr': 'Syriac',
  'tam': 'Tamil',
  'tat': 'Tatar',
  'tel': 'Telugu',
  'tgk': 'Tajik',
  'tgl': 'Tagalog',
  'tir': 'Tigrinya',
  'tsn': 'Tswana',
  'tso': 'Tsonga',
  'tuk': 'Turkmen',
  'uig': 'Uyghur',
  'ukr': 'Ukrainian',
  'urd': 'Urdu',
  'uzb': 'Uzbek',
  'vie': 'Vietnamese',
  'wol': 'Wolof',
  'xho': 'Xhosa',
  'yid': 'Yiddish',
  'yor': 'Yoruba',
  'zha': 'Zhuang',
  'zul': 'Zulu',
};

const _bibliographicCodes = {
  'alb': 'sqi',
  'arm': 'hye',
  'baq': 'eus',
  'bur': 'mya',
  'chi': 'zho',
  'zhi': 'zho', // Emby uses this nonstandard alias for Chinese.
  'cze': 'ces',
  'dut': 'nld',
  'fre': 'fra',
  'geo': 'kat',
  'ger': 'deu',
  'gre': 'ell',
  'ice': 'isl',
  'mac': 'mkd',
  'mao': 'mri',
  'may': 'msa',
  'per': 'fas',
  'rum': 'ron',
  'slo': 'slk',
  'tib': 'bod',
  'wel': 'cym',
};

String _toIso3Language(String language) => language.length == 3
    ? _bibliographicCodes[language] ?? language
    : _iso6391To6392[language] ?? language;

// Chinese CLDR names for the language codes in Emby’s language picker.
const _names = {
  'aa': '阿法尔语',
  'ab': '阿布哈西亚语',
  'ae': '阿维斯塔语',
  'af': '南非荷兰语',
  'ak': '阿肯语',
  'am': '阿姆哈拉语',
  'an': '阿拉贡语',
  'ar': '阿拉伯语',
  'as': '阿萨姆语',
  'av': '阿瓦尔语',
  'ay': '艾马拉语',
  'az': '阿塞拜疆语',
  'ba': '巴什基尔语',
  'be': '白俄罗斯语',
  'bem': '本巴语',
  'bg': '保加利亚语',
  'bh': '博杰普尔语',
  'bi': '比斯拉马语',
  'bm': '班巴拉语',
  'bn': '孟加拉语',
  'bo': '藏语',
  'br': '布列塔尼语',
  'bs': '波斯尼亚语',
  'ca': '加泰罗尼亚语',
  'ce': '车臣语',
  'ch': '查莫罗语',
  'co': '科西嘉语',
  'cr': '克里语',
  'crh': '克里米亚鞑靼语',
  'cs': '捷克语',
  'cu': '教会斯拉夫语',
  'cv': '楚瓦什语',
  'cy': '威尔士语',
  'da': '丹麦语',
  'de': '德语',
  'dv': '迪维希语',
  'dz': '宗卡语',
  'ee': '埃维语',
  'el': '希腊语',
  'en': 'English',
  'eo': '世界语',
  'es': '西班牙语',
  'et': '爱沙尼亚语',
  'eu': '巴斯克语',
  'fa': '波斯语',
  'ff': '富拉语',
  'fi': '芬兰语',
  'fil': '菲律宾语',
  'fj': '斐济语',
  'fo': '法罗语',
  'fr': '法语',
  'frc': '卡真法语',
  'fy': '西弗里西亚语',
  'ga': '爱尔兰语',
  'gd': '苏格兰盖尔语',
  'gl': '加利西亚语',
  'gn': '瓜拉尼语',
  'gu': '古吉拉特语',
  'gv': '马恩语',
  'ha': '豪萨语',
  'haw': '夏威夷语',
  'he': '希伯来语',
  'hi': '印地语',
  'hil': '希利盖农语',
  'hmn': '苗语',
  'ho': '希里莫图语',
  'hr': '克罗地亚语',
  'ht': '海地克里奥尔语',
  'hu': '匈牙利语',
  'hy': '亚美尼亚语',
  'hz': '赫雷罗语',
  'ia': '国际语',
  'id': '印度尼西亚语',
  'ie': '国际文字（E）',
  'ig': '伊博语',
  'ii': '凉山彝语',
  'ik': '伊努皮克语',
  'io': '伊多语',
  'is': '冰岛语',
  'it': '意大利语',
  'iu': '因纽特语',
  'ja': '日语',
  'jv': '爪哇语',
  'ka': '格鲁吉亚语',
  'kg': '刚果语',
  'ki': '吉库尤语',
  'kj': '宽亚玛语',
  'kk': '哈萨克语',
  'kl': '格陵兰语',
  'km': '高棉语',
  'kn': '卡纳达语',
  'ko': '韩语',
  'kok': '孔卡尼语',
  'kr': '卡努里语',
  'ks': '克什米尔语',
  'ku': '库尔德语',
  'kv': '科米语',
  'kw': '康沃尔语',
  'ky': '吉尔吉斯语',
  'la': '拉丁语',
  'lb': '卢森堡语',
  'lg': '卢干达语',
  'li': '林堡语',
  'ln': '林加拉语',
  'lo': '老挝语',
  'lt': '立陶宛语',
  'lu': '鲁巴加丹加语',
  'luo': '卢奥语',
  'lv': '拉脱维亚语',
  'mg': '马拉加斯语',
  'mh': '马绍尔语',
  'mi': '毛利语',
  'mk': '马其顿语',
  'ml': '马拉雅拉姆语',
  'mn': '蒙古语',
  'mr': '马拉地语',
  'ms': '马来语',
  'mt': '马耳他语',
  'my': '缅甸语',
  'na': '瑙鲁语',
  'nb': '书面挪威语',
  'nd': '北恩德贝勒语',
  'nds': '低地德语',
  'ne': '尼泊尔语',
  'new': '尼瓦尔语',
  'ng': '恩东加语',
  'nl': '荷兰语',
  'nn': '挪威尼诺斯克语',
  'no': '挪威语',
  'nr': '南恩德贝勒语',
  'nv': '纳瓦霍语',
  'ny': '齐切瓦语',
  'oc': '奥克语',
  'oj': '奥吉布瓦语',
  'om': '奥罗莫语',
  'or': '奥里亚语',
  'os': '奥塞梯语',
  'pa': '旁遮普语',
  'pi': '巴利语',
  'pl': '波兰语',
  'ps': '普什图语',
  'pt': '葡萄牙语',
  'qu': '克丘亚语',
  'rm': '罗曼什语',
  'rn': '隆迪语',
  'ro': '罗马尼亚语',
  'ru': '俄语',
  'rw': '卢旺达语',
  'sa': '梵语',
  'sc': '萨丁语',
  'sd': '信德语',
  'se': '北方萨米语',
  'sg': '桑戈语',
  'si': '僧伽罗语',
  'sk': '斯洛伐克语',
  'sl': '斯洛文尼亚语',
  'sm': '萨摩亚语',
  'sn': '绍纳语',
  'so': '索马里语',
  'sq': '阿尔巴尼亚语',
  'sr': '塞尔维亚语',
  'ss': '斯瓦蒂语',
  'st': '南索托语',
  'su': '巽他语',
  'sv': '瑞典语',
  'sw': '斯瓦希里语',
  'syr': '叙利亚语',
  'ta': '泰米尔语',
  'te': '泰卢固语',
  'tg': '塔吉克语',
  'th': '泰语',
  'ti': '提格利尼亚语',
  'tk': '土库曼语',
  'tl': '菲律宾语',
  'tn': '茨瓦纳语',
  'to': '汤加语',
  'tr': '土耳其语',
  'ts': '聪加语',
  'tt': '鞑靼语',
  'tw': '阿肯语',
  'ty': '塔希提语',
  'ug': '维吾尔语',
  'uk': '乌克兰语',
  'ur': '乌尔都语',
  'uz': '乌兹别克语',
  've': '文达语',
  'vi': '越南语',
  'vo': '沃拉普克语',
  'wa': '瓦隆语',
  'wo': '沃洛夫语',
  'xh': '科萨语',
  'yi': '意第绪语',
  'yo': '约鲁巴语',
  'za': '壮语',
  'zh': '中文',
  'zu': '祖鲁语',
};

final _iso2 = {
  for (final entry in _iso6391To6392.entries) entry.value: entry.key,
};
final _codes = {
  ..._iso2,
  for (final code in _names.keys) code: code,
  for (final entry in _names.entries) entry.value.toLowerCase(): entry.key,
  for (final entry in _iso6392Languages.entries)
    entry.value.toLowerCase(): _iso2[entry.key] ?? entry.key,
  '英语': 'en',
  '英文': 'en',
  '日文': 'ja',
  '国语': 'zh',
  '繁体中文': 'zh',
  '简体中文': 'zh',
  '繁體中文': 'zh',
  '簡體中文': 'zh',
  'chs': 'zh',
  'cht': 'zh',
  'cmn': 'zh',
  'yue': 'yue',
  '粤语': 'yue',
};
final _languageSeparator = RegExp(r'[\s_·(\[-]+');
final _traditional = RegExp(r'\b(?:hant|cht|tw|hk|traditional)\b|繁[体體]');
final _simplified = RegExp(r'\b(?:hans|chs|cn|sg|simplified)\b|[简簡][体體]');

String? _languageCode(String? input) {
  final text = input?.trim().toLowerCase() ?? '';
  if (text.isEmpty || text == 'und') return null;
  final primary = text.split(_languageSeparator).first;
  return _codes[text] ?? _codes[primary] ?? _codes[_toIso3Language(primary)];
}

String? _chineseScript(String value) {
  final hint = value.toLowerCase().replaceAll('_', '-');
  if (_traditional.hasMatch(hint)) return '繁体中文';
  if (_simplified.hasMatch(hint)) return '简体中文';
  return null;
}

/// The stream language identifies the track. Its title may distinguish
/// Chinese scripts when both streams share the same ISO language.
({String? code, String title, String badge}) trackLanguage(
  String? language,
  String name,
) {
  final code = _languageCode(language) ?? _languageCode(name);
  if (code == 'zh') {
    return (
      code: code,
      title: _chineseScript(language ?? '') ?? _chineseScript(name) ?? '中文',
      badge: '中',
    );
  }
  if (code == 'yue') return (code: code, title: '粤语', badge: '粤');
  if (code != null) {
    return (
      code: code,
      title: _names[code] ?? code.toUpperCase(),
      badge: code == 'ja' ? '日' : code.toUpperCase(),
    );
  }
  final fallback = name.split(' (').first.trim();
  final generic = const {
    '',
    'subtitle',
    'und',
    'unknown',
    'undefined',
    'undetermined',
  }.contains(fallback.toLowerCase());
  return (code: null, title: generic ? '未标明语言' : fallback, badge: '—');
}

/// Disambiguated display label for a subtitle or audio track.
class TrackTitle {
  const TrackTitle({required this.baseTitle, this.ordinal, this.extra});

  final String baseTitle;
  final int? ordinal;
  final String? extra;

  String get semanticLabel => [
    baseTitle,
    if (ordinal != null) '$ordinal',
    if (extra != null && extra!.isNotEmpty) extra!,
  ].join(' ');
}

const _kIgnoredTrackTokens = <String>{
  'srt',
  'subrip',
  'ass',
  'ssa',
  'pgs',
  'pgssub',
  'sup',
  'vobsub',
  'dvdsub',
  'tx3g',
  'mov_text',
  'webvtt',
  'vtt',
  'dvb_subtitle',
  'dvbsub',
  'aac',
  'ac3',
  'ac-3',
  'eac3',
  'e-ac-3',
  'dts',
  'dts-hd',
  'truehd',
  'flac',
  'mp3',
  'opus',
  'pcm',
  'vorbis',
  'alac',
  'atmos',
  '5.1',
  '7.1',
  '2.0',
  '1.0',
  'stereo',
  'mono',
  'surround',
  'default',
  '默认',
  'subtitle',
  'subtitles',
  'sub',
  'audio',
  'track',
  'und',
  'unknown',
  'undefined',
  'undetermined',
  'embedded',
  'external',
  '内嵌',
  '外挂',
};

final _kSegmentSplit = RegExp(r'[()\[\]（）·,/|]+|\s+[-–—]\s+');
final _kLeadingSep = RegExp(r'^[\s\-–—·:/]+');

String _stripLeadingLanguageToken(String segment, Set<String> langTokens) {
  final trimmed = segment.trim();
  if (trimmed.isEmpty) return '';
  final lower = trimmed.toLowerCase();
  for (final tok in langTokens) {
    if (tok.isEmpty) continue;
    if (lower == tok) return '';
    if (lower.startsWith(tok)) {
      final nextIdx = tok.length;
      if (nextIdx < trimmed.length) {
        final nextChar = trimmed[nextIdx];
        if (RegExp(r'[\s\-–—·:/(\[]').hasMatch(nextChar)) {
          return trimmed
              .substring(nextIdx)
              .replaceFirst(_kLeadingSep, '')
              .trim();
        }
      }
    }
  }
  return trimmed;
}

/// Extracts the meaningful part of [track.name] beyond its language name,
/// format, layout, and generic tags (e.g. `SDH`, `简体`, `繁體`, `Commentary`).
String? _trackExtraDescriptor(
  PlaybackTrack track, {
  required String baseTitle,
}) {
  final raw = track.name.trim();
  if (raw.isEmpty) return null;

  final baseLower = baseTitle.trim().toLowerCase();
  final lang = trackLanguage(track.language, raw);
  final langTokens = <String>{
    if (baseLower.isNotEmpty) baseLower,
    if (lang.code != null) lang.code!,
    if (lang.title.isNotEmpty) lang.title.toLowerCase(),
    if (track.language != null && track.language!.trim().isNotEmpty)
      track.language!.trim().toLowerCase(),
    if (lang.code != null)
      for (final e in _codes.entries)
        if (e.value == lang.code) e.key,
  };
  // Sort longest first so multi-word names like `简体中文` strip before `中文`.
  final sortedLangTokens = langTokens.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final langSet = sortedLangTokens.toSet();

  final formatLower = track.format?.trim().toLowerCase() ?? '';
  final layoutLower = track.layout?.trim().toLowerCase() ?? '';
  final qualifierLowers = {
    for (final q in track.qualifiers) q.trim().toLowerCase(),
  };

  final kept = <String>[];
  final seen = <String>{};
  for (final rawSeg in raw.split(_kSegmentSplit)) {
    final cleaned = _stripLeadingLanguageToken(rawSeg, langSet);
    if (cleaned.isEmpty) continue;
    final lower = cleaned.toLowerCase();
    if (langSet.contains(lower)) continue;
    if (_kIgnoredTrackTokens.contains(lower)) continue;
    if (formatLower.isNotEmpty && lower == formatLower) continue;
    if (layoutLower.isNotEmpty && lower == layoutLower) continue;
    if (track.isForced && (lower == 'forced' || lower == '强制')) continue;
    if (qualifierLowers.contains(lower)) continue;
    // Avoid duplicating Chinese script when already present in baseTitle.
    if (baseLower.contains('简') &&
        (lower == '简体' ||
            lower == '簡體' ||
            lower == 'simplified' ||
            lower == 'chs' ||
            lower == 'hans')) {
      continue;
    }
    if ((baseLower.contains('繁') || baseLower.contains('正體')) &&
        (lower == '繁体' ||
            lower == '繁體' ||
            lower == 'traditional' ||
            lower == 'cht' ||
            lower == 'hant')) {
      continue;
    }
    if (baseLower == lower || baseLower.contains(lower) && lower.length >= 2) {
      continue;
    }
    if (seen.add(lower)) kept.add(cleaned);
  }
  if (kept.isEmpty) return null;
  return kept.join(' ');
}

/// Computes disambiguated display labels for [tracks]: tracks sharing the same
/// language, format, and source receive 1-based ordinal badges (`1`, `2`, `3`)
/// in their original order; unique tracks receive no ordinal badge.
List<TrackTitle> _disambiguateTracks(
  List<PlaybackTrack> tracks, {
  required String Function(PlaybackTrack track) baseTitleOf,
  required String Function(PlaybackTrack track) formatKeyOf,
  bool Function(PlaybackTrack track)? skipExtra,
}) {
  final baseTitles = <String>[for (final tr in tracks) baseTitleOf(tr)];
  final keys = <(String, String, PlaybackTrackSource)>[
    for (var i = 0; i < tracks.length; i++)
      (
        baseTitles[i].trim().toLowerCase(),
        formatKeyOf(tracks[i]).trim().toLowerCase(),
        tracks[i].source,
      ),
  ];
  final counts = <(String, String, PlaybackTrackSource), int>{};
  for (final key in keys) {
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final seen = <(String, String, PlaybackTrackSource), int>{};
  return [
    for (var i = 0; i < tracks.length; i++)
      () {
        final key = keys[i];
        final count = counts[key] ?? 0;
        final ordinal = count > 1 ? (seen[key] = (seen[key] ?? 0) + 1) : null;
        final extra = (skipExtra?.call(tracks[i]) ?? false)
            ? null
            : _trackExtraDescriptor(tracks[i], baseTitle: baseTitles[i]);
        return TrackTitle(
          baseTitle: baseTitles[i],
          ordinal: ordinal,
          extra: extra,
        );
      }(),
  ];
}

enum TrackAction {
  selectAudio,
  selectSubtitle,
  selectSecondarySubtitle,
  search,
  useCandidate,
  startAi,
  cancelAi,
  translate,
  align,
  retrySave,
}

final class TrackOperation {
  const TrackOperation({this.pending = false, this.error});
  final bool pending;
  final String? error;
}

final class PlayerTrackRow {
  const PlayerTrackRow({
    required this.track,
    required this.title,
    required this.selected,
    this.secondary = false,
    this.canSelectSecondary = false,
    this.subtitleState,
    this.role,
  });
  final PlaybackTrack track;
  final TrackTitle title;
  final bool selected, secondary, canSelectSecondary;
  final SubtitleTrackState? subtitleState;
  final String? role;
}

final class PlayerTracksState {
  PlayerTracksState({
    required this.generation,
    required this.defaultQuery,
    required this.hasSubtitlePanel,
    required this.supportsLocalAsr,
    required this.selectedAudioId,
    required this.selectedSubtitleId,
    required this.secondarySubtitleId,
    required this.subtitleSelectionNotice,
    required this.canOverlay,
    required this.sourceAudioLanguage,
    required this.translateTargetId,
    required this.alignTargetId,
    required this.duration,
    required this.subtitleSnapshot,
    required List<PlayerTrackRow> audioRows,
    required List<PlayerTrackRow> audioMenuRows,
    required List<PlayerTrackRow> subtitleRows,
    required List<PlayerTrackRow> subtitleMenuRows,
    required List<PlayerTrackRow> secondaryMenuRows,
    required List<PlaybackTrack> translationTracks,
    List<SubtitleSearchGroup> searchGroups = const [],
    Map<TrackAction, TrackOperation> operations = const {},
  }) : audioRows = List.unmodifiable(audioRows),
       audioMenuRows = List.unmodifiable(audioMenuRows),
       subtitleRows = List.unmodifiable(subtitleRows),
       subtitleMenuRows = List.unmodifiable(subtitleMenuRows),
       secondaryMenuRows = List.unmodifiable(secondaryMenuRows),
       translationTracks = List.unmodifiable(translationTracks),
       searchGroups = List.unmodifiable(
         searchGroups.map(
           (g) => SubtitleSearchGroup(
             source: g.source,
             candidates: List.unmodifiable(g.candidates),
             failure: g.failure,
           ),
         ),
       ),
       operations = Map.unmodifiable(operations);

  final int generation;
  final String defaultQuery, sourceAudioLanguage;
  final bool hasSubtitlePanel, supportsLocalAsr, canOverlay;
  final String? selectedAudioId, selectedSubtitleId, secondarySubtitleId;
  final ({int revision, String message})? subtitleSelectionNotice;
  final String? translateTargetId, alignTargetId;
  final Duration? duration;
  final SubtitleSnapshot? subtitleSnapshot;
  AiRun? get ai => subtitleSnapshot?.ai;
  bool get aiActive => const {
    AiRunState.preparing,
    AiRunState.generating,
    AiRunState.catchingUp,
  }.contains(ai?.state);
  bool get subtitlesOff => selectedSubtitleId == null;
  bool get secondaryOff => secondarySubtitleId == null;
  final List<PlayerTrackRow> audioRows,
      audioMenuRows,
      subtitleRows,
      subtitleMenuRows,
      secondaryMenuRows;
  final List<PlaybackTrack> translationTracks;
  final List<SubtitleSearchGroup> searchGroups;
  final Map<TrackAction, TrackOperation> operations;

  TrackOperation operation(TrackAction action) =>
      operations[action] ?? const TrackOperation();

  PlayerTracksState copyWith({
    List<SubtitleSearchGroup>? searchGroups,
    Map<TrackAction, TrackOperation>? operations,
  }) => PlayerTracksState(
    generation: generation,
    defaultQuery: defaultQuery,
    hasSubtitlePanel: hasSubtitlePanel,
    supportsLocalAsr: supportsLocalAsr,
    selectedAudioId: selectedAudioId,
    selectedSubtitleId: selectedSubtitleId,
    secondarySubtitleId: secondarySubtitleId,
    subtitleSelectionNotice: subtitleSelectionNotice,
    canOverlay: canOverlay,
    sourceAudioLanguage: sourceAudioLanguage,
    translateTargetId: translateTargetId,
    alignTargetId: alignTargetId,
    duration: duration,
    subtitleSnapshot: subtitleSnapshot,
    audioRows: audioRows,
    audioMenuRows: audioMenuRows,
    subtitleRows: subtitleRows,
    subtitleMenuRows: subtitleMenuRows,
    secondaryMenuRows: secondaryMenuRows,
    translationTracks: translationTracks,
    searchGroups: searchGroups ?? this.searchGroups,
    operations: operations ?? this.operations,
  );

  factory PlayerTracksState.fromSnapshots(
    PlaybackSnapshot play,
    SubtitleSnapshot? sub, {
    required bool hasSubtitlePanel,
    required bool supportsLocalAsr,
    List<SubtitleSearchGroup> searchGroups = const [],
    Map<TrackAction, TrackOperation> operations = const {},
  }) {
    final panel = sub?.generation == play.generation ? sub : null;
    final audio = play.audioTracks.map(_freezeTrack).toList();
    final subtitles = play.subtitleTracks.map(_freezeTrack).toList();
    final byId = {
      for (final st in panel?.tracks ?? const <SubtitleTrackState>[])
        st.trackId: st,
    };
    final merged = [...subtitles];
    final seen = subtitles.map((t) => t.id).toSet();
    for (final st in byId.values) {
      if (!seen.add(st.trackId)) continue;
      final ai = st.origin == SubtitleOrigin.ai;
      merged.add(
        PlaybackTrack(
          id: st.trackId,
          name: ai ? '简体中文 · AI 生成' : '未标明语言',
          source: switch (st.origin) {
            SubtitleOrigin.embedded => PlaybackTrackSource.embedded,
            SubtitleOrigin.embyExternal => PlaybackTrackSource.embyExternal,
            SubtitleOrigin.nas => PlaybackTrackSource.nas,
            SubtitleOrigin.online => PlaybackTrackSource.online,
            SubtitleOrigin.ai => PlaybackTrackSource.ai,
          },
          language: ai ? 'zh' : null,
        ),
      );
    }
    final primary = subtitles
        .where((t) => t.id == play.selectedSubtitleId)
        .firstOrNull;
    final canOverlay =
        play.phase != PlaybackPhase.preparing &&
        play.phase != PlaybackPhase.opening &&
        primary != null &&
        play.subtitleOverlayId == null &&
        (primary.source != PlaybackTrackSource.ai || primary.format != null);
    final original = audio.where((t) => !_commentary(t)).firstOrNull;
    final sourceAudio =
        audio
            .where((t) => t.id == play.selectedAudioId && !_commentary(t))
            .firstOrNull ??
        original;
    final language = sourceAudio == null
        ? null
        : trackLanguage(sourceAudio.language, sourceAudio.name);
    final foreign = subtitles
        .where(
          (t) =>
              t.source != PlaybackTrackSource.ai &&
              !const {
                'zh',
                'yue',
              }.contains(trackLanguage(t.language, t.name).code),
        )
        .toList();
    final alignId = play.selectedSubtitleId ?? subtitles.firstOrNull?.id;
    final translateId =
        foreign.where((t) => t.id == play.selectedSubtitleId).firstOrNull?.id ??
        foreign.firstOrNull?.id ??
        alignId;

    bool custom(PlaybackTrack t) =>
        const {
          PlaybackTrackSource.ai,
          PlaybackTrackSource.nas,
          PlaybackTrackSource.online,
        }.contains(t.source) ||
        const {
          SubtitleOrigin.ai,
          SubtitleOrigin.nas,
          SubtitleOrigin.online,
        }.contains(byId[t.id]?.origin);
    List<PlayerTrackRow> rows(
      List<PlaybackTrack> tracks, {
      required bool isAudio,
      required bool menu,
      bool secondaryMenu = false,
    }) {
      final titles = _disambiguateTracks(
        tracks,
        baseTitleOf: isAudio
            ? (menu ? _audioMenuTitle : _audioPanelTitle)
            : menu
            ? _subtitleMenuTitle
            : (t) =>
                  custom(t) ? t.name : trackLanguage(t.language, t.name).title,
        formatKeyOf: isAudio
            ? (t) => t.format ?? ''
            : menu
            ? _menuFormat
            : _panelFormat,
        skipExtra: isAudio
            ? null
            : menu
            ? (t) => t.source == PlaybackTrackSource.ai
            : custom,
      );
      return [
        for (var i = 0; i < tracks.length; i++)
          PlayerTrackRow(
            track: tracks[i],
            title: titles[i],
            selected:
                tracks[i].id ==
                (isAudio
                    ? play.selectedAudioId
                    : secondaryMenu
                    ? play.secondarySubtitleId
                    : play.selectedSubtitleId),
            secondary: !isAudio && tracks[i].id == play.secondarySubtitleId,
            canSelectSecondary:
                !isAudio &&
                (tracks[i].id == play.secondarySubtitleId ||
                    (canOverlay &&
                        tracks[i].supportsSecondarySubtitle &&
                        tracks[i].id != play.selectedSubtitleId)),
            subtitleState: isAudio ? null : byId[tracks[i].id],
            role: !isAudio
                ? null
                : _commentary(tracks[i])
                ? '评论'
                : (tracks[i].id == original?.id ||
                      tracks[i].name.contains('原声'))
                ? '原声'
                : null,
          ),
      ];
    }

    return PlayerTracksState(
      generation: play.generation,
      defaultQuery: _defaultQuery(play),
      hasSubtitlePanel: hasSubtitlePanel,
      supportsLocalAsr: supportsLocalAsr,
      selectedAudioId: play.selectedAudioId,
      selectedSubtitleId: play.selectedSubtitleId,
      secondarySubtitleId: play.secondarySubtitleId,
      subtitleSelectionNotice: play.subtitleSelectionNotice,
      canOverlay: canOverlay,
      sourceAudioLanguage: language?.code == 'en'
          ? '英语'
          : language?.code == null
          ? '外语'
          : language!.title,
      translateTargetId: translateId,
      alignTargetId: alignId,
      duration: play.duration,
      subtitleSnapshot: panel == null ? null : _freezeSubtitles(panel),
      audioRows: rows(audio, isAudio: true, menu: false),
      audioMenuRows: rows(audio, isAudio: true, menu: true),
      subtitleRows: rows(merged, isAudio: false, menu: false),
      subtitleMenuRows: rows(subtitles, isAudio: false, menu: true),
      secondaryMenuRows: rows(
        subtitles.where((t) => t.supportsSecondarySubtitle).toList(),
        isAudio: false,
        menu: true,
        secondaryMenu: true,
      ),
      translationTracks: foreign,
      searchGroups: searchGroups,
      operations: operations,
    );
  }
}

PlaybackTrack _freezeTrack(PlaybackTrack t) => PlaybackTrack(
  id: t.id,
  name: t.name,
  source: t.source,
  language: t.language,
  format: t.format,
  layout: t.layout,
  isForced: t.isForced,
  supportsSecondarySubtitle: t.supportsSecondarySubtitle,
  qualifiers: List.unmodifiable(t.qualifiers),
);

SubtitleSnapshot _freezeSubtitles(SubtitleSnapshot s) {
  final ai = s.ai;
  return SubtitleSnapshot(
    generation: s.generation,
    selectedTrackId: s.selectedTrackId,
    secondaryTrackId: s.secondaryTrackId,
    tracks: List.unmodifiable(s.tracks),
    cues: s.cues == null ? null : List.unmodifiable(s.cues!),
    secondaryCues: s.secondaryCues == null
        ? null
        : List.unmodifiable(s.secondaryCues!),
    ai: ai == null
        ? null
        : AiRun(
            generation: ai.generation,
            state: ai.state,
            startedAt: ai.startedAt,
            coverageStart: ai.coverageStart,
            coverageEnd: ai.coverageEnd,
            coverage: List.unmodifiable(ai.coverage),
            cues: List.unmodifiable(ai.cues),
            failure: ai.failure,
          ),
  );
}

bool _commentary(PlaybackTrack t) =>
    t.name.contains('评论') ||
    t.name.toLowerCase().contains('commentary') ||
    t.id.toLowerCase() == 'cm';

String _audioPanelTitle(PlaybackTrack t) {
  final lang = trackLanguage(t.language, t.name);
  return lang.code != null
      ? lang.title
      : t.name.trim().isNotEmpty
      ? t.name.trim()
      : lang.title;
}

String _audioMenuTitle(PlaybackTrack t) {
  final lang = trackLanguage(t.language, t.name);
  return switch (lang.code) {
    'en' => '英语',
    'zh' => '中文',
    null => t.name.trim().isEmpty ? '未知音轨' : t.name.trim(),
    _ => lang.title,
  };
}

String _subtitleMenuTitle(PlaybackTrack t) {
  if (t.source == PlaybackTrackSource.ai) return 'AI 中字';
  final name = t.name.trim();
  if (name.contains('双语') || name.toLowerCase().contains('bilingual')) {
    return '中英双语';
  }
  final lang = trackLanguage(t.language, name);
  return switch (lang.title) {
    '简体中文' => '中文（简体）',
    '繁体中文' => '中文（繁体）',
    'English' => '英语',
    _ =>
      lang.code != null
          ? lang.title
          : name.isNotEmpty
          ? name
          : '未知字幕',
  };
}

String _panelFormat(PlaybackTrack t) => switch ((t.format ?? '')
    .trim()
    .toLowerCase()
    .replaceFirst(RegExp(r'^\.'), '')) {
  'subrip' => 'srt',
  'webvtt' => 'vtt',
  'hdmv_pgs_subtitle' || 'pgssub' || 'pgs' || 'sup' => 'pgs',
  'dvd_subtitle' || 'dvdsub' => 'vobsub',
  final value => value,
};
String _menuFormat(PlaybackTrack t) =>
    switch ((t.format ?? '').trim().toLowerCase()) {
      'subrip' => 'srt',
      'pgssub' || 'sup' => 'pgs',
      'dvdsub' => 'vobsub',
      'mov_text' => 'tx3g',
      final value => value,
    };

String _defaultQuery(PlaybackSnapshot play) {
  final item = play.item;
  final title = item?.title.trim().isNotEmpty == true
      ? item!.title.trim()
      : play.target.itemId;
  final ep = item?.kind == MediaKind.movie
      ? null
      : item?.episodeNumber ?? play.target.episodeNumber;
  if (item?.kind == MediaKind.episode || ep != null) {
    final series = item?.seriesName?.trim();
    final name = series != null && series.isNotEmpty ? series : title;
    if (ep == null) return name;
    final season = item?.seasonNumber;
    final s = season == null ? '' : 'S${season.toString().padLeft(2, '0')}';
    return '$name ${s}E${ep.toString().padLeft(2, '0')}';
  }
  return item?.year != null ? '$title ${item!.year}' : title;
}
