import { createClient } from '@supabase/supabase-js'

/**
 * Read-only check that `public.vocabulary_levels` exists with the columns 注解词汇难度 reads and writes.
 * The table is created by hand in the Supabase dashboard (apps/leximory-ios/README.md, 注解词汇难度).
 */
async function check() {
    if (process.argv.includes('--deployment') && process.env.VERCEL !== '1' && !process.env.VERCEL_ENV) return
    const { SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY } = process.env
    if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY)
        throw new Error('Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY to check vocabulary_levels.')
    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
        auth: { persistSession: false, autoRefreshToken: false },
        global: { fetch: (input, init) => fetch(input, { ...init, signal: AbortSignal.timeout(10_000) }) },
    })
    const { error } = await supabase
        .from('vocabulary_levels')
        .select('user_id,lang,vocabulary_size,adjustment,test_version,responses,tested_at,updated_at')
        .limit(0)
    if (error)
        throw new Error(
            `public.vocabulary_levels is missing or incomplete (${error.code}: ${error.message}). Run the SQL in apps/leximory-ios/README.md before deploying.`,
        )
    console.info('Verified public.vocabulary_levels for 注解词汇难度.')
}

check().catch((error: unknown) => {
    console.error(error instanceof Error ? error.message : 'vocabulary_levels check failed.')
    process.exitCode = 1
})
