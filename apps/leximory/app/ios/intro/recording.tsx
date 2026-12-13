'use client'

import { useEffect, useRef, useState } from 'react'
import { PiPauseFill, PiPlayFill } from 'react-icons/pi'
import styles from './intro.module.css'

function play(video: HTMLVideoElement) {
    void video.play().catch(() => {
        // The play button stays available if the browser blocks autoplay.
    })
}

export function Recording({
    name,
    height,
    alt,
}: {
    name: 'lookup' | 'pencil' | 'review'
    height: number
    alt: string
}) {
    const ref = useRef<HTMLVideoElement>(null)

    const [playing, setPlaying] = useState(false)

    useEffect(() => {
        const video = ref.current
        if (!video || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return

        const observer = new IntersectionObserver(
            ([entry]) => {
                if (!entry?.isIntersecting) return
                observer.disconnect()
                if (video.currentTime === 0) play(video)
            },
            { threshold: 0.5 },
        )
        observer.observe(video)
        return () => observer.disconnect()
    }, [])

    return (
        <div className={styles.recording}>
            <video
                ref={ref}
                width={2360}
                height={height}
                muted
                playsInline
                onPlay={() => setPlaying(true)}
                onPause={() => setPlaying(false)}
                onEnded={() => setPlaying(false)}
                preload="none"
                src={`/ios/intro/${name}.mp4`}
                poster={`/ios/intro/${name}.webp`}
                aria-label={alt}
            />
            <button
                type="button"
                className={styles.toggle}
                aria-label={playing ? '暂停视频' : '播放视频'}
                onClick={() => {
                    const video = ref.current
                    if (!video) return
                    if (video.paused) play(video)
                    else video.pause()
                }}
            >
                <span className={styles.control} aria-hidden="true">
                    {playing ? <PiPauseFill /> : <PiPlayFill />}
                </span>
            </button>
        </div>
    )
}
