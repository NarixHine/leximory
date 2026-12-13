import type { Metadata } from 'next'
import Image from 'next/image'
import Link from 'next/link'
import { Afterword } from './afterword'
import { Recording } from './recording'
import styles from './intro.module.css'

export const metadata: Metadata = {
    title: '语言学地学语言',
    description: '一言以蔽之，Leximory Browser 是针对围绕阅读展开的语言学习流程设计的多合一浏览器。',
}

function Note({ n }: { n: number }) {
    return (
        <sup id={`ref-${n}`}>
            <a href={`#note-${n}`} aria-label={`脚注 ${n}`} role="doc-noteref">
                {n}
            </a>
        </sup>
    )
}

export default function Intro() {
    return (
        <main className="overflow-x-clip px-5 pb-24 sm:pt-10">
            <article className={`${styles.article} font-formal`}>
                <header className={styles.cover}>
                    <div className="text-xl font-bold tracking-widest">语言学地学语言</div>
                    <h1 className="italic font-fancy">Leximory Browser</h1>
                </header>

                <aside className={styles.award}>
                    <b>Responsible AI Disclosure</b>
                    <br></br>
                    本文写作中用到 AI 的部分是：「附录」中的项目信息以及运行 prompt。
                </aside>

                <h2>前言</h2>
                <p>
                    一言以蔽之，Leximory Browser 是<strong>针对围绕阅读展开的语言学习流程设计的多合一浏览器</strong>
                    。它既是一个<strong>文库</strong>，也是一个<strong>词库</strong>
                    ，二者是用户在学习过程中自主导入、保存、充实的。Leximory Browser
                    的主要特点是支持导入网页文本和&nbsp;<code>.pdf</code>/<code>.epub</code>
                    &nbsp;电子书等阅读资料、在每一阅读环境中整合智能语境化查词功能、生词录入词汇本及每日生词翻译复习。
                </p>

                <p>
                    制作 Leximory Browser
                    的初衷是希望对通行的背诵词汇手册为主轴的语言学习方式有所纠偏，因为根据语言学理论和实践，大量的语料输入可以自然地且稳固地促进语感培养和词汇积累，而背诵考纲的过程留下的对语汇的印象终究是粗浅的。本应用的主要任务是促进阅读语料的过程，次要任务是通过必要的复习手段巩固学习成果。
                </p>

                <p>
                    在此简述 Leximory 的开发史。三年前，我开发了初版
                    Leximory，围绕阅读展开的方针与当今类同，但是学习流程和产品架构的方式迥异。由于彼时 AI Agent
                    技术尚未出现，而高一的我时间与能力有限，采用了以 Next.js 为框架、TypeScript 为全栈语言、Supabase
                    为后端的高 DX 技术栈开发初版 Web 应用，几乎全部是<strong>手写</strong>的。
                </p>

                <p>
                    持续迭代两年有余后，随着 Web 版本渐不能满足自身语言学习的需要，加之今年——尤其是本学期以来——AI Agent
                    的能力飞速增长，我于本学期吸取搭建 Leximory 的经验与教训、借助 Codex 和 Claude Code 从零制作了专为
                    iPhone 和 iPad 设计的 Leximory
                    Browser（本项目），并采取了从产品设计的角度而言新用户更易上手的“浏览器”这一 mental model。新技术栈为
                    Swift 前端、TypeScript + Next.js + Supabase 后端，
                    <Note n={1} />
                    次要技术此不赘。
                </p>

                <p>
                    需要说明的是，由于本项目运行门槛较高（需要 Mac 和 Xcode
                    和其他潜在的配置），我无法确保可以助教的电脑上构建，只能提供详尽的介绍，带来无需亲自上手也可获取的基本了解。相信助教的
                    Agent 足够强大，可以自己想出运行的办法。当然，我也可以在课上演示 Live Demo，这是非常欢迎的！
                </p>

                <p>下文介绍 Leximory Browser 的<strong>冰山一角</strong>。</p>

                <aside className={styles.award}>
                    本项目的前世 Web 版 Leximory 曾于 2024 年获 PCXI Hackathon 第二名。
                </aside>

                <h2>猫忆浏览器 Leximory Browser</h2>

                <p>
                    大量阅读是外语水平的基石，而 Leximory Browser
                    成为你阅读所有外语材料的入口。无论是在线外刊阅读、国外论坛冲浪，还是阅读学术材料或电子书，你都可以轻而易举地通过
                    Leximory 阅读它们。
                </p>

                <figure>
                    <Image
                        src="/ios/intro/home-landscape.webp"
                        width={2000}
                        height={1343}
                        unoptimized
                        alt="iPad 横屏首页，固定了《纽约时报》、The DESK 和北大教学网，右侧是最近读过的材料"
                    />
                </figure>

                <p>
                    无论你在 Leximory 里打开什么，都可以享受 <strong>“猫忆查”——词汇的智能语境化注释</strong>。
                </p>

                <p>
                    传统词汇查询通过词典匹配实现，不仅需要学习者自己翻找义项，而且许多词语的活用引申义未被主流词典收录，难以为汉语文化背景的学习者所理解。给出词组乃至短句在文中的含义也无法做到的。
                    <Note n={2} />
                    另外，iOS 自带词典功能无查询记录或复习功能。
                </p>

                <p>
                    而猫忆查通过 AI 实现词语、短语、句子的语境化释义，并且将字典的复杂条目简化为对外语学习最有帮助的：
                </p>
                <ul>
                    <li>中英释义</li>
                    <li>音标</li>
                    <li>例句</li>
                    <li>帮助学习者融会贯通的语源及同源词</li>
                </ul>
                <p>只需要选中一个词、点击猫忆查即可。点击保存按钮即可留待复习。</p>

                <figure>
                    <Recording
                        name="lookup"
                        height={1584}
                        alt="在《纽约时报》网页中选中 territorial，点击猫忆查，查看释义、例句、语源及同源词"
                    />
                </figure>

                <p>
                    有些网页生词较多，Leximory Browser 让你可以将这种网页存入文库后让 AI 先<strong>预注释</strong>
                    所有较难的词。
                    <Note n={3} />
                    然后只需点击一下即可弹出已注释词语的意思。
                </p>

                <figure>
                    <Image
                        src="/ios/intro/mea-culpa.webp"
                        width={2000}
                        height={1336}
                        alt="外刊文章中已预注释的词语下有细线，点开 mea culpa 显示释义、拉丁语语源及同源词"
                    />
                </figure>

                <p>
                    如果你有手写笔的话，这一查词过程的交互更加简单。只需点击或划过你想查询的词汇即可。我力求设计最简单流畅的交互方式。
                </p>

                <figure>
                    <Recording
                        name="pencil"
                        height={1582}
                        alt="用 Apple Pencil 在网页上圈选 apprehended 和 responsible for，分别查词和短语"
                    />
                </figure>

                <p>
                    对于常和外文文献打交道的大学生来说，更常见的是阅读 PDF。可以在主页导入电子书，也可以在 Leximory
                    Browser 中访问返回 PDF 的 URL 后一键保存。例如，在 Leximory Browser 中访问北大教学网，点击教学材料
                    PDF，然后按右下角即可。
                </p>

                <p>
                    电子书阅读器不仅同样内置了<strong>猫忆查</strong>
                    ，还提供荧光笔和做笔记功能，力求使知识汲取和语言学习合二为一。
                </p>

                <figure>
                    <Image
                        src="/ios/intro/pdf.webp"
                        width={2000}
                        height={1336}
                        alt="PDF 页边的手写笔记、蓝绿两色荧光笔标记和 copious 的语境化注释"
                    />
                </figure>

                <p>
                    由于词汇查询通过 AI 实现的缘故，Leximory Browser
                    轻松支持多语言，并为对英语、法语、日语、文言文作了优化。
                </p>

                <figure>
                    <Image
                        src="/ios/intro/heike.webp"
                        width={2000}
                        height={1336}
                        alt="竖排日文电子书《平家物语》中选中「さしたる」，弹出词性、读法及中日释义"
                    />
                </figure>

                <div className={styles.timeline}>
                    <figure>
                        <Image
                            src="/ios/intro/timeline.webp"
                            width={921}
                            height={1854}
                            alt="每日复习时间线按日期列出保存的词汇和复习进度"
                        />
                    </figure>

                    <div>
                        <p>
                            所有保存的单词都记录在案。除了每日复习页面里的时间轴以外，Leximory Browser
                            主页的热力图也记录着你的学习足迹。
                        </p>

                        <p>
                            <strong>每日复习</strong>的形式是，每天，AI
                            会针对你所学习的单词出几道中译外的练习和一篇随笔。
                        </p>
                        <p>提交翻译之后会有检查和修改建议，点一下即可查看。</p>
                    </div>
                </div>
                <figure>
                    <Recording
                        name="review"
                        height={1576}
                        alt="选择 abrogate，输入译文并提交，点开润色建议，再回看 matrix 的译文"
                    />
                    <figcaption>部分内容加速</figcaption>
                </figure>
                <Afterword />

                <section className={styles.notes} aria-label="脚注" role="doc-endnotes">
                    <ol>
                        <li id="note-1">
                            Supabase 这一技术选型在2024年当时来看是合理的，但是今日若让我重新开发我会选择 Postgres/MySQL
                            + Better Auth + S3-compatible Storage。使用 Next.js 部署 API 端点只是因为现有 Web 端仍在使用
                            Next.js。已有的前后段交互通过 Server Action 实现，必须为 native 端全部重写。
                            <a href="#ref-1" aria-label="返回脚注 1 的引用处">
                                ↩
                            </a>
                        </li>
                        <li id="note-2">
                            对日语等语言，词典查询就更不足了。由于日语屈折变化的特殊性，词典匹配算法无法很好地实现，常常出现在真实语境中查询词汇返回无匹配的情况。
                            <a href="#ref-2" aria-label="返回脚注 2 的引用处">
                                ↩
                            </a>
                        </li>
                        <li id="note-3">
                            Leximory Browser 有词汇量检测功能，会根据这一信息调整注解对象。
                            <a href="#ref-3" aria-label="返回脚注 3 的引用处">
                                ↩
                            </a>
                        </li>
                    </ol>
                </section>
                <footer className="mt-16 text-center text-base italic">
                    <Link href="https://github.com/NarixHine/">by @NarixHine on GitHub</Link>
                </footer>
            </article>
        </main>
    )
}
