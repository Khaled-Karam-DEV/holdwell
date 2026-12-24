import { useLayoutEffect, useRef, useState } from 'react'
import { demo } from '../data/repo'
import type { Shop } from '../data/types'
import { useSay } from '../lib/words'

/** Both sides of one wall, each in its own window, the way they're really used. */
export function Both({ shop }: { shop: Shop }) {
  const { t, lang, setLang } = useSay()
  return (
    <main className="both">
      <header>
        <p className="brand">Holdwell</p>
        <button className="text" onClick={() => setLang(lang === 'en' ? 'ar' : 'en')} lang={lang === 'en' ? 'ar' : 'en'}>{t.other}</button>
      </header>
      <div className="pitch">
        <h1>{t.bothTitle}</h1>
        <div>
          <p>{t.bothWhy}</p>
          {demo && <div className="tools"><button className="go" onClick={() => void demo!.someoneElse()}>{t.someone}</button><button className="text" onClick={() => void demo!.reset()}>{t.startOver}</button></div>}
          <div className="ways"><a className="go" href="#/book">{t.openPhone}</a><a className="go pale" href="#/desk">{t.openDesk}</a></div>
        </div>
      </div>
      <div className="stage">
        <Frame className="screen" to="#/desk" title={`${shop.name[lang]}, ${t.board}`} width={1300} />
        <Frame className="phone" to="#/book" title={shop.name[lang]} width={390} />
      </div>
    </main>
  )
}

/** A window drawn at its real size, then scaled to fit. */
function Frame({ className, to, title, width }: { className: string; to: string; title: string; width: number }) {
  const box = useRef<HTMLDivElement>(null)
  const [size, setSize] = useState({ k: 0, height: 0 })
  useLayoutEffect(() => {
    const el = box.current!
    const o = new ResizeObserver(() => { const k = el.clientWidth / width; setSize({ k, height: k && el.clientHeight / k }) })
    o.observe(el)
    return () => o.disconnect()
  }, [width])
  return <div className={className} ref={box}>{size.k > 0 && <iframe src={to} title={title} style={{ width, height: size.height, transform: `scale(${size.k})` }} />}</div>
}
