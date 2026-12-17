#!/usr/bin/env python3
"""Build the word bank for 注解词汇难度, the vocabulary check behind personalised pre-annotation.

Each language lists hand-picked headwords with a short Chinese gloss for the meaning check (and
Japanese or English glosses in TRANSLATED), made-up
words that look plausible, and a sample sentence. Ranks come from wordfreq (Apache-2.0 code,
CC BY-SA 4.0 data): English and French forms are folded into lemmas with simplemma, so a rank is the
headword's position among lemmas; Japanese ranks are wordfreq's own word ranks, which is why the
Japanese list keeps to nouns, adverbs and adjectives rather than verbs that wordfreq splits.

Headwords a Chinese reader could decode without knowing them are left out: kanji words whose
characters give the meaning away (貝殻, 鼻水) and French words spelled like their English cousins
(miroir, renoncer). Annotation skips those too, so they would only inflate the estimate. Glosses
avoid echoing the headword's characters, and the check never offers two options that share one.

Level cut-offs were calibrated on this scale: the median rank of sampled 高考, 四级, 六级 and GRE
words, and of sampled JLPT N5 to N1 nouns. A level's `upTo` is the ability (the rank a reader knows
half the time) where that label stops applying.

    python3 -m venv /tmp/wordbank && /tmp/wordbank/bin/pip install wordfreq==3.1.1 simplemma==2.0.0
    /tmp/wordbank/bin/python -I scripts/make-vocabulary-bank.py

The output is written to the iOS app's resources and to the Leximory server, which reads the same
file to describe the reader's level in annotation prompts.
"""
import json
import pathlib
import re
import sys

import simplemma
import wordfreq

VERSION = 2

WORDS = {
    'en': """
allow 允许|require 要求；需要|pressure 压力|huge 巨大的|ahead 在前面|weight 重量|limit 限制
freedom 自由|separate 分开的|waste 浪费|treat 对待|slightly 稍微|tough 艰难的|demand 要求；需求
familiar 熟悉的|recommend 推荐|accurate 准确的|permanent 永久的|victim 受害者|attitude 态度|defeat 击败
priority 优先事项|decent 像样的；得体的|vital 至关重要的|occupy 占据|awkward 尴尬的|sacrifice 牺牲|overcome 克服
dismiss 驳回；不予理会|bias 偏见|proceed 继续进行|justify 为……辩护|subtle 微妙的|eliminate 消除|scholar 学者
caution 谨慎|forbid 禁止|superb 极好的|rhetoric 修辞；空话|haunt 萦绕；出没|notorious 臭名昭著的|reinforce 加强
arrogant 傲慢的|thrive 茁壮成长|choke 窒息|tangible 切实的|furnish 为……配家具|sarcasm 讽刺|allegiance 忠诚
articulate 清楚表达|quirky 古怪的|roam 漫游|myriad 无数的|discreet 谨慎低调的|culprit 罪魁祸首|ratify 批准（条约）
mellow 醇厚的；柔和的|contentious 有争议的|burrow 地洞|aptitude 天资|entice 诱惑|impede 阻碍|epiphany 顿悟
tumultuous 动荡的|cusp 转折点|decadent 颓废的|deceitful 欺骗的|quench 解渴；扑灭|implausible 难以置信的|disinterested 公正无私的
heuristic 启发式的|retrace 折回；追溯|abdicate 退位|deadpan 面无表情的|corporeal 肉体的|homily 说教|wilful 任性的；故意的
muggy 闷热潮湿的|persimmon 柿子|demagogue 煽动者|slanderous 诽谤的|pudgy 矮胖的|perfunctory 敷衍的|wallflower 受冷落者
""",
    'fr': """
chercher 寻找|chemin 道路|bientôt 不久|arrêter 停止|pied 脚|mauvais 坏的|acheter 买
pauvre 贫穷的|rêve 梦|habitude 习惯|froid 冷的|peau 皮肤|vendre 卖|bouche 嘴
durer 持续|interdire 禁止|repas 一餐饭|douleur 疼痛|avouer 承认|neige 雪|honte 羞耻
jurer 发誓|tromper 欺骗|sable 沙子|loup 狼|déchet 垃圾|doigt 手指|saisir 抓住
patte 爪子|nuage 云|vache 母牛|pantalon 裤子|moche 丑的|canapé 沙发|goûter 品尝
croyance 信仰|proie 猎物|creux 空心的|énerver 惹恼|pénible 艰难的；烦人的|vaisselle 碗碟|coude 手肘
échéance 期限|timbre 邮票|enfermer 关起来|cerf 鹿|baleine 鲸|fouiller 翻找|tardif 迟来的
plaider 辩护|taule 牢房（俚语）|pépin 果核|refroidir 冷却|rasoir 剃刀|ultérieur 以后的|serrure 锁
mouchoir 手帕|parterre 花坛|autruche 鸵鸟|gravir 攀登|rebord 边沿|effroi 惊恐|biberon 奶瓶
extirper 根除|convoiter 觊觎|gouttière 檐沟|ortie 荨麻|tresse 辫子|perceuse 电钻|navrant 令人遗憾的
étourdi 冒失的|tréfonds 最深处|chuchoter 低声说|ronfler 打鼾|verrue 疣|peigner 梳头|éclaboussure 溅出的污点
retors 狡猾的|ahuri 目瞪口呆的|enduire 涂抹|poitrail 胸脯|embourbé 陷入泥沼的|scorie 炉渣|tenancier 店主
""",
    'ja': """
ちょっと 一点儿|いつも 总是|大丈夫 没关系|相手 对方|すごい 厉害|無理 办不到|気持ち 心情
大変 够呛|ちゃんと 好好地|かわいい 可爱|やっぱり 果然|ほとんど 几乎|大事 要紧|楽しみ 期待
怖い 可怕|面白い 有趣|全然 根本（不）|勉強 学习|なかなか 颇为|しっかり 牢靠|嬉しい 高兴
結局 最终|綺麗 漂亮|正直 说实话|素敵 很棒|さすが 不愧是|ゆっくり 慢慢地|とにかく 总之
しばらく 一会儿|我慢 忍耐|まさか 难道|迷惑 麻烦|むしろ 倒不如|苦手 不擅长|思い出 回忆
都合 方便与否|適当 随便|一応 姑且|せっかく 难得|恥ずかしい 害羞|素直 坦率|相変わらず 依旧
丁寧 礼貌|布団 被褥|どうやら 似乎|怪しい 可疑|こっそり 偷偷|言い訳 借口|夢中 着迷
もったいない 可惜|本音 真心话|わざと 故意|うっかり 不小心|気配 迹象|油断 疏忽大意|悔しい 不甘心
すっきり 舒畅|心当たり 头绪|甲斐 值得|玉ねぎ 洋葱|ずるい 狡猾|ぼんやり 发呆|目安 大致标准
生意気 狂妄|見当 估计|ぐっすり 熟睡|埃 灰尘|腕前 本领|手本 榜样|あいにく 不巧
蛇口 水龙头|建前 场面话|うろうろ 徘徊|落ち度 过失|億劫 懒得动|几帳面 一丝不苟|健気 坚强懂事
弱音 泄气话|そわそわ 坐立不安|押し入れ 壁橱|湯たんぽ 暖水袋|爪楊枝 牙签|くよくよ 闷闷不乐|ちやほや 娇宠
""",
}

# Meaning-check glosses for readers who read explanations in Japanese or English, keyed by headword:
# `headword ja|en` for English and French, `headword en` for Japanese. The pairs follow the server's
# supported explanation languages (ja for en and fr content; en for en, fr and ja content); other
# pairs use the Chinese gloss. Like the Chinese ones, they avoid echoing the headword: no katakana
# transliterations, no English cognates spelled like the headword.
TRANSLATED = {
    'en': """
allow 許す|permit
require 必要とする|need; call for
pressure 圧力|force pressing on something
huge 巨大な|enormous
ahead 前方に|in front
weight 重さ|heaviness
limit 限度|boundary; maximum
freedom 自由|liberty
separate 別々の|apart; distinct
waste 無駄にする|squander
treat 扱う|deal with; handle
slightly わずかに|a little
tough 困難な|hard; difficult
demand 要求|insistent request
familiar よく知っている|well known
recommend 勧める|advise; suggest
accurate 正確な|exact; correct
permanent 永久の|lasting forever
victim 被害者|one who is harmed
attitude 態度|outlook; manner
defeat 打ち負かす|beat; conquer
priority 優先事項|what comes first
decent まともな|respectable; adequate
vital 極めて重要な|essential
occupy 占める|take up; fill
awkward 気まずい|uncomfortable; clumsy
sacrifice 犠牲|giving up something valued
overcome 克服する|get the better of
dismiss 退ける|reject; send away
bias 偏見|prejudice
proceed 進める|go on; continue
justify 正当化する|defend as right
subtle 微妙な|delicate; hard to notice
eliminate 取り除く|get rid of
scholar 学者|learned person
caution 用心|care; wariness
forbid 禁じる|prohibit
superb 見事な|excellent
rhetoric 修辞；空論|persuasive speech; empty talk
haunt 付きまとう|linger in; frequent
notorious 悪名高い|infamous
reinforce 強化する|strengthen
arrogant 傲慢な|haughty; conceited
thrive 栄える|flourish
choke 息が詰まる|be unable to breathe
tangible 具体的な|concrete; real
furnish 家具を備え付ける|equip a room
sarcasm 皮肉|mocking irony
allegiance 忠誠|loyalty
articulate はっきり述べる|express clearly
quirky 風変わりな|oddly charming
roam 歩き回る|wander
myriad 無数の|countless
discreet 控えめで慎重な|tactful; low-key
culprit 犯人|wrongdoer
ratify 批准する|formally approve (a treaty)
mellow まろやかな|soft and smooth
contentious 議論を呼ぶ|disputed
burrow 巣穴|animal's tunnel
aptitude 適性|natural ability
entice 誘い込む|lure; tempt
impede 妨げる|hinder
epiphany ひらめき|sudden realization
tumultuous 騒然とした|turbulent; chaotic
cusp 境目|brink; turning point
decadent 退廃的な|self-indulgent; in decline
deceitful 人を欺く|dishonest; lying
quench （渇きを）癒やす|satisfy (thirst); put out
implausible 信じがたい|hard to believe
disinterested 公平な|impartial
heuristic 経験則による|rule-of-thumb
retrace たどり直す|go back over
abdicate 退位する|give up the throne
deadpan 無表情な|expressionless
corporeal 肉体の|bodily
homily 説教|moralizing talk
wilful 強情な；意図的な|headstrong; deliberate
muggy 蒸し暑い|humid and close
persimmon 柿|orange autumn fruit
demagogue 扇動政治家|rabble-rouser
slanderous 中傷的な|defamatory
pudgy ずんぐりした|chubby
perfunctory おざなりな|done without care
wallflower 壁の花|shy person left out
""",
    'fr': """
chercher 探す|look for
chemin 道|path; way
bientôt まもなく|soon
arrêter 止める|stop
pied 足|foot
mauvais 悪い|bad
acheter 買う|buy
pauvre 貧しい|poor
rêve 夢|dream
habitude 習慣|custom; habit
froid 冷たい|cold
peau 肌|skin
vendre 売る|sell
bouche 口|mouth
durer 続く|last
interdire 禁止する|forbid
repas 食事|meal
douleur 痛み|pain
avouer 白状する|confess
neige 雪|snow
honte 恥|shame
jurer 誓う|swear
tromper だます|deceive
sable 砂|sand
loup 狼|wolf
déchet ごみ|rubbish
doigt 指|finger
saisir つかむ|seize; grab
patte 動物の足|paw
nuage 雲|cloud
vache 雌牛|cow
pantalon ズボン|trousers
moche 醜い|ugly
canapé ソファー|sofa
goûter 味わう|taste
croyance 信仰|belief
proie 獲物|prey
creux 空洞の|hollow
énerver いらだたせる|annoy
pénible つらい；うんざりする|tiresome; painful
vaisselle 食器|dishes
coude ひじ|elbow
échéance 期限|deadline
timbre 切手|postage stamp
enfermer 閉じ込める|shut in
cerf 鹿|deer
baleine 鯨|whale
fouiller 探る|rummage
tardif 遅れた|belated
plaider 弁護する|argue a case
taule 刑務所（俗語）|prison (slang)
pépin 種|pip; seed
refroidir 冷ます|cool down
rasoir かみそり|razor
ultérieur 後の|subsequent
serrure 錠|lock
mouchoir ハンカチ|handkerchief
parterre 花壇|flower bed
autruche ダチョウ|ostrich
gravir 登る|climb
rebord 縁|ledge; rim
effroi 恐怖|terror
biberon 哺乳瓶|baby's bottle
extirper 根絶する|root out
convoiter 欲しがる|covet
gouttière 雨どい|rain gutter
ortie イラクサ|nettle
tresse 三つ編み|braid
perceuse 電気ドリル|power drill
navrant 残念な|regrettable
étourdi 軽率な|scatterbrained
tréfonds 奥底|innermost depths
chuchoter ささやく|whisper
ronfler いびきをかく|snore
verrue いぼ|wart
peigner 髪をとかす|comb
éclaboussure はね|splash stain
retors ずる賢い|wily
ahuri あっけにとられた|dumbfounded
enduire 塗る|coat; smear
poitrail 動物の胸|animal's breast
embourbé ぬかるみにはまった|stuck in mud
scorie 鉱滓|slag
tenancier 店主|proprietor
""",
    'ja': """
ちょっと a little
いつも always
大丈夫 all right
相手 the other party
すごい amazing
無理 impossible
気持ち feeling
大変 terrible; tough
ちゃんと properly
かわいい cute
やっぱり as expected
ほとんど almost
大事 important
楽しみ something to look forward to
怖い scary
面白い interesting
全然 (not) at all
勉強 study
なかなか quite; considerably
しっかり firmly
嬉しい happy
結局 in the end
綺麗 pretty; clean
正直 honestly
素敵 lovely
さすが just what you'd expect
ゆっくり slowly
とにかく anyway
しばらく for a while
我慢 endurance
まさか surely not
迷惑 nuisance
むしろ rather
苦手 poor at
思い出 memory
都合 convenience
適当 careless; random
一応 just in case
せっかく taking the trouble
恥ずかしい embarrassed
素直 frank; docile
相変わらず as usual
丁寧 polite
布団 bedding
どうやら apparently
怪しい suspicious
こっそり secretly
言い訳 excuse
夢中 absorbed
もったいない wasteful
本音 true feelings
わざと on purpose
うっかり carelessly
気配 sign; presence
油断 negligence
悔しい frustrated
すっきり refreshed
心当たり clue
甲斐 worth
玉ねぎ onion
ずるい unfair; sly
ぼんやり absent-minded
目安 rough guide
生意気 cheeky
見当 guess
ぐっすり soundly (asleep)
埃 dust
腕前 skill
手本 model; example
あいにく unfortunately
蛇口 faucet
建前 official stance
うろうろ wander about
落ち度 fault
億劫 a bother
几帳面 meticulous
健気 plucky
弱音 whining
そわそわ restless
押し入れ closet
湯たんぽ hot-water bottle
爪楊枝 toothpick
くよくよ brood
ちやほや pamper
""",
}
EXPLANATIONS = {'en': ('ja', 'en'), 'fr': ('ja', 'en'), 'ja': ('en',)}


def translated(lang):
    result = {}
    for line in TRANSLATED[lang].strip().split('\n'):
        word, rest = line.split(' ', 1)
        values = rest.split('|')
        if len(values) != len(EXPLANATIONS[lang]):
            sys.exit(f'{lang}: {word} needs {len(EXPLANATIONS[lang])} glosses')
        result[word] = dict(zip(EXPLANATIONS[lang], values))
    return result


# Checked against wordfreq: none of these occur in its lists.
PSEUDO = {
    'en': 'plound crattle sprinth garnicle wolsery tremidate vistorial condrous frabbet quellish pruntify '
    'stambulate brindlesome cloistrate peccadle mensible flendish slimber quandle harrowment',
    'fr': 'brouffe chalinier tormiller grangeotte plécard mabrolle fréniser vorgnon pétrinance gronfier '
    'ébrasquer moulvette sargonde blémiture fourdaille crapiller poucharde draviner',
    'ja': 'ぬかばり たぐもち しめらぎ ほだすみ けとばら ふくらび みどろけ つばらき ぬれそぎ プランテルト ズオミル ドリベック',
}

# Sample paragraphs. `[word]` or `[form|lemma]` marks a ranked word, underlined when it is rarer than
# the reader's level. Ranked words are spread about one slider step apart, so every step moves an
# underline. Function words, and kanji words a Chinese reader takes in at a glance (顔, 耳), stay
# unranked, as annotation skips them too.
SAMPLES = {
    'en': 'At [dusk] an [old] [busker] [played|play] a [wistful] [tune] on the [cobblestone] [square], while '
          '[pigeons|pigeon] [squabbled|squabble] over [crumbs|crumb] in the [drizzle], and the [smell] of [warm] '
          '[bread] [drifted|drift] from a [bakery] as the [lamps|lamp] [sputtered|sputter] on.',
    'fr': 'À la [première|premier] [lueur] de l’[aube], un [vieux] [renard] [flairait|flairer] le [chemin] à la '
          '[lisière] de la [forêt] [sombre]. Le [givre] [blanchissait|blanchir] l’[écorce] des [sapins|sapin], un '
          '[ruisseau] [murmurait|murmurer] sous la [glace], et la [moindre] [brindille] [craquait|craquer] sous ses '
          'pas ; même la [chouette] s’était [tue|taire].',
    'ja': '[静か]な[夕暮れ]、[縁側]で[うとうと]していた[野良猫]が、[塀]の[向こう]の[かすか]な[気配]に[ふと]顔を'
          '[上げ]た。[しばらく][じっと]耳を[澄ませ|澄まし]ていたが、[やっぱり]風の音だったらしい。',
}


def sample_fragments(text, ranks):
    fragments, position = [], 0
    for match in re.finditer(r'\[([^\]|]+)(?:\|([^\]]+))?\]', text):
        if match.start() > position:
            fragments.append({'text': text[position:match.start()]})
        lemma = match.group(2) or match.group(1).lower()
        if lemma not in ranks:
            sys.exit(f'sample word {lemma} has no rank')
        fragments.append({'text': match.group(1), 'rank': ranks[lemma]})
        position = match.end()
    if position < len(text):
        fragments.append({'text': text[position:]})
    return fragments


LEVELS = {
    'en': [('初中', 3000), ('高考', 5500), ('四级', 9500), ('六级', 13000), ('雅思托福', 20000), ('GRE', 32000), ('接近母语者', None)],
    'fr': [('A1', 900), ('A2', 1800), ('B1', 3500), ('B2', 7000), ('C1', 14000), ('C2', 26000), ('接近母语者', None)],
    'ja': [('N5', 900), ('N4', 2000), ('N3', 4000), ('N2', 8000), ('N1', 16000), ('N1 以上', 30000), ('接近母语者', None)],
}

# Where an untested reader sits, matching the fixed levels annotation prompts assumed before.
PRIOR = {'en': 9300, 'fr': 2600, 'ja': 3000}
NAMES = {'en': 'English', 'fr': 'Français', 'ja': '日本語'}


def lemma_ranks(lang):
    ranks = {}
    for form in wordfreq.top_n_list(lang, 80000):
        if lang == 'ja':
            lemma = form
        elif re.fullmatch(r"[a-zàâäçéèêëîïôöùûüÿœæ\-]+", form):
            lemma = simplemma.lemmatize(form, lang=lang).lower()
        else:
            continue
        ranks.setdefault(lemma, len(ranks) + 1)
    return ranks


def levels(spec):
    """Each level with its centre: the geometric middle of its band, rounded to two significant
    figures. The first band starts at a third of its cut-off and the last ends at twice the last
    cut-off (at most 60000). A level's centre is what the slider saves, what the sample paragraph
    underlines against and what annotation prompts describe, so every reader at one level gets the
    same prompt."""
    cutoffs = [up_to for _, up_to in spec if up_to]
    bounds = [cutoffs[0] / 3, *cutoffs, min(60000, cutoffs[-1] * 2)]
    result = []
    for index, (label, up_to) in enumerate(spec):
        centre = (bounds[index] * bounds[index + 1]) ** 0.5
        magnitude = 10 ** (len(str(int(centre))) - 2)
        result.append({'label': label, 'center': round(centre / magnitude) * magnitude, **({'upTo': up_to} if up_to else {})})
    return result


def build():
    bank = {'version': VERSION, 'languages': {}}
    for lang, block in WORDS.items():
        ranks = lemma_ranks(lang)
        explained = translated(lang)
        words = []
        for entry in block.replace('\n', '|').split('|'):
            if not entry.strip():
                continue
            word, gloss = entry.strip().split(' ', 1)
            rank = ranks.get(word)
            if rank is None:
                sys.exit(f'{lang}: {word} has no rank')
            if word not in explained:
                sys.exit(f'{lang}: {word} has no translated glosses')
            words.append({'word': word, 'gloss': gloss, 'glosses': explained.pop(word), 'rank': rank})
        if explained:
            sys.exit(f'{lang}: glosses for unknown headwords {sorted(explained)}')
        known = set(wordfreq.top_n_list(lang, 500000))
        pseudo = PSEUDO[lang].split()
        if clash := [word for word in pseudo if word in known]:
            sys.exit(f'{lang}: {clash} are real words')
        if len({w['word'] for w in words}) != len(words) or len(set(pseudo)) != len(pseudo):
            sys.exit(f'{lang}: duplicate entries')
        sample = sample_fragments(SAMPLES[lang], ranks)
        bank['languages'][lang] = {
            'name': NAMES[lang],
            'prior': PRIOR[lang],
            'levels': levels(LEVELS[lang]),
            'words': sorted(words, key=lambda w: w['rank']),
            'pseudowords': pseudo,
            'sample': sample,
        }
    return bank


if __name__ == '__main__':
    root = pathlib.Path(__file__).resolve().parents[1]
    output = json.dumps(build(), ensure_ascii=False, indent=1) + '\n'
    for target in (root / 'App/Resources/VocabularyLevel/vocabulary-bank.json',
                   root.parents[0] / 'leximory/server/ai/vocabulary-bank.json'):
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(output, encoding='utf-8')
        print(f'wrote {target}')
