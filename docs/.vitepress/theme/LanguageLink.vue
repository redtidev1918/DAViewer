<script setup lang="ts">
import { computed } from 'vue'
import { useData, withBase } from 'vitepress'
import { data } from './locale-pages.data.mts'

const { page, site } = useData()
const published = new Set(data)
const english = computed(() => page.value.relativePath.startsWith('en/'))

const current = computed(() => {
  const path = page.value.relativePath
  if (path === 'index.md' || path === 'README.md') return '/'
  if (path === 'en/index.md' || path === 'en/README.md') return '/en/'
  return '/' + path.replace(/\.md$/, site.value.cleanUrls ? '' : '.html')
})

const home = computed(() => english.value ? '/' : '/en/')
const counterpart = computed(() =>
  english.value ? current.value.slice('/en'.length) : '/en' + current.value,
)
const paired = computed(() => published.has(counterpart.value))
const href = computed(() => withBase(paired.value ? counterpart.value : home.value))
const label = computed(() => english.value
  ? (paired.value ? '简体中文' : '中文首页')
  : (paired.value ? 'English' : 'English home'),
)
const hint = computed(() => english.value
  ? (paired.value ? 'Read this page in Simplified Chinese' : 'This page has no Chinese counterpart. Open the Chinese homepage.')
  : (paired.value ? '阅读本页英文版' : '本页没有对应的英文页面。打开英文首页。'),
)
</script>

<template>
  <a class="language-link" :href="href" :title="hint"
    :aria-label="label + ' · ' + hint"
    :data-language-link="paired ? 'counterpart' : 'homepage'"
    :hreflang="english ? 'zh-CN' : 'en'">{{ label }}</a>
</template>

<style scoped>
.language-link {
  align-self: center;
  flex-shrink: 0;
  padding: 6px 10px;
  border-radius: 6px;
  color: var(--vp-c-text-1);
  font-size: 13px;
  line-height: 22px;
  white-space: nowrap;
}
.language-link:hover,
.language-link:focus-visible {
  background: var(--vp-c-default-soft);
  color: var(--vp-c-brand-1);
}
@media (max-width: 420px) {
  .language-link { padding-inline: 6px; }
}
</style>
