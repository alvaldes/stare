// Click-to-load YouTube player: the demo section renders a local poster, and the
// iframe is created only when the visitor presses play, so nothing loads from
// YouTube before that. The connection is warmed up while the pointer is over it.

/** The player for a video, from YouTube's privacy-enhanced domain, playing at once. */
export function embedUrl(videoId: string): string {
  return `https://www.youtube-nocookie.com/embed/${videoId}?autoplay=1&rel=0`
}

function preconnect(): void {
  for (const origin of ['https://www.youtube-nocookie.com', 'https://www.google.com']) {
    const link = document.createElement('link')
    link.rel = 'preconnect'
    link.href = origin
    document.head.append(link)
  }
}

export function enableVideos(): void {
  for (const button of document.querySelectorAll<HTMLButtonElement>('[data-video-play]')) {
    const videoId = button.dataset.videoPlay
    if (!videoId) continue
    button.addEventListener('pointerenter', preconnect, { once: true })
    button.addEventListener(
      'click',
      () => {
        const player = document.createElement('iframe')
        player.src = embedUrl(videoId)
        player.title = 'Stare demo'
        player.allow = 'accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share'
        player.allowFullscreen = true
        player.className = 'absolute inset-0 size-full border-0'
        button.replaceWith(player)
        player.focus()
      },
      { once: true },
    )
  }
}
