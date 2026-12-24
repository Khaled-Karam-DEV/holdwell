import '@fontsource-variable/rubik/wght.css'
import './styles.css'
import { MotionConfig } from 'motion/react'
import { StrictMode, useEffect, useMemo, useState } from 'react'
import { createRoot } from 'react-dom/client'
import type { Lang } from './data/types'
import { repo } from './data/repo'
import { useLive, useOnline, useRoute } from './lib/hooks'
import { Say, format, words } from './lib/words'
import { Both } from './pages/Both'
import { Customer } from './pages/Customer'
import { Desk } from './pages/Desk'

function App() {
  const route = useRoute()
  const side = route.startsWith('desk') ? 'desk' : route.startsWith('book') ? 'book' : 'both'
  // Each side keeps its own language: an Arabic customer can book at an English desk.
  const slot = `holdwell-lang-${side}`
  const [langs, setLangs] = useState<Record<string, Lang>>({})
  const lang = langs[side] ?? (localStorage.getItem(slot) === 'ar' ? 'ar' : 'en')
  const live = useLive(() => repo.shop(), [])
  const online = useOnline()
  const tz = live.value?.shop.timezone ?? 'Africa/Cairo'
  const say = useMemo(() => ({
    lang, t: words[lang], f: format(lang, tz),
    setLang: (l: Lang) => { localStorage.setItem(slot, l); setLangs((s) => ({ ...s, [side]: l })) },
  }), [lang, tz, side, slot])
  useEffect(() => { document.documentElement.lang = lang; document.documentElement.dir = words[lang].dir }, [lang])
  const { t } = say
  const data = live.value
  return (
    <Say value={say}>
      <MotionConfig reducedMotion="user">
        {!online && <p className="offline" role="status">{t.offlineBar}</p>}
        {data ? (side === 'desk' ? <Desk {...data} page={route.split('/')[1] ?? ''} /> : side === 'book' ? <Customer {...data} /> : <Both {...data} />)
          : live.failed ? <main className="wait"><h1>{t.oops}</h1><p>{t.problem[live.failed]}</p><button className="go" onClick={() => void live.again()}>{t.again}</button></main>
          : <main className="wait" aria-busy="true"><p>{t.loading}</p></main>}
      </MotionConfig>
    </Say>
  )
}

createRoot(document.getElementById('root')!).render(<StrictMode><App /></StrictMode>)
