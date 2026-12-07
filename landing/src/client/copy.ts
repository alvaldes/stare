// Copy buttons ([data-copy]): put the text on the clipboard, then show a
// tick and say "Copied" to screen readers for a moment.
const SHOWN_MS = 1600

export function enableCopyButtons(): void {
  for (const button of document.querySelectorAll<HTMLButtonElement>('[data-copy]')) {
    const icon = button.querySelector<SVGPathElement>('[data-copy-icon]')
    const status = button.parentElement?.querySelector('[data-copy-status]')
    const copyPath = icon?.getAttribute('d') ?? ''
    let timer: ReturnType<typeof setTimeout> | undefined
    button.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(button.dataset.copy ?? '')
      } catch {
        if (status) status.textContent = 'Could not copy. Select the command and copy it.'
        return
      }
      icon?.setAttribute('d', icon.dataset.copiedD ?? copyPath)
      button.classList.add('text-ink-green')
      if (status) status.textContent = 'Copied'
      clearTimeout(timer)
      timer = setTimeout(() => {
        icon?.setAttribute('d', copyPath)
        button.classList.remove('text-ink-green')
        if (status) status.textContent = ''
      }, SHOWN_MS)
    })
  }
}
