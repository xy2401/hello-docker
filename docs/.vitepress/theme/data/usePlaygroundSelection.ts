import { onBeforeUnmount, onMounted, watch, type Ref } from 'vue'
import type { Router } from 'vitepress'

// VitePress can change only the query without remounting the current page.
// Keep the selector in sync without serializing user input or replacing page state.
export function usePlaygroundSelection(
  router: Pick<Router, 'onAfterRouteChange'>,
  selection: Ref<string>,
  key: 'scenario' | 'mode',
  choices: readonly string[],
) {
  const initial = selection.value
  if (!choices.includes(initial)) throw new Error(`未登记的默认选项 ${initial}`)

  let pagePath: string | undefined
  let previous: Router['onAfterRouteChange']

  function syncUrl() {
    if (pagePath !== window.location.pathname) return
    const url = new URL(window.location.href)
    if (url.searchParams.get(key) === selection.value && url.searchParams.getAll(key).length === 1) return
    url.searchParams.set(key, selection.value)
    window.history.replaceState(window.history.state, '', url)
  }

  function readUrl() {
    if (pagePath !== window.location.pathname) return
    const requested = new URL(window.location.href).searchParams.get(key)
    selection.value = requested && choices.includes(requested) ? requested : initial
    syncUrl()
  }

  async function afterRouteChange(to: string) {
    await previous?.(to)
    readUrl()
  }

  onMounted(() => {
    pagePath = window.location.pathname
    previous = router.onAfterRouteChange
    router.onAfterRouteChange = afterRouteChange
    window.addEventListener('popstate', readUrl)
    readUrl()
  })
  watch(selection, syncUrl, { flush: 'sync' })
  onBeforeUnmount(() => {
    pagePath = undefined
    window.removeEventListener('popstate', readUrl)
    if (router.onAfterRouteChange === afterRouteChange) router.onAfterRouteChange = previous
  })
}
