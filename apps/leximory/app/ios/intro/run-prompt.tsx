'use client'

import { useRef, useState } from 'react'
import { PiCheck, PiCopy } from 'react-icons/pi'
import styles from './intro.module.css'

const instructions = `请从 https://github.com/NarixHine/leximory 获取源码，在 Mac 上用 Xcode 26 或更高版本将 apps/leximory-ios 跑在 iPad 模拟器上，连接 https://leximory.com 正式后端。

从 https://leximory.com/ios/intro 的「运行说明」下载 Connection.json，放到 apps/leximory-ios/App/Resources/ 下。进入 apps/leximory-ios，执行 bash scripts/generate-project.sh，构建并启动 Leximory scheme。不要运行 configure-local.py，也不要添加任何 fixture 启动参数。

启动后交给我登录。我会保存生词、提交译文，再重启应用核对学习记录。`

export function RunPrompt() {
    const text = useRef<HTMLPreElement>(null)
    const [status, setStatus] = useState<'ready' | 'copied' | 'selected'>('ready')

    async function copy() {
        try {
            await navigator.clipboard.writeText(instructions)
            setStatus('copied')
        } catch {
            if (text.current) {
                text.current.closest('details')?.setAttribute('open', '')
                window.getSelection()?.selectAllChildren(text.current)
                setStatus('selected')
            }
        }
    }

    return (
        <div className={styles.instructions}>
            <button type="button" onClick={copy} aria-label="复制运行 prompt" aria-live="polite">
                {status === 'copied' ? <PiCheck /> : <PiCopy />}
                {status === 'copied' ? '已复制' : status === 'selected' ? '已选中' : '复制'}
            </button>
            <details>
                <summary>查看运行 prompt</summary>
                <pre ref={text}>{instructions}</pre>
            </details>
        </div>
    )
}
