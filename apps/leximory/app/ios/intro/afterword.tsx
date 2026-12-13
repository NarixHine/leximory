import env, { IS_PROD } from '@repo/env'
import { RunPrompt } from './run-prompt'
import styles from './intro.module.css'

export function Afterword() {
    const connection = IS_PROD && new URL(env.NEXT_PUBLIC_LEXIMORY_URL).origin === 'https://leximory.com'
        ? JSON.stringify({
              apiURL: 'https://leximory.com',
              supabaseURL: env.NEXT_PUBLIC_SUPABASE_URL,
              anonKey: env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
          })
        : null

    return (
        <section className={styles.afterword} aria-labelledby="afterword">
            <h2 id="afterword">后记</h2>
            <p>一些 AI 的使用。我习惯英文 prompting。虽时而拼写语法有小问题，反正不影响 AI 的理解。</p>
            <details className={styles.example}>
                <summary>1. 字体系统重整</summary>
                <blockquote lang="en">
                    Do a major upgrade and overhaul of the typographical system of iOS Leximory. There should be three
                    families of font: one for ui copy (except for accentuation)/small, secondary caption; uses urbanist
                    &amp; 方润黑体 (download at{' '}
                    <a href="https://howsenliufangrun.pages.dev/#specimen">https://howsenliufangrun.pages.dev/#specimen</a>,
                    chinese + english + japanese) one for attractive copy like heading, the only loading copy on the screen,
                    etc.; uses jixiangsong &amp; garamond; one for body text: 寒蝉端黑宋 + garamond. align the typography of
                    english pre-annotated texts with current epub typography. annotation typography stays. you may need to
                    adjust existing styling (bold, etc.) based on the new system (whether the font should be used in this
                    styling). consistency is key, so first make rules that optimizes for elegance and legibility and
                    document them concisely in the DESIGN.md before you implement. you can always use iOS system apps like
                    settings as a good starting point. Avoid mixing sans &amp; serif from different languages in the same
                    family. If the design of an element post typographical overhaul needs adjustment, do it. Go for a
                    holistic redesign.
                </blockquote>
            </details>
            <details className={styles.example}>
                <summary>2. 个性化预注释词汇难度</summary>
                <blockquote lang="en">
                    iOS Leximory: build "个性化预注释词汇难度" feature. It is available in the settings to customize what
                    level of words should be annotated by giving the user a series of words to test their proficiency and
                    inject that into pre-annotation prompts. Make the UX &amp; UI as straightforward as possible (and
                    approachable, delightful). Use techniques like building anticipation because this might be perceived as
                    a time-consuming process that scares users off (try make it simple and reliable tho). It should be
                    available in English, French &amp; Japanese and users can retest at any time. Research existing flows by
                    renowned apps. Design intentionally in consistency with Leximory's design language and iOS guidelines.
                    Grill me on ambiguities.
                </blockquote>
            </details>
            <details className={styles.example}>
                <summary>… 迭代 prompt</summary>
                <blockquote lang="en">
                    i think your english example sentence is a bit funny because there are actually only 2 slots that make a
                    difference on the slider (similar problem for other languages maybe the para is just too short). Also
                    your wording is too absolute: you makes the annotation AI sound like a mindreader but actually it may
                    still annotate known words or miss unknown words. Also the english typography of example annotation
                    paragraph is inconsistent with existing ones. Also you should adjust the typeface of the explanation
                    under 测一测你的英语词汇量 which is verbose and at times nonsensical. also some japanese tests are
                    nonsensical. whats the difference between 仅仅的 &amp; 仅仅? Finally, double-check whether your
                    assessment of user proficiency and judgement whether to annotate a word based on that info is useful
                    (encompasses a relatively broad range of proficiency and directs AI in the right direction) &amp;
                    reliable (relatively accurately pinpoints proficiency). It does not have to be very precise, but it
                    should be a useful rather than counterproductive and/or sycophantic heuristic.
                </blockquote>
            </details>

        <h3>运行说明</h3>
        如前述，由于本项目运行门槛较高，我无法确保助教可以在本地跑。替代方案是我在课上展示 Live Demo。以下 prompt 可以丢给 agent，看看跑不跑得起来。
            <p className={styles.sources}>
                {connection && (
                    <a download="Connection.json" href={`data:application/json;charset=utf-8,${encodeURIComponent(connection)}`}>
                        Connection.json
                    </a>
                )}
            </p>
            <RunPrompt />

            <h3>项目说明</h3>
            <table>
                <tbody>
                    <tr>
                        <th scope="row">选题</th>
                        <td>供读外文的同学随文查词，复习时再试着把读到过的词用出来。</td>
                    </tr>
                    <tr>
                        <th scope="row">资料来源</th>
                        <td>读者导入网页、PDF 和 EPUB，自行选取要收入词库的词句。</td>
                    </tr>
                    <tr>
                        <th scope="row">测验题库</th>
                        <td>英、法、日语各 84 个真词，按词频分七档，便于按水平抽题、换题重测。</td>
                    </tr>
                    <tr>
                        <th scope="row">制作方法</th>
                        <td>SwiftUI 客户端通过 Next.js 提供的 TypeScript API 读写 Supabase 托管的 PostgreSQL。</td>
                    </tr>
                    <tr>
                        <th scope="row">词库</th>
                        <td><code>lexicon</code> 保存词条、语境释义、所属文库及入库时间。</td>
                    </tr>
                    <tr>
                        <th scope="row">浏览与搜索</th>
                        <td>从书签打开阅读材料，在网页或 PDF 中按关键词查找。</td>
                    </tr>
                    <tr>
                        <th scope="row">互动练习</th>
                        <td>选词查义并保存，在「每日复习」提交译文，点开标记查看修改建议。</td>
                    </tr>
                    <tr>
                        <th scope="row">学习记录</th>
                        <td><code>flashbacks</code> 按用户、日期、语言保存每题的目标词、译文和批改结果。重开后可接着做未答的题。</td>
                    </tr>
                    <tr>
                        <th scope="row">异常处理</th>
                        <td>译文为空时无法提交。网页加载失败可原地重试。</td>
                    </tr>
                    <tr>
                        <th scope="row">拓展功能</th>
                        <td>圈画查词、按词汇量预注释、自动出题与批改。首页热力图按日统计新增词条。</td>
                    </tr>
                    <tr>
                        <th scope="row">AI 辅助</th>
                        <td>Codex 和 Claude Code 参与界面设计、编码和测试。采用了三套字体搭配，另改了预注释的分级示例。</td>
                    </tr>
                    <tr>
                        <th scope="row">核查与修改</th>
                        <td>日语测验曾把「仅仅的」和「仅仅」列作两个选项。现已限制同题选项，避免释义用字重叠。</td>
                    </tr>
                    <tr>
                        <th scope="row">源码与运行</th>
                        <td><a href="https://github.com/NarixHine/leximory">GitHub</a> · Mac、Xcode 26 及以上、iPad 模拟器。连接 leximory.com，无需本地建库。</td>
                    </tr>
                </tbody>
            </table>
        </section>
    )
}
