export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
    // Allows to automatically instantiate createClient with right options
    // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
    __InternalSupabase: {
        PostgrestVersion: '12.2.12'
    }
    graphql_public: {
        Tables: {
            [_ in never]: never
        }
        Views: {
            [_ in never]: never
        }
        Functions: {
            graphql: {
                Args: {
                    extensions?: Json
                    operationName?: string
                    query?: string
                    variables?: Json
                }
                Returns: Json
            }
        }
        Enums: {
            [_ in never]: never
        }
        CompositeTypes: {
            [_ in never]: never
        }
    }
    public: {
        Tables: {
            apple_subscriptions: {
                Row: {
                    environment: string
                    original_transaction_id: string
                    signed_renewal_info: string | null
                    signed_transaction_info: string | null
                    status: number | null
                    user_id: string | null
                    verified_at: string
                    version: number
                }
                ComputedFields: never
                Insert: {
                    environment: string
                    original_transaction_id: string
                    signed_renewal_info?: string | null
                    signed_transaction_info?: string | null
                    status?: number | null
                    user_id?: string | null
                    verified_at?: string
                    version?: number
                }
                Update: {
                    environment?: string
                    original_transaction_id?: string
                    signed_renewal_info?: string | null
                    signed_transaction_info?: string | null
                    status?: number | null
                    user_id?: string | null
                    verified_at?: string
                    version?: number
                }
                Relationships: []
            }
            bookmarks: {
                Row: {
                    chapter: string | null
                    color: string
                    created_at: string
                    id: number
                    location: string | null
                    quote: string
                    text: string
                    uid: string
                }
                ComputedFields: never
                Insert: {
                    chapter?: string | null
                    color?: string
                    created_at: string
                    id?: number
                    location?: string | null
                    quote: string
                    text: string
                    uid: string
                }
                Update: {
                    chapter?: string | null
                    color?: string
                    created_at?: string
                    id?: number
                    location?: string | null
                    quote?: string
                    text?: string
                    uid?: string
                }
                Relationships: [
                    {
                        foreignKeyName: 'bookmarks_text_fkey'
                        columns: ['text']
                        isOneToOne: false
                        referencedRelation: 'texts'
                        referencedColumns: ['id']
                    },
                    {
                        foreignKeyName: 'bookmarks_uid_fkey'
                        columns: ['uid']
                        isOneToOne: false
                        referencedRelation: 'users'
                        referencedColumns: ['id']
                    },
                ]
            }
            browser_domain_rules: {
                Row: {
                    domain: string
                    library_id: string
                    user_id: string
                }
                ComputedFields: never
                Insert: {
                    domain: string
                    library_id: string
                    user_id: string
                }
                Update: {
                    domain?: string
                    library_id?: string
                    user_id?: string
                }
                Relationships: [
                    {
                        foreignKeyName: 'browser_domain_rules_library_id_fkey'
                        columns: ['library_id']
                        isOneToOne: false
                        referencedRelation: 'libraries'
                        referencedColumns: ['id']
                    },
                ]
            }
            browser_home_pins: {
                Row: {
                    created_at: string
                    deleted_at: string | null
                    destination: NonNullable<Json>
                    favicon_url: string | null
                    id: string
                    revision: string
                    sort_order: number
                    title: string
                    updated_at: string
                    user_id: string
                }
                ComputedFields: never
                Insert: {
                    created_at?: string
                    deleted_at?: string | null
                    destination: NonNullable<Json>
                    favicon_url?: string | null
                    id: string
                    revision?: string
                    sort_order?: number
                    title: string
                    updated_at?: string
                    user_id: string
                }
                Update: {
                    created_at?: string
                    deleted_at?: string | null
                    destination?: NonNullable<Json>
                    favicon_url?: string | null
                    id?: string
                    revision?: string
                    sort_order?: number
                    title?: string
                    updated_at?: string
                    user_id?: string
                }
                Relationships: []
            }
            dictations: {
                Row: {
                    content: NonNullable<Json>
                    created_at: string
                    id: number
                    paper: number
                }
                ComputedFields: never
                Insert: {
                    content: NonNullable<Json>
                    created_at?: string
                    id?: number
                    paper: number
                }
                Update: {
                    content?: NonNullable<Json>
                    created_at?: string
                    id?: number
                    paper?: number
                }
                Relationships: [
                    {
                        foreignKeyName: 'dictations_paper_fkey'
                        columns: ['paper']
                        isOneToOne: true
                        referencedRelation: 'papers'
                        referencedColumns: ['id']
                    },
                ]
            }
            ebook_preannotations: {
                Row: {
                    annotations: NonNullable<Json>
                    complete: boolean
                    created_at: string
                    id: string
                    location: string
                    source_text: string
                    source_version: string
                    text_id: string
                    updated_at: string
                    user_id: string
                }
                ComputedFields: never
                Insert: {
                    annotations?: NonNullable<Json>
                    complete?: boolean
                    created_at?: string
                    id: string
                    location: string
                    source_text: string
                    source_version: string
                    text_id: string
                    updated_at?: string
                    user_id: string
                }
                Update: {
                    annotations?: NonNullable<Json>
                    complete?: boolean
                    created_at?: string
                    id?: string
                    location?: string
                    source_text?: string
                    source_version?: string
                    text_id?: string
                    updated_at?: string
                    user_id?: string
                }
                Relationships: [
                    {
                        foreignKeyName: 'ebook_preannotations_text_id_fkey'
                        columns: ['text_id']
                        isOneToOne: false
                        referencedRelation: 'texts'
                        referencedColumns: ['id']
                    },
                ]
            }
            flashbacks: {
                Row: {
                    conversation: Json | null
                    created_at: string
                    date: string
                    id: number
                    lang: string
                    story: string | null
                    translations: Json | null
                    user: string | null
                }
                ComputedFields: never
                Insert: {
                    conversation?: Json | null
                    created_at?: string
                    date: string
                    id?: number
                    lang: string
                    story?: string | null
                    translations?: Json | null
                    user?: string | null
                }
                Update: {
                    conversation?: Json | null
                    created_at?: string
                    date?: string
                    id?: number
                    lang?: string
                    story?: string | null
                    translations?: Json | null
                    user?: string | null
                }
                Relationships: [
                    {
                        foreignKeyName: 'flashbacks_user_fkey'
                        columns: ['user']
                        isOneToOne: false
                        referencedRelation: 'users'
                        referencedColumns: ['id']
                    },
                ]
            }
            lexicon: {
                Row: {
                    created_at: string | null
                    id: string
                    lib: string | null
                    updated_at: string | null
                    word: string
                }
                ComputedFields: never
                Insert: {
                    created_at?: string | null
                    id?: string
                    lib?: string | null
                    updated_at?: string | null
                    word?: string
                }
                Update: {
                    created_at?: string | null
                    id?: string
                    lib?: string | null
                    updated_at?: string | null
                    word?: string
                }
                Relationships: [
                    {
                        foreignKeyName: 'lexicon_lib_fkey'
                        columns: ['lib']
                        isOneToOne: false
                        referencedRelation: 'libraries'
                        referencedColumns: ['id']
                    },
                ]
            }
            libraries: {
                Row: {
                    access: number
                    created_at: string | null
                    id: string
                    lang: string
                    name: string
                    org: string | null
                    owner: string
                    price: number
                    prompt: string | null
                    shadow: boolean
                    starred_by: string[] | null
                    updated_at: string | null
                }
                ComputedFields: never
                Insert: {
                    access?: number
                    created_at?: string | null
                    id?: string
                    lang?: string
                    name?: string
                    org?: string | null
                    owner: string
                    price?: number
                    prompt?: string | null
                    shadow?: boolean
                    starred_by?: string[] | null
                    updated_at?: string | null
                }
                Update: {
                    access?: number
                    created_at?: string | null
                    id?: string
                    lang?: string
                    name?: string
                    org?: string | null
                    owner?: string
                    price?: number
                    prompt?: string | null
                    shadow?: boolean
                    starred_by?: string[] | null
                    updated_at?: string | null
                }
                Relationships: [
                    {
                        foreignKeyName: 'libraries_owner_fkey'
                        columns: ['owner']
                        isOneToOne: false
                        referencedRelation: 'users'
                        referencedColumns: ['id']
                    },
                ]
            }
            notes: {
                Row: {
                    content: string
                    created_at: string
                    creator: string
                    id: number
                    related_paper: number | null
                    type: string
                }
                ComputedFields: never
                Insert: {
                    content: string
                    created_at?: string
                    creator: string
                    id?: number
                    related_paper?: number | null
                    type: string
                }
                Update: {
                    content?: string
                    created_at?: string
                    creator?: string
                    id?: number
                    related_paper?: number | null
                    type?: string
                }
                Relationships: [
                    {
                        foreignKeyName: 'notes_creator_fkey'
                        columns: ['creator']
                        isOneToOne: false
                        referencedRelation: 'users'
                        referencedColumns: ['id']
                    },
                    {
                        foreignKeyName: 'notes_related_paper_fkey'
                        columns: ['related_paper']
                        isOneToOne: false
                        referencedRelation: 'papers'
                        referencedColumns: ['id']
                    },
                ]
            }
            papers: {
                Row: {
                    content: NonNullable<Json>
                    created_at: string
                    creator: string
                    id: number
                    is_pinned: boolean
                    passcode: string | null
                    public: boolean
                    tags: string[]
                    title: string
                }
                ComputedFields: never
                Insert: {
                    content?: NonNullable<Json>
                    created_at?: string
                    creator: string
                    id?: number
                    is_pinned?: boolean
                    passcode?: string | null
                    public?: boolean
                    tags?: string[]
                    title?: string
                }
                Update: {
                    content?: NonNullable<Json>
                    created_at?: string
                    creator?: string
                    id?: number
                    is_pinned?: boolean
                    passcode?: string | null
                    public?: boolean
                    tags?: string[]
                    title?: string
                }
                Relationships: [
                    {
                        foreignKeyName: 'papers_creator_fkey'
                        columns: ['creator']
                        isOneToOne: false
                        referencedRelation: 'users'
                        referencedColumns: ['id']
                    },
                ]
            }
            pdf_page_notes: {
                Row: {
                    canvas_height: number
                    canvas_width: number
                    drawing_base64: string
                    format_version: number
                    page_index: number
                    pdf_version: string
                    revision: string
                    text_id: string
                    updated_at: string
                    user_id: string
                }
                ComputedFields: never
                Insert: {
                    canvas_height: number
                    canvas_width: number
                    drawing_base64: string
                    format_version?: number
                    page_index: number
                    pdf_version: string
                    revision?: string
                    text_id: string
                    updated_at?: string
                    user_id: string
                }
                Update: {
                    canvas_height?: number
                    canvas_width?: number
                    drawing_base64?: string
                    format_version?: number
                    page_index?: number
                    pdf_version?: string
                    revision?: string
                    text_id?: string
                    updated_at?: string
                    user_id?: string
                }
                Relationships: [
                    {
                        foreignKeyName: 'pdf_page_notes_text_id_fkey'
                        columns: ['text_id']
                        isOneToOne: false
                        referencedRelation: 'texts'
                        referencedColumns: ['id']
                    },
                ]
            }
            reads: {
                Row: {
                    created_at: string
                    id: number
                    location: string | null
                    text: string
                    uid: string
                    updated_at: string | null
                }
                ComputedFields: never
                Insert: {
                    created_at?: string
                    id?: number
                    location?: string | null
                    text: string
                    uid?: string
                    updated_at?: string | null
                }
                Update: {
                    created_at?: string
                    id?: number
                    location?: string | null
                    text?: string
                    uid?: string
                    updated_at?: string | null
                }
                Relationships: [
                    {
                        foreignKeyName: 'reads_text_fkey'
                        columns: ['text']
                        isOneToOne: false
                        referencedRelation: 'texts'
                        referencedColumns: ['id']
                    },
                    {
                        foreignKeyName: 'reads_uid_fkey'
                        columns: ['uid']
                        isOneToOne: false
                        referencedRelation: 'users'
                        referencedColumns: ['id']
                    },
                ]
            }
            submissions: {
                Row: {
                    answers: NonNullable<Json>
                    created_at: string
                    feedback: Json | null
                    id: number
                    paper: number
                    perfect_score: number
                    score: number
                    user: string
                }
                ComputedFields: never
                Insert: {
                    answers: NonNullable<Json>
                    created_at?: string
                    feedback?: Json | null
                    id?: number
                    paper: number
                    perfect_score: number
                    score: number
                    user?: string
                }
                Update: {
                    answers?: NonNullable<Json>
                    created_at?: string
                    feedback?: Json | null
                    id?: number
                    paper?: number
                    perfect_score?: number
                    score?: number
                    user?: string
                }
                Relationships: [
                    {
                        foreignKeyName: 'submissions_paper_fkey'
                        columns: ['paper']
                        isOneToOne: false
                        referencedRelation: 'papers'
                        referencedColumns: ['id']
                    },
                    {
                        foreignKeyName: 'submissions_user_fkey'
                        columns: ['user']
                        isOneToOne: false
                        referencedRelation: 'users'
                        referencedColumns: ['id']
                    },
                ]
            }
            subs: {
                Row: {
                    created_at: string | null
                    hour: number
                    id: string
                    subscription: NonNullable<Json>
                    uid: string | null
                    updated_at: string | null
                }
                ComputedFields: never
                Insert: {
                    created_at?: string | null
                    hour?: number
                    id?: string
                    subscription?: NonNullable<Json>
                    uid?: string | null
                    updated_at?: string | null
                }
                Update: {
                    created_at?: string | null
                    hour?: number
                    id?: string
                    subscription?: NonNullable<Json>
                    uid?: string | null
                    updated_at?: string | null
                }
                Relationships: [
                    {
                        foreignKeyName: 'subs_uid_fkey'
                        columns: ['uid']
                        isOneToOne: true
                        referencedRelation: 'users'
                        referencedColumns: ['id']
                    },
                ]
            }
            texts: {
                Row: {
                    bookmark_url: string | null
                    content: string
                    created_at: string | null
                    emoji: string | null
                    has_ebook: boolean
                    id: string
                    lib: string | null
                    no: number | null
                    title: string
                    topics: string[] | null
                    updated_at: string | null
                }
                ComputedFields: never
                Insert: {
                    bookmark_url?: string | null
                    content?: string
                    created_at?: string | null
                    emoji?: string | null
                    has_ebook?: boolean
                    id?: string
                    lib?: string | null
                    no?: number | null
                    title?: string
                    topics?: string[] | null
                    updated_at?: string | null
                }
                Update: {
                    bookmark_url?: string | null
                    content?: string
                    created_at?: string | null
                    emoji?: string | null
                    has_ebook?: boolean
                    id?: string
                    lib?: string | null
                    no?: number | null
                    title?: string
                    topics?: string[] | null
                    updated_at?: string | null
                }
                Relationships: [
                    {
                        foreignKeyName: 'texts_lib_fkey'
                        columns: ['lib']
                        isOneToOne: false
                        referencedRelation: 'libraries'
                        referencedColumns: ['id']
                    },
                ]
            }
            users: {
                Row: {
                    accent: string
                    archived_libs: string[] | null
                    created_at: string | null
                    creem_id: string | null
                    id: string
                    last_daily_claim: string | null
                    lexicoin: number
                    plan: string
                    token: string | null
                    updated_at: string | null
                }
                ComputedFields: never
                Insert: {
                    accent?: string
                    archived_libs?: string[] | null
                    created_at?: string | null
                    creem_id?: string | null
                    id?: string
                    last_daily_claim?: string | null
                    lexicoin?: number
                    plan?: string
                    token?: string | null
                    updated_at?: string | null
                }
                Update: {
                    accent?: string
                    archived_libs?: string[] | null
                    created_at?: string | null
                    creem_id?: string | null
                    id?: string
                    last_daily_claim?: string | null
                    lexicoin?: number
                    plan?: string
                    token?: string | null
                    updated_at?: string | null
                }
                Relationships: []
            }
            vocabulary_levels: {
                Row: {
                    adjustment: number
                    lang: string
                    responses: NonNullable<Json>
                    test_version: number
                    tested_at: string
                    updated_at: string
                    user_id: string
                    vocabulary_size: number
                }
                ComputedFields: never
                Insert: {
                    adjustment?: number
                    lang: string
                    responses?: NonNullable<Json>
                    test_version: number
                    tested_at?: string
                    updated_at?: string
                    user_id: string
                    vocabulary_size: number
                }
                Update: {
                    adjustment?: number
                    lang?: string
                    responses?: NonNullable<Json>
                    test_version?: number
                    tested_at?: string
                    updated_at?: string
                    user_id?: string
                    vocabulary_size?: number
                }
                Relationships: []
            }
        }
        Views: {
            [_ in never]: never
        }
        Functions: {
            [_ in never]: never
        }
        Enums: {
            [_ in never]: never
        }
        CompositeTypes: {
            [_ in never]: never
        }
    }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, 'public'>]

export type Tables<
    DefaultSchemaTableNameOrOptions extends
        | keyof (DefaultSchema['Tables'] & DefaultSchema['Views'])
        | { schema: keyof DatabaseWithoutInternals },
    TableName extends DefaultSchemaTableNameOrOptions extends {
        schema: keyof DatabaseWithoutInternals
    }
        ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'] &
              DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Views'])
        : never = never,
> = DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
}
    ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'] &
          DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Views'])[TableName] extends {
          Row: infer R
      }
        ? R
        : never
    : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema['Tables'] & DefaultSchema['Views'])
      ? (DefaultSchema['Tables'] & DefaultSchema['Views'])[DefaultSchemaTableNameOrOptions] extends {
            Row: infer R
        }
          ? R
          : never
      : never

export type TablesInsert<
    DefaultSchemaTableNameOrOptions extends keyof DefaultSchema['Tables'] | { schema: keyof DatabaseWithoutInternals },
    TableName extends DefaultSchemaTableNameOrOptions extends {
        schema: keyof DatabaseWithoutInternals
    }
        ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables']
        : never = never,
> = DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
}
    ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'][TableName] extends {
          Insert: infer I
      }
        ? I
        : never
    : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema['Tables']
      ? DefaultSchema['Tables'][DefaultSchemaTableNameOrOptions] extends {
            Insert: infer I
        }
          ? I
          : never
      : never

export type TablesUpdate<
    DefaultSchemaTableNameOrOptions extends keyof DefaultSchema['Tables'] | { schema: keyof DatabaseWithoutInternals },
    TableName extends DefaultSchemaTableNameOrOptions extends {
        schema: keyof DatabaseWithoutInternals
    }
        ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables']
        : never = never,
> = DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
}
    ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'][TableName] extends {
          Update: infer U
      }
        ? U
        : never
    : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema['Tables']
      ? DefaultSchema['Tables'][DefaultSchemaTableNameOrOptions] extends {
            Update: infer U
        }
          ? U
          : never
      : never

export type Enums<
    DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema['Enums'] | { schema: keyof DatabaseWithoutInternals },
    EnumName extends DefaultSchemaEnumNameOrOptions extends {
        schema: keyof DatabaseWithoutInternals
    }
        ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions['schema']]['Enums']
        : never = never,
> = DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
}
    ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions['schema']]['Enums'][EnumName]
    : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema['Enums']
      ? DefaultSchema['Enums'][DefaultSchemaEnumNameOrOptions]
      : never

export type CompositeTypes<
    PublicCompositeTypeNameOrOptions extends
        | keyof DefaultSchema['CompositeTypes']
        | { schema: keyof DatabaseWithoutInternals },
    CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
        schema: keyof DatabaseWithoutInternals
    }
        ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions['schema']]['CompositeTypes']
        : never = never,
> = PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
}
    ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions['schema']]['CompositeTypes'][CompositeTypeName]
    : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema['CompositeTypes']
      ? DefaultSchema['CompositeTypes'][PublicCompositeTypeNameOrOptions]
      : never

export const Constants = {
    graphql_public: {
        Enums: {},
    },
    public: {
        Enums: {},
    },
} as const
