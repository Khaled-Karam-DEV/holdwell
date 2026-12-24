export const TONES = ['#d63a28', '#1f4fc4', '#0c7a5b', '#8a3a8f']

/** The ring sits here in the drawing, so everything swings and flies from this point. */
export const W = 150, H = 212, RING = 16
export const shape = 'M75 30C82 30 86 33 91 39L143 107C149 115 149 123 143 131L91 199C81 211 69 211 59 199L7 131C1 123 1 115 7 107L59 39C64 33 68 30 75 30Z'

/** A key tag: moulded plastic, one colour for each person. */
export function Fob({ tone, label, name, keyed, back }: { tone: number; label?: string; name?: string; keyed?: boolean; back?: boolean }) {
  return (
    <svg className="fob" viewBox={`0 0 ${W} ${H}`} aria-hidden="true">
      <path d={shape} fill="#2b1b33" opacity=".1" transform="translate(9 9)" />
      {keyed && (
        <g transform={`translate(75 ${RING}) rotate(${back ? 46 : -46})`} fill="#8d968b">
          <path fillRule="evenodd" d="M0-9c13 0 21 9 21 20 0 9-5 16-13 19v86l-7 9-9-7 6-6-6-6 6-6-6-7 6-6-4-6V30c-8-3-14-10-14-19 0-11 8-20 20-20Zm0 6a7 7 0 1 0 .01 0Z" />
          <path d="M1 32v78" stroke="#6b7469" strokeWidth="2.500" fill="none" />
        </g>
      )}
      <circle cx="75" cy={RING + 6} r="13" fill="none" stroke="#6f786d" strokeWidth="4" />
      <path d={shape} fill={TONES[tone]} />
      <circle cx="75" cy="47" r="7" className="hole" />
      <path d="M18 113 63 54M87 54l45 59" stroke="#fff" strokeOpacity=".28" strokeWidth="2.500" strokeLinecap="round" fill="none" transform="translate(0 -9)" />
      {!back && <path d="M75 65 126 119 75 185 24 119Z" fill="none" stroke="#fff" strokeOpacity=".62" strokeWidth="2.500" strokeLinejoin="round" />}
      {label && <text x="75" y={name ? 125 : 130} textAnchor="middle" className="fob-time">{label}</text>}
      {name && <text x="75" y="145" textAnchor="middle" className="fob-name">{name}</text>}
    </svg>
  )
}

export const Hook = () => (
  <svg className="hook" viewBox="0 0 20 30" aria-hidden="true">
    <path d="M10 6v15q0 7 7 4" fill="none" stroke="#2b1b33" strokeWidth="5" strokeLinecap="round" /><circle cx="10" cy="6" r="6" fill="#2b1b33" />
  </svg>
)

export const Lozenge = ({ tone, hollow }: { tone: number; hollow?: boolean }) => (
  <svg className="lozenge" viewBox="0 0 14 18" aria-hidden="true"><path d="M7 1.500 12.500 9 7 16.500 1.500 9Z" fill={hollow ? 'none' : TONES[tone]} stroke={TONES[tone]} strokeWidth="2" strokeLinejoin="round" /></svg>
)
