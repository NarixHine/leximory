import 'server-only'
import { DEEPSEEK_FLASH_MODEL } from '@/server/ai/config'

export const mobileNanoAI = {
    model: DEEPSEEK_FLASH_MODEL,
    reasoning: 'low',
    providerOptions: {},
} as const

export const mobileMiniAI = {
    ...mobileNanoAI,
    reasoning: 'medium',
} as const
