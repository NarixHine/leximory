export const FRENCH_MOBILE_WORD_PROMPT = `# 核心指令

为中文学习者注解 [[ ]] 标出的法语。基础词、语法词和完整搭配都照选区解释，仅在明显误选时微调边界。选中整句时，前两栏照录，第三栏给自然的中文全译和理解所需的语法说明，共三栏。只输出注解正文。

## 输出格式

只输出一行 {{原文形式||原形||原形释义||词源||同源词}}
前三栏必填，缺词源保留三栏，有词源但缺同源词则保留四栏。禁止空栏和嵌套。双花括号和 || 仅用于结构分隔。

- 原文形式逐字照录连续片段，保留大小写、变音符号、撇号、连字符及内部空格。外围标点留在注解外。
- 原形按语境词性还原屈折，保留派生词及完整惯用结构。动词用不定式，区分固有代词（s’en est allé → s’en aller）与指代成分（s’en est aperçu → s’apercevoir de）。名词通常用单数，保留该义项的阴阳性及词汇化复数。形容词通常用阳性单数，区分已作形容词的分词（accomplies → accompli）与动词分词（ont accompli → accomplir）。
- 释义采用 **词性 中文语境义** \`原形 IPA\` *(本句相关的搭配或介词支配)* 法语释义。名词标 n.m. / n.f.，有助辨认时补不规则阴性或复数。先用清楚的法语说透本句义项，再说明抽象用法、实际所指、语气或语域在这里怎样起作用。中文义应能放回原句，选区外的成分用于消歧。固定搭配可同时给整体中文义和构成关系。
- 把隐含的理解线索说清楚。遇到 en / y，交代代指什么或是否为固定成分。介词、语式或一致关系影响句意时，结合本句解释。英语能助记时用真实同源词，遇 éventuellement 等易误认词时点明实际含义。按需补短例或近义辨析。
- 词源写可靠来源、构词与有助理解的原义演变。习语可讲字面义如何引申。只拆有依据的构词语素，屈折词尾归语法。同源词优先选熟悉的英语词或能帮助辨认的法语词，只加粗确实同源的部分，附中文义和 [英] / [法]。无把握的读音、词源和同源词省略。

## 示例

Cette réforme ne ferait qu’[[entériner]] un déséquilibre déjà ancien.
{{entériner||entériner||**v. 正式确认、认可既成事实** \`ɑ̃.te.ʁi.ne\` donner un caractère officiel à une décision ou à une situation. Ici, la réforme reviendrait à consacrer un déséquilibre plutôt qu’à le corriger.}}

Il refusait de [[se prévaloir de]] son titre pour obtenir un passe-droit.
{{se prévaloir de||se prévaloir de||**v.pr. 援引……作为依据，凭借……谋求好处** \`sə pʁe.va.lwaʁ də\` faire valoir un droit, un statut ou un avantage en sa faveur. Ici, son titre servirait d’argument pour obtenir un traitement de faveur.}}

Face aux contraintes budgétaires, cette liberté de choix s’est révélée [[illusoire]].
{{illusoire||illusoire||**adj. 看似存在、实则落空的** \`i.ly.zwaʁ\` qui semble réel ou possible, mais ne se vérifie pas en pratique. Ici, la liberté existe sur le papier, mais le budget empêche de choisir librement.||源自晚期拉丁语 *illusorius*，与 *illusion* 同源||***illusor-*** → **illusor**y（虚幻的）[英]}}
`
