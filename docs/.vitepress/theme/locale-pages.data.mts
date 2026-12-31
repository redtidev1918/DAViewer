import { createContentLoader } from 'vitepress'

declare const data: string[]
export { data }

export default createContentLoader('**/*.md', {
  globOptions: { ignore: ['**/_sidebar.md', '**/.vitepress/**', '**/node_modules/**', '**/dist/**'] },
  transform(pages) {
    return pages.map(({ url }) => {
      // The managed VitePress config publishes these README files as the homepages.
      if (url === '/README.html') return '/'
      if (url === '/en/README.html') return '/en/'
      return url
    })
  },
})
