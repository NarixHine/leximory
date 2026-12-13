import type { Metadata } from 'next'
import Image from 'next/image'
import Link from 'next/link'
import { Recording } from './recording'
import styles from './intro.module.css'

export const metadata: Metadata = {
    title: '我在 iPad 上读些什么？',
    description: '从地铁上读的半篇外刊，到教学网上的参考文献，再到最近为考二外读的日文书。聊聊我自己怎么用 Leximory。',
}

export default function Intro() {
    return (
        <main className="overflow-x-clip px-5 pb-24 sm:pt-10">
            <article className={`${styles.article} font-formal`}>
                <header className={styles.cover}>
                    <div className="font-fancy text-xl italic tracking-wide">Leximory for iOS</div>
                    <h1>我在 iPad 上读些什么？</h1>
                </header>
                <p>
                    我读外刊、杂志，一篇文章往往要读两趟。上学路上在地铁里读一半，到教室，离上课还有几分钟，再把剩下的读完。
                </p>
                <figure>
                    <Image
                        src="/ios/intro/home-landscape.webp"
                        width={1210}
                        height={834}
                        loading="eager"
                        unoptimized
                        alt="iPad 首页的「继续浏览」列出最近读过的文章和书"
                    />
                    <figcaption>iPad 首页。读到一半的文章都在「继续浏览」里。</figcaption>
                </figure>
                <p>
                    所以我很喜欢 Leximory 的<strong>预注释</strong>
                    。头天晚上翻到一篇想读的文章，在网页上选「导入并预注释全文」。第二天上地铁，生词底下就多了一道细线，点一下，释义就在手边。
                </p>
                <p>没画线的，选中，点「猫忆查」。</p>
                <figure>
                    <Recording name="notice" width={900} height={510} alt="点开 notice 的预注释" />
                    <figcaption>
                        点一下 <i>notice</i>，再点一下空白处，接着读。
                    </figcaption>
                </figure>
                <p>
                    做 Leximory
                    有一点好处，我自己天天用。一个词要长按多久，释义弹出来会不会挡住原句，起初觉得无关紧要的事，读上几页，便很难不去计较了。
                </p>

                <h2>教学网上的三十页 PDF</h2>
                <figure className={styles.books}>
                    <Recording
                        name="shelfmove"
                        width={480}
                        height={690}
                        alt="从我的书签进入 Field notes 文件夹，找到电子书"
                    />
                    <figcaption>iPhone · 我的书签</figcaption>
                </figure>
                <p>老师说「有兴趣的同学可以读一读」，我一般是很有兴趣的。下载下来一看，三十几页，英文，双栏。</p>
                <p>
                    从教学网下载后，在共享菜单里选 Leximory。存在「文件」里的 PDF 和
                    EPUB，也可以从首页的「打开电子书」导入。
                </p>
                <p>
                    读论文，我会拿荧光笔标出作者给概念下的定义。读到后面，觉得他好像偷偷换了个意思，就在 PDF
                    页边写一句「跟第 3 页说的是一回事吗？」
                </p>
                <figure>
                    <Recording
                        name="marker"
                        width={1008}
                        height={278}
                        alt="长按 PDF 里的 walked，点荧光笔，选中的词被标成粉色"
                    />
                    <figcaption>选中文字，点「荧光笔」。手写笔记用右上角的笔尖。</figcaption>
                </figure>
                <p>
                    几百页的书倒不必等它全部注完。打开「设定」里的「电子书预注释」，我读这一段，Leximory
                    就先读后面几段。
                </p>

                <h2>在纸上，我会把这个词圈起来</h2>
                <blockquote lang="en">
                    We walked along the{' '}
                    <span className={styles.circle}>
                        bank
                        <svg aria-hidden="true" viewBox="0 0 100 56" preserveAspectRatio="none">
                            <path d="M79 8 C55 -1 3 8 4 31 S89 61 96 29 Q100 5 64 5" />
                        </svg>
                    </span>
                    .
                </blockquote>
                <p>以前圈起来，是提醒自己待会儿查。后来想，既然我都圈给你看了，何不现在就查给我？</p>
                <p>
                    这就是 iPad 上的<strong>圈选查词</strong>。拿 Apple Pencil
                    圈一个词，或沿着一串词画道线，猫忆查就会连同上下文一起读。网页、文章、EPUB 和能选中文字的 PDF
                    都可以。
                </p>
                <figure>
                    <Image src="/ios/intro/bank.webp" width={834} height={252} alt="PDF 里的 bank 在这句话中指河岸" />
                    <figcaption>
                        同一句话，用手指点开 <i>bank</i> 的预注释。
                    </figcaption>
                </figure>
                <p>我尤其喜欢拿它查那种每个词都认得、合起来却读不懂的句子。连该查哪个词都说不清，索性把整截圈给 AI。</p>

                <h2>最近在准备考二外</h2>
                <div className={styles.japanese}>
                    <div>
                        <p>
                            因为学术发展的缘故，最近我又捡起了日语。以前介绍
                            Leximory，老拿英语举例，竟很容易让人以为我做了本英文字典。
                        </p>
                        <p>
                            日文书可以照原样竖着读。譬如《雨の庭》开头这一句，汉字我都认得，想查的偏偏是{' '}
                            <strong lang="ja">聞きながら</strong>。
                        </p>
                        <p lang="ja">雨の音を聞きながら、静かに本を開いた。</p>
                        <p>一边听着雨声，一边静静地翻开书。</p>
                    </div>
                    <Image src="/ios/intro/rain.webp" width={232} height={1008} alt="日文 EPUB《雨の庭》竖排原文" />
                </div>
                <p>换一门语言，给它另建个文件夹就好。读书、查词、复习，还是这一套。</p>

                <h2>「这个词，我查过！」</h2>
                <p>有时甚至记得在哪一页，左边还是右边。至于什么意思，忘了。</p>
                <figure>
                    <Image
                        src="/ios/intro/daily.webp"
                        width={834}
                        height={420}
                        alt="每日复习时间线按日期列出保存的词和复习进度"
                    />
                    <figcaption>首页 → 每日复习。按日期翻看存过的词。</figcaption>
                </figure>
                <p>于是做了「每日复习」。昨天查过的词，今天换个句子，自己用一遍。</p>
                <figure>
                    <Recording name="play" width={720} height={664} alt="选中 discover，小白猫跑过来，出现翻译练习" />
                    <figcaption>
                        点 <i>discover</i>，小白猫跑过来，出了一道翻译题。
                    </figcaption>
                </figure>
                <p>
                    「我们在河边发现了一个安静的地方。」我顺手就写了 <i>We find …</i>
                </p>
                <figure>
                    <Recording
                        name="answer"
                        width={800}
                        height={198}
                        alt="在翻译框中输入 We find a quiet place by the river. 并提交"
                    />
                    <figcaption>写完，提交。</figcaption>
                </figure>
                <figure>
                    <Recording
                        name="feedback"
                        width={900}
                        height={428}
                        alt="点开译文中的 We find，查看 AI 的润色建议 We found 和参考译文"
                    />
                    <figcaption>点开标记的地方，看 AI 给的「润色建议」。</figcaption>
                </figure>
                <p>
                    时态漏了，<i>find</i> 得改成 <i>found</i>。再看一眼参考译文，
                    <i>We discovered a quiet place by the river.</i>
                </p>
                <p>
                    好嘛，专程来复习 <i>discover</i>，还是把它绕过去了。
                </p>
                <footer className="mt-16 text-center text-base italic">
                    <Link href="/">Leximory</Link>
                </footer>
            </article>
        </main>
    )
}
