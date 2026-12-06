import 'server-only'
import { after } from 'next/server'
import { ACTION_QUOTA_COST } from '@repo/env/config'
import { mobileEndpoint } from '../http'
import { requireCommentaryQuota } from '../quota-store'
import { createScreenAnnotationOperations } from '../screen-annotation'
import { readScreenSelection } from '../screen-annotation-generation'
import { definitionServices } from '../definition-services'
import { shadowLibrary } from '../shadow-library'
import { verify } from './verify'

const operations = createScreenAnnotationOperations({
    charge: (userId, signal) => requireCommentaryQuota(userId, ACTION_QUOTA_COST.screenAnnotation, signal),
    readSelection: readScreenSelection,
    shadowLibrary,
    definitions: definitionServices,
    after,
})

export const annotateShortcutSelection = mobileEndpoint(verify, operations.annotateShortcutSelection, 60000)
