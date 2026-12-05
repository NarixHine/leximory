import 'server-only'
import { ACTION_QUOTA_COST } from '@repo/env/config'
import { mobileEndpoint } from '../http'
import { requireCommentaryQuota } from '../quota-store'
import { createScreenAnnotationOperations } from '../screen-annotation'
import { readScreenSelection } from '../screen-annotation-generation'
import { definitionServices } from '../definition-services'
import { verify } from './verify'

const operations = createScreenAnnotationOperations({
    charge: (userId, signal) => requireCommentaryQuota(userId, ACTION_QUOTA_COST.screenAnnotation, signal),
    readSelection: readScreenSelection,
    definitions: definitionServices,
})

export const annotateShortcutSelection = mobileEndpoint(verify, operations.annotateShortcutSelection, 60000)
