import type { CatalogStore } from '../../server/mobile/catalog'

export function ebookCatalog(libraryId: string): CatalogStore {
    return {
        library: async () => ({
            id: libraryId,
            name: 'Books',
            lang: 'en',
            owner: 'reader',
            access: 0,
            starred_by: null,
            shadow: false,
        }),
        text: async () => ({
            id: 'book',
            lib: libraryId,
            title: 'Book',
            content: '',
            no: null,
            created_at: null,
            updated_at: null,
            topics: [],
            emoji: null,
            has_ebook: true,
        }),
        libraries: async () => [],
        texts: async () => [],
        archived: async () => [],
        audio: async () => null,
    }
}
