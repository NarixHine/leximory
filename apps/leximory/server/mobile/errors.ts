import { z } from 'zod'
import type { MobileErrorBody, MobileErrorCode } from '@repo/schema/mobile'
import { ExternalServiceError } from '../errors/external-service'

type Messages = Record<MessageLanguage, string>
type MessageLanguage = 'zh-Hans' | 'ja' | 'en'

const failures = {
    purchase_account_mismatch: {
        status: 409,
        message: {
            'zh-Hans': '此订阅属于另一个 Leximory 账号，请登录购买时使用的账号后恢复。',
            en: 'This subscription belongs to another Leximory account. Sign in with the account you bought it with, then restore.',
            ja: 'このサブスクリプションは別のLeximoryアカウントのものです。購入時のアカウントにサインインしてから復元してください。',
        },
        retryable: false,
    },
    reauthentication_required: {
        status: 401,
        message: {
            'zh-Hans': '请重新验证身份后删除账号。',
            en: 'Verify your identity again to delete your account.',
            ja: 'アカウントを削除するには、もう一度本人確認をしてください。',
        },
        retryable: false,
    },
    unauthenticated: {
        status: 401,
        message: { 'zh-Hans': '请登录后继续。', en: 'Sign in to continue.', ja: 'サインインして続けてください。' },
        retryable: false,
    },
    inaccessible: {
        status: 404,
        message: {
            'zh-Hans': '此内容暂不可用。',
            en: "This isn't available right now.",
            ja: 'この内容は現在利用できません。',
        },
        retryable: false,
    },
    invalid_input: {
        status: 400,
        message: {
            'zh-Hans': '请求无效，请重试。',
            en: "Couldn't process that. Try again.",
            ja: '処理できませんでした。もう一度お試しください。',
        },
        retryable: false,
    },
    stale_revision: {
        status: 409,
        message: {
            'zh-Hans': '文章已更新，请重新打开。',
            en: 'The article has changed. Open it again.',
            ja: '記事が更新されました。開き直してください。',
        },
        retryable: false,
    },
    quota_exceeded: {
        status: 429,
        message: {
            'zh-Hans': '本期 AI 额度已用完。',
            en: "You've used this period's AI allowance.",
            ja: '今期のAI利用枠を使い切りました。',
        },
        retryable: false,
    },
    ebook_subscription_required: {
        status: 403,
        message: {
            'zh-Hans': '免费方案电子书最大 4.5 MB',
            en: 'Ebooks on the free plan can be up to 4.5 MB',
            ja: '無料プランの電子書籍は4.5MBまでです',
        },
        retryable: false,
    },
    ebook_file_too_large: {
        status: 413,
        message: { 'zh-Hans': '电子书超过上限 15 MB', en: 'Ebooks can be up to 15 MB', ja: '電子書籍の上限は15MBです' },
        retryable: false,
    },
    ebook_upload_limit: {
        status: 429,
        message: { 'zh-Hans': '请稍后重试', en: 'Try again later', ja: 'しばらくしてからもう一度お試しください' },
        retryable: false,
    },
    unsupported_format: {
        status: 422,
        message: {
            'zh-Hans': 'iOS 版暂不支持此格式。',
            en: "Leximory for iOS doesn't support this format yet.",
            ja: 'iOS版はこの形式にまだ対応していません。',
        },
        retryable: false,
    },
    language_unresolved: {
        status: 422,
        message: {
            'zh-Hans': '暂时无法识别这段文字的语言，请选择更完整的词句后重试。',
            en: "Can't tell which language this is. Select a fuller phrase and try again.",
            ja: 'このテキストの言語を判別できません。もう少し長い語句を選んでもう一度お試しください。',
        },
        retryable: false,
    },
    service_unavailable: {
        status: 503,
        message: {
            'zh-Hans': '服务暂时不可用，请稍后重试。',
            en: "Leximory isn't available right now. Try again later.",
            ja: 'Leximoryは現在利用できません。しばらくしてからもう一度お試しください。',
        },
        retryable: true,
    },
} satisfies Record<MobileErrorCode, { status: number; message: Messages; retryable: boolean }>

/**
 * Picks the language of the fallback `message` from `Accept-Language`. Builds before the Japanese and English
 * release bundled only Simplified Chinese, so their requests and anything unrecognized keep Chinese.
 */
export function messageLanguage(request?: Request): MessageLanguage {
    const header = request?.headers.get('Accept-Language')
    if (!header) return 'zh-Hans'
    const ranked = header
        .split(',')
        .map((part, index) => {
            const [tag = '', ...parameters] = part.trim().split(';')
            const quality = parameters.map((p) => p.trim()).find((p) => p.startsWith('q='))
            return { tag: tag.toLowerCase(), quality: quality ? Number(quality.slice(2)) : 1, index }
        })
        .filter(({ tag, quality }) => tag && quality > 0)
        .sort((a, b) => b.quality - a.quality || a.index - b.index)
    for (const { tag } of ranked) {
        const primary = tag.split('-')[0]
        if (primary === 'zh') return 'zh-Hans'
        if (primary === 'ja') return 'ja'
        if (primary === 'en') return 'en'
    }
    return 'zh-Hans'
}

export class MobileError extends Error {
    constructor(
        readonly code: MobileErrorCode,
        private readonly options?: ErrorOptions & { retryable?: boolean },
    ) {
        super(failures[code].message['zh-Hans'], options)
        this.name = 'MobileError'
    }
    get status(): number {
        return failures[this.code].status
    }
    get body(): MobileErrorBody {
        return this.bodyIn('zh-Hans')
    }
    bodyIn(language: MessageLanguage): MobileErrorBody {
        const { message, retryable } = failures[this.code]
        return {
            error: { code: this.code, message: message[language], retryable: this.options?.retryable ?? retryable },
        }
    }
}

type MobileDependencyStep =
    | 'account.initialize'
    | 'article.lookup'
    | 'article.persist'
    | 'article.confirm'
    | 'ebook.lookup'
    | 'ebook.upload'
    | 'ebook.publish'
    | 'ebook.staging.bucket'
    | 'ebook.staging.stat'
    | 'ebook.staging.sign'
    | 'ebook.staging.download'
    | 'annotation.quota'
    | 'annotation.enqueue'
    | 'screen.selection'
    | 'screen.language'
    | 'screen.definition'
    | 'screen.save'
export class MobileDependencyError extends MobileError {
    constructor(
        readonly step: MobileDependencyStep,
        cause: unknown,
    ) {
        super(cause instanceof MobileError ? cause.code : 'service_unavailable', {
            cause,
            ...(cause instanceof ExternalServiceError ? { retryable: cause.retryable } : {}),
        })
    }
}

export async function mobileDependency<T>(step: MobileDependencyStep, operation: () => PromiseLike<T>): Promise<T> {
    try {
        return await operation()
    } catch (error) {
        throw new MobileDependencyError(step, error)
    }
}

export function mobileErrorResponse(error: unknown, request?: Request): Response {
    const failure =
        error instanceof MobileError
            ? error
            : new MobileError(error instanceof z.ZodError ? 'invalid_input' : 'service_unavailable')
    return Response.json(failure.bodyIn(messageLanguage(request)), {
        status: failure.status,
        headers: {
            'Cache-Control': 'private, no-store',
            ...(failure.code === 'unauthenticated' ? { 'WWW-Authenticate': 'Bearer' } : {}),
        },
    })
}

export function mobileErrorFromStatus(status: number): MobileError {
    switch (status) {
        case 400:
            return new MobileError('invalid_input')
        case 401:
            return new MobileError('unauthenticated')
        case 403:
        case 404:
            return new MobileError('inaccessible')
        case 409:
            return new MobileError('stale_revision')
        case 422:
            return new MobileError('unsupported_format')
        case 429:
            return new MobileError('quota_exceeded')
        default:
            return new MobileError('service_unavailable')
    }
}
