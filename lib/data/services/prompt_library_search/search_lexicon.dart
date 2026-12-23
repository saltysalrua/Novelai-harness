part of '../prompt_library_search.dart';

/// 查询分词中的泛化词：当查询包含更具辨识度的核心词 (如 "fox girl" 中的 "fox") 时，
/// 仅命中泛化词 ("girl") 的条目不会被召回，避免全库 `1girl` 条目淹没结果。
const Set<String> _genericQueryTokens = {
  'girl',
  'girls',
  '1girl',
  '2girls',
  '3girls',
  'boy',
  'boys',
  '1boy',
  '2boys',
  'solo',
  'woman',
  'women',
  'man',
  'men',
  'female',
  'male',
  'character',
  'char',
  'person',
  'anime',
  'style',
  'outfit',
  'clothes',
  'clothing',
  'costume',
  'scene',
  'background',
  'pose',
  'composition',
  'effect',
  'tag',
  'tags',
  'a',
  'an',
  'the',
  'of',
  'in',
  'on',
  'with',
  'and',
  '角色',
  '人物',
  '女孩',
  '少女',
  '女生',
  '男孩',
  '男生',
  '风格',
  '画风',
  '服装',
  '衣服',
  '构图',
  '环境',
  '场景',
  '特效',
  '其他',
  '的',
};

/// 查重比对时忽略的通用质量/人数/背景噪声标签
const Set<String> _duplicateNoiseTags = {
  '1girl',
  '2girls',
  '3girls',
  '4girls',
  '1boy',
  '2boys',
  'solo',
  'solo focus',
  'female',
  'male',
  'masterpiece',
  'best quality',
  'amazing quality',
  'great quality',
  'very aesthetic',
  'aesthetic',
  'absurdres',
  'highres',
  'newest',
  'recent',
  'looking at viewer',
  'smile',
  'simple background',
  'white background',
  'transparent background',
  'upper body',
  'cowboy shot',
  'portrait',
  'full body',
  'nsfw',
  'safe',
  'general',
  'sensitive',
  'questionable',
  'explicit',
  'no text',
};

/// 常见二次元概念同义与中英跨语言词族 (用于解决如 "fox girl" vs "fox ears, fox tail" / "kitsune" / "狐娘" 检索错配)
const List<List<String>> _synonymGroups = [
  // 物种与兽耳
  [
    'fox',
    'kitsune',
    'fox girl',
    'fox ears',
    'fox tail',
    '狐',
    '狐娘',
    '狐狸',
    '妖狐',
    '九尾',
  ],
  ['cat', 'neko', 'cat girl', 'cat ears', 'cat tail', '猫', '猫娘', '猫咪'],
  ['wolf', 'wolf girl', 'wolf ears', 'wolf tail', '狼', '狼娘', '狼耳'],
  ['dog', 'inu', 'dog girl', 'dog ears', 'dog tail', '犬', '狗', '犬娘', '狗娘'],
  [
    'rabbit',
    'bunny',
    'usagi',
    'bunny girl',
    'rabbit ears',
    '兔',
    '兔娘',
    '兔女郎',
    '兔子',
  ],
  ['dragon', 'dragon girl', 'dragon horns', 'dragon tail', '龙', '龙娘'],
  ['elf', 'pointy ears', '精灵', '尖耳'],
  [
    'demon',
    'devil',
    'succubus',
    'demon girl',
    'demon horns',
    'demon tail',
    '恶魔',
    '魅魔',
  ],
  ['angel', 'angel wings', 'halo', '天使'],
  ['vampire', '吸血鬼'],
  ['kemonomimi', 'animal ears', '兽耳', '兽娘'],
  ['mecha', 'android', 'cyborg', 'robot', '机娘', '机械'],
  // 职业与服饰
  ['maid', 'maid headdress', 'maid apron', '女仆'],
  ['miko', 'shrine maiden', '巫女'],
  ['witch', 'witch hat', '魔女', '女巫'],
  ['kimono', 'yukata', '和服', '浴衣'],
  ['swimsuit', 'bikini', 'one-piece swimsuit', '泳装', '泳衣', '比基尼'],
  ['school uniform', 'serafuku', 'sailor uniform', 'jk', '校服', '水手服', '制服'],
  ['chinese clothes', 'china dress', 'qipao', '旗袍', '汉服', '古风'],
  ['gothic lolita', 'lolita fashion', '洛丽塔', '哥特'],
  // 袜类与鞋饰
  ['white thighhighs', 'white stockings', 'white pantyhose', '白丝'],
  ['black thighhighs', 'black stockings', 'black pantyhose', '黑丝'],
  ['thighhighs', 'stockings', 'pantyhose', '丝袜', '过膝袜', '长筒袜'],
  // 发色
  ['white hair', 'silver hair', '白发', '白毛', '银发', '银毛'],
  ['black hair', '黑发', '黑毛', '黑长直'],
  ['blonde hair', 'yellow hair', '金发', '金毛'],
  ['pink hair', '粉发', '粉毛'],
  ['blue hair', 'aqua hair', 'cyan hair', '蓝发', '蓝毛'],
  ['red hair', 'crimson hair', '红发', '红毛'],
  ['purple hair', 'violet hair', '紫发', '紫毛'],
  ['green hair', '绿发', '绿毛'],
  ['brown hair', '棕发', '褐发', '茶发'],
  // 发型
  ['twintails', '双马尾'],
  ['ponytail', '马尾'],
  ['short hair', '短发'],
  ['long hair', '长发'],
  ['ahoge', '呆毛'],
  // 画风与题材
  ['watercolor', '水彩'],
  ['impasto', '厚涂'],
  ['cel shading', 'flat color', '赛璐璐', '平涂'],
  ['cyberpunk', '赛博朋克', '赛博'],
  ['monochrome', 'greyscale', '黑白', '单色'],
  ['pixel art', '像素'],
];

final RegExp _weightWrapRegex = RegExp(
  r'^-?\d+(?:\.\d+)?::|::$|(?<=:)\s*-?\d+(?:\.\d+)?$',
);
final RegExp _standaloneNumberRegex = RegExp(
  r'(?:^|\s)-?\d+(?:\.\d+)?(?=\s|$)',
);
final RegExp _edgeCurlySquareBracketsRegex = RegExp(r'^[\{\[]+|[\}\]]+$');
final RegExp _outerBracketsRegex = RegExp(r'^[\{\[\(]+|[\}\]\)]+$');
final RegExp _querySplitRegex = RegExp(r'[\s,，、/|;；]+');
final RegExp _tagSplitRegex = RegExp(r'[,，、\n\r]+');
final RegExp _whitespaceRegex = RegExp(r'\s+');
final RegExp _titleParenRegex = RegExp(r'[（(][^）)]*[）)]');
final RegExp _titlePunctRegex = RegExp(r'[\s\-_·•/\\,，。、!！?？:：]+');

bool _isAsciiOnly(String s) {
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) >= 128) return false;
  }
  return true;
}

bool _isAsciiLetter(int codeUnit) =>
    (codeUnit >= 0x61 && codeUnit <= 0x7A) ||
    (codeUnit >= 0x41 && codeUnit <= 0x5A);

String _normalizeCoreTitle(String raw) {
  final withoutParens = raw.replaceAll(_titleParenRegex, '');
  return withoutParens.toLowerCase().replaceAll(_titlePunctRegex, '').trim();
}
