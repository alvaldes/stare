import { describe, expect, it } from 'vitest'
import { embedUrl } from './video'

describe('demo video', () => {
  it('plays from the privacy-enhanced YouTube domain, starting on the click that loaded it', () => {
    expect(embedUrl('OJK-qtUS_uY')).toBe('https://www.youtube-nocookie.com/embed/OJK-qtUS_uY?autoplay=1&rel=0')
  })
})
