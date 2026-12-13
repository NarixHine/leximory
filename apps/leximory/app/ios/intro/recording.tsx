'use client'

import Image from 'next/image'
import { useState } from 'react'
import { PiPauseFill, PiPlayFill } from 'react-icons/pi'
import styles from './intro.module.css'

export function Recording({ name, alt, width, height }: { name: string; alt: string; width: number; height: number }) {
    const [playing, setPlaying] = useState<boolean>()
    const src = '/ios/intro/' + name
    return (
        <button
            type="button"
            className={styles.recording}
            onClick={() =>
                setPlaying((active) => !(active ?? !window.matchMedia('(prefers-reduced-motion: reduce)').matches))
            }
        >
            <picture>
                {playing === undefined && <source media="(prefers-reduced-motion: reduce)" srcSet={src + '.webp'} />}
                <Image
                    unoptimized
                    src={src + (playing === false ? '.webp' : '.gif')}
                    alt={alt}
                    width={width}
                    height={height}
                />
            </picture>
            <span className={styles.control}>
                {playing !== false && (
                    <span className={playing === undefined ? 'motion-reduce:hidden' : ''}>
                        <PiPauseFill />
                        <span className="sr-only">显示静帧</span>
                    </span>
                )}
                {playing !== true && (
                    <span className={playing === undefined ? 'motion-safe:hidden' : ''}>
                        <PiPlayFill />
                        <span className="sr-only">播放演示</span>
                    </span>
                )}
            </span>
        </button>
    )
}
