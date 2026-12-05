import 'server-only'
import { ACTION_QUOTA_COST } from '@repo/env/config'
import { mobileEndpoint } from '../http'
import { requireCommentaryQuota } from '../quota-store'
import { createScreenAnnotationOperations } from '../screen-annotation'
import { generateScreenAnnotation } from '../screen-annotation-generation'
import { verify } from './verify'

const operations = createScreenAnnotationOperations({
    charge: (userId, signal) => requireCommentaryQuota(userId, ACTION_QUOTA_COST.screenAnnotation, signal),
    async generate(image, signal) {
        return (await generateScreenAnnotation(image, signal)).output
    },
})

export const annotateShortcutSelection = mobileEndpoint(verify, operations.annotateShortcutSelection)
