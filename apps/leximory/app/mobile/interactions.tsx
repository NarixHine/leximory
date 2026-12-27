'use client'

import { useEffect, useRef } from 'react'

export function Demo() {
    const video = useRef<HTMLVideoElement>(null)
    useEffect(() => {
        const movie = video.current!
        const reduced = matchMedia('(prefers-reduced-motion: reduce)')
        let visible = false
        function update() {
            if (!visible || reduced.matches) {
                movie.pause()
            } else if (!movie.ended) {
                void movie.play().catch(() => {})
            }
        }
        const observer = new IntersectionObserver(
            ([entry]) => {
                visible = entry.intersectionRatio >= 0.45
                update()
            },
            { threshold: 0.45 },
        )
        observer.observe(movie)
        reduced.addEventListener('change', update)
        return () => {
            movie.pause()
            observer.disconnect()
            reduced.removeEventListener('change', update)
        }
    }, [])
    return (
        <video
            ref={video}
            muted
            playsInline
            preload="none"
            aria-label="在外刊中选中 territorial，查看释义、例句和语源"
            poster="/ios/intro/lookup.webp"
            src="/ios/intro/lookup.mp4"
        />
    )
}
