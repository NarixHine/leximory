import type { Metadata } from 'next'
import Image from 'next/image'
import { FaApple } from 'react-icons/fa'
import { PiBookOpenTextDuotone, PiHighlighterDuotone, PiPencilLineDuotone } from 'react-icons/pi'
import { Demo } from './interactions'
import styles from './mobile.module.css'

const title = '猫忆浏览器 Leximory Browser'
const description = '在 iPhone 和 iPad 上读外刊、论文和原著。选中生词查看语境释义，再用保存的词练翻译、写随笔。'

export const metadata: Metadata = {
    title,
    description,
    openGraph: { title, description, images: ['/ios/intro/home-landscape.webp'] },
}

function Download() {
    return (
        <button disabled className={styles.download}>
            <FaApple aria-hidden />
            App Store 即将推出
        </button>
    )
}

const examples = [
    {
        name: 'mea-culpa',
        title: '提前标出网页里的生词',
        copy: '把文章存入文库，让猫忆先标出难词。读到画线的地方，点一下就能看释义。',
        alt: '外刊中 mea culpa 的释义和语源',
    },
    {
        name: 'pdf',
        title: '用 Apple Pencil 批注 PDF',
        copy: '用笔划过生词就能查。遇到重要的段落，可以用荧光笔标记，也可以直接在页边写笔记。',
        alt: 'PDF 里的手写笔记、荧光标记和 copious 的释义',
    },
]

export default function Mobile() {
    return (
        <main lang="zh-Hans" className={styles.page}>
            <header className={styles.hero}>
                <div className={styles.brand}>
                    <Image src="/mobile/icon.webp" alt="" width={36} height={36} unoptimized />
                    Leximory
                </div>
                <h1>
                    在阅读中学外语
                    <Image src="/mobile/reading.webp" alt="" width={200} height={200} priority unoptimized />
                </h1>
                <p>
                    用猫忆浏览器读外刊、论文和原著。
                    <br />
                    选中生词看释义，保存下来练翻译。
                </p>
                <Download />
            </header>
            <div className={styles.demo}>
                <Image
                    className={styles.homeScreen}
                    src="/ios/intro/home-landscape.webp"
                    alt="猫忆浏览器首页，显示常用网站、最近阅读和词汇足迹"
                    width={2000}
                    height={1343}
                    priority
                    unoptimized
                />
                <Image
                    className={styles.tabletFrame}
                    src="/mobile/ipad-air-purple.png"
                    alt=""
                    width={1450}
                    height={2000}
                    priority
                    unoptimized
                />
            </div>
            <section className={styles.reading}>
                <h2>
                    <PiHighlighterDuotone aria-hidden />
                    在原文里查词
                </h2>
                <p>
                    选中单词、短语或整句话，点「猫忆查」。
                    <br />
                    猫忆会结合上下文解释，还能给出读音、例句和语源。
                </p>
                <Demo />
                <h2 className={styles.formats}>
                    <PiBookOpenTextDuotone aria-hidden />
                    网页、PDF 和电子书都能读
                </h2>
                <div className={styles.examples}>
                    {examples.map(({ name, title, copy, alt }) => (
                        <article key={name}>
                            <Image src={`/ios/intro/${name}.webp`} width={2000} height={1336} alt={alt} unoptimized />
                            <h3>{title}</h3>
                            <p>{copy}</p>
                        </article>
                    ))}
                </div>
                <article className={styles.book}>
                    <div>
                        <h3>读竖排日文电子书</h3>
                        <p>导入 EPUB 版《平家物语》，选中「さしたる」，就能在原文旁边看到读法和中文释义。</p>
                        <p>猫忆查支持多种语言，尤其为英语、法语、日语和文言文做了优化。</p>
                    </div>
                    <Image
                        src="/ios/intro/heike.webp"
                        width={2000}
                        height={1336}
                        alt="竖排《平家物语》中的日语查词"
                        unoptimized
                    />
                </article>
            </section>
            <section className={styles.review}>
                <div className={styles.phone}>
                    <Image
                        className={styles.reviewScreen}
                        src="/ios/intro/timeline.webp"
                        alt="按日期整理的生词与复习进度"
                        width={921}
                        height={1854}
                        unoptimized
                    />
                    <Image
                        className={styles.phoneFrame}
                        src="/mobile/iphone-pro-max-deep-blue.png"
                        alt=""
                        width={980}
                        height={2000}
                        unoptimized
                    />
                </div>
                <div>
                    <h2>
                        <PiPencilLineDuotone aria-hidden />
                        用生词练翻译、写随笔
                    </h2>
                    <p>猫忆按日期整理你保存的生词。第二天打开「每日复习」，选一个词，试着用它把一句中文译成外语。</p>
                    <p>提交译文后，点开标记就能看到修改建议。练过几句，再用当天复习的词写一篇随笔。</p>
                </div>
            </section>
            <section className={styles.closing}>
                <Image src="/mobile/icon.webp" width={92} height={92} alt="" unoptimized />
                <h2>猫忆浏览器</h2>
                <p>适用于 iPhone 和 iPad</p>
                <Download />
            </section>
        </main>
    )
}
