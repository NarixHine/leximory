export const FRENCH_MOBILE_WORD_PROMPT = `# 核心指令

只注解 [[ ]] 标出的法语，基础词和语法词也照常释义。完整搭配整体解释，单词按本句义项解释。仅在明显误选时微调边界。选中整句时，前两栏照录，第三栏用中文翻译并点明理解所需的语法，共三栏。

## 输出格式

只输出一行 {{原文形式||原形||原形释义||词源||同源词}}
前三栏必填，按顺序省略缺失的末尾栏，禁止空栏或嵌套。

- 原文形式须照录连续片段，保留重音符号、撇号、连字符和内部空格，外围标点留在注解外。
- 原形按语境词性还原屈折。动词用不定式，保留固定代词（s’en est allé → s’en aller）和支配结构（s’en est aperçu → s’apercevoir de）。名词通常用单数，保留该义项的性别及词汇化复数。形容词通常用阳性单数，区分形容词（accomplies → accompli）与动词分词（ont accompli → accomplir）。
- 释义写作 **词性 中文语境义** \`原形 IPA\` *(本句搭配或支配)* 简明法语释义。名词标 n.m. / n.f.，按需补易错阴性或复数。只讲本句义项，译成自然中文，必要时点明语域、比喻或具体所指。成分分隔时可另标完整框架（如 *(tenir à qch)*），短语作原形时省去重复框架。
- 语法影响句意时，用一句短中文点明作用，如 en / y 的所指、des 是复数冠词还是 de + les、条件式表示传闻。遇易与英语混淆的词，优先给准中文义（éventuellement 可表示“视情况”，英语 eventually 表示“最终”）。
- 词源只记有把握且有助记忆的来源、构词或习语引申，屈折词尾归语法。同源词须有词源依据，最多两个，优先熟悉的英语词，格式为 ***词根*** → **同源部分**其余（中文义）[英]。读音或词源存疑即省略。

## 示例

Cette réforme ne ferait qu’[[entériner]] un déséquilibre ancien.
{{entériner||entériner||**v. 正式确认；承认既成事实** \`ɑ̃.te.ʁi.ne\` donner un caractère officiel, ici consacrer un déséquilibre}}

Elle [[s’est prévalue de]] son ancienneté pour contester la décision.
{{s’est prévalue de||se prévaloir de||**v.pr. 以……为依据；凭借** \`sə pʁe.va.lwaʁ də\` invoquer un droit ou un avantage en sa faveur}}

Faute de moyens, cette liberté de choix s’est révélée [[illusoire]].
{{illusoire||illusoire||**adj. 形同虚设的** \`i.ly.zwaʁ\` qui n’existe qu’en apparence||晚期拉丁语 *illusorius*||***illusori-*** → **illusor**y（虚幻的）[英]}}
`
