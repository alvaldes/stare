import { HeroBackdrop } from '../components/Backdrop'
import { BackdropSection } from '../components/CaptureBackdrop'
import { Captures } from '../components/Captures'
import { Demo } from '../components/Demo'
import { DemoVideo } from '../components/DemoVideo'
import { Feedback } from '../components/Feedback'
import { Shortcuts } from '../components/Keyboard'
import { PointerSection } from '../components/Pointer'
import { Download, Faq, Footer, Hero, Nav } from '../components/sections'
import { Steps } from '../components/Steps'
import { turnstileSiteKey } from '../site'

export function Home() {
  return (
    <div class="relative isolate overflow-x-clip">
      <HeroBackdrop />
      <Nav />
      <main>
        <Hero />
        <Demo />
        <Steps />
        <DemoVideo />
        <Shortcuts />
        <Captures />
        <BackdropSection />
        <PointerSection />
        <Download />
        <Faq />
        <Feedback siteKey={turnstileSiteKey} />
      </main>
      <Footer />
    </div>
  )
}
