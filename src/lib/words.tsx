import { createContext, useContext } from 'react'
import type { Lang, Problem } from '../data/types'
import { MIN, stamp } from './time'

const en = {
  dir: 'ltr' as 'ltr' | 'rtl', other: 'العربية',
  pickWhat: 'What are you coming for?', anyone: 'Anyone', withWhom: 'Who with?', whichDay: 'Which day?',
  how: 'Each key is one free time.', howFree: 'Take one and it\'s yours.',
  howPaid: (m: string) => `Take one, leave ${m}, and it's yours.`, howBack: (h: string) => `Hang it back ${h} before and your deposit comes back.`,
  noDeposit: 'No deposit', deposit: (m: string) => `${m} to hold it`,
  takeKey: (t: string, p: string) => `Take the ${t} key, with ${p}`, noKey: (t: string) => `${t}, no key left`,
  noServices: 'There\'s nothing to book here yet.', closedDay: 'Closed this day', allGone: 'Every key is taken', nextFree: (d: string) => `Next free key: ${d}`,
  myKeys: 'My keys', noMine: 'No keys yet', noMineWhy: 'Take one from the wall and it will be kept here, in this browser.', back: 'Back',
  heldFor: 'Held for you', tied: 'It stays tied to the hook until the deposit is in.', tiedFree: 'It stays tied to the hook until you say who you are.',
  yourName: 'Your name', phone: 'Phone', phoneWhy: 'So the shop can reach you', optional: 'optional',
  service: 'Service', payThere: 'Left to pay there', payNow: 'Deposit now', leave: (m: string) => `Leave ${m}`, keep: 'Keep this key', putBack: 'Put it back',
  pretend: 'Demo payment. No card is asked for and no money moves.',
  yours: (t: string) => `${t} is yours`, seeYou: (d: string, p: string) => `${d}, with ${p}`,
  untilWhen: (w: string) => `Hang it back by ${w} and your deposit comes back.`, untilPast: 'It\'s too close to the day for the deposit to come back.', untilNone: 'If plans change, hang it back so someone else can have it.',
  takeAnother: 'Back to the wall', hangBack: 'Hang it back', sure: (m: string) => `${m} comes back to you`, sureLate: (m: string) => `The shop keeps ${m}`, sureNone: 'The time goes back on the wall', keepIt: 'Keep the key',
  handedBack: 'Hung back', depositBack: (m: string) => `${m} returned`, depositKept: (m: string) => `${m} kept by the shop`, past: 'Been', byShop: 'Cancelled by the shop',
  board: 'Board', deposits: 'Deposits', rules: 'Rules', today: 'Today', earlier: 'Day before', later: 'Day after',
  keysLeft: (n: number) => (n === 1 ? '1 key left' : `${n} keys left`), dayOff: 'Day off', booked: (n: number) => (n === 1 ? '1 booking' : `${n} bookings`),
  held: 'Paying the deposit', came: 'Came', missed: 'Didn\'t come', blocked: 'Key taken down', paid: (m: string) => `${m} paid`, phoneNone: 'Booked by phone', noDep: 'No deposit',
  didCome: 'They came', didNot: 'They didn\'t come', keepsIt: (m: string) => `You keep ${m}`, cancelIt: 'Cancel and return the deposit', cancelPlain: 'Cancel the booking', cancelSure: (n: string) => `Cancel for ${n}?`,
  shut: 'Close', byPhone: 'Book someone in', forWhom: 'Name', bookIt: 'Hand them the key', takeDown: 'Take this key down', takeDownWhy: 'Nobody can book it until you hang it up again.', hangUp: 'Hang the key up again',
  ledgerIn: 'Held for people still to come', ledgerKept: 'Kept from people who didn\'t come', ledgerBack: 'Sent back', none: 'Nothing here yet',
  rulePrices: 'What each key costs', minutes: 'Minutes', price: 'Price', depositWord: 'Deposit', save: 'Save', saved: 'Saved',
  ruleBack: 'Hanging a key back', ruleBackWhy: 'A customer who hangs it back this long before gets the deposit back. Bookings already made keep the rule they were made with.', hoursBefore: (n: number) => (n === 1 ? '1 hour before' : `${n} hours before`),
  signIn: 'Open the desk', email: 'Email', password: 'Password', wrong: 'That email and password don\'t open this desk.',
  bothTitle: 'One key for each time.', bothWhy: 'The customer\'s phone and the shop\'s desk share one wall. Take a key on one and watch the other.', someone: 'Let someone else book', startOver: 'Start over', openPhone: 'Open the customer\'s side', openDesk: 'Open the desk',
  now: 'Now', loading: 'Getting the keys', oops: 'The wall didn\'t load', again: 'Try again', offlineBar: 'You\'re offline. The wall may be out of date.', language: 'Language',
  problem: {
    taken: 'Someone took that key first. The ones next to it may still be there.', too_soon: 'That time has already started.', closed: 'The shop isn\'t open then.', hold_over: 'The hold ran out, so the key went back on its hook. Take it again if it\'s still there.',
    too_late: 'It\'s too late to change this one.', too_many: 'That\'s one key too many. You can hold three at a time and keep five. Finish one or hang one back first.', no_name: 'Write a name so the key has an owner.', not_allowed: 'That isn\'t possible here.',
    changed: 'Someone changed this while you were editing. Here\'s the new version.', bad_amount: 'The deposit can\'t be more than the price.', offline: 'No connection. Nothing was changed, so you can try again.',
  } as Record<Problem, string>,
}

const ar: typeof en = {
  dir: 'rtl', other: 'English',
  pickWhat: 'جاي لإيه؟', anyone: 'أي حد', withWhom: 'مع مين؟', whichDay: 'أي يوم؟',
  how: 'كل مفتاح هو معاد فاضي.', howFree: 'خد مفتاح والمعاد بقى بتاعك.',
  howPaid: (m) => `خد مفتاح، ادفع ${m}، والمعاد بقى بتاعك.`, howBack: (h) => `رجّعه قبل المعاد بـ ${h} والعربون يرجعلك.`,
  noDeposit: 'من غير عربون', deposit: (m) => `العربون ${m}`,
  takeKey: (t, p) => `خد مفتاح ${t} مع ${p}`, noKey: (t) => `${t}، مفيش مفتاح`,
  noServices: 'لسه مفيش حاجة تتحجز هنا.', closedDay: 'مقفول اليوم ده', allGone: 'كل المفاتيح اتاخدت', nextFree: (d) => `أقرب مفتاح فاضي: ${d}`,
  myKeys: 'مفاتيحي', noMine: 'مفيش مفاتيح لسه', noMineWhy: 'خد مفتاح من الحيطة وهتلاقيه هنا، على المتصفح ده.', back: 'رجوع',
  heldFor: 'محجوز ليك', tied: 'هيفضل مربوط بمكانه لحد ما تدفع العربون.', tiedFree: 'هيفضل مربوط بمكانه لحد ما تكتب اسمك.',
  yourName: 'اسمك', phone: 'الموبايل', phoneWhy: 'عشان المكان يعرف يوصلك', optional: 'اختياري',
  service: 'الخدمة', payThere: 'الباقي تدفعه هناك', payNow: 'العربون دلوقتي', leave: (m) => `ادفع ${m}`, keep: 'خد المفتاح', putBack: 'رجّعه مكانه',
  pretend: 'دفع تجريبي. مش هنطلب كارت ومفيش فلوس بتتحرك.',
  yours: (t) => `معاد ${t} بقى بتاعك`, seeYou: (d, p) => `${d}، مع ${p}`,
  untilWhen: (w) => `رجّعه قبل ${w} والعربون يرجعلك.`, untilPast: 'المعاد قريب، فالعربون مش هيرجع.', untilNone: 'لو ظروفك اتغيرت، رجّعه عشان حد تاني ياخده.',
  takeAnother: 'ارجع للحيطة', hangBack: 'رجّع المفتاح', sure: (m) => `هيرجعلك ${m}`, sureLate: (m) => `المكان هياخد ${m}`, sureNone: 'المعاد هيرجع على الحيطة', keepIt: 'خلّي المفتاح معايا',
  handedBack: 'رجع مكانه', depositBack: (m) => `رجعلك ${m}`, depositKept: (m) => `المكان أخد ${m}`, past: 'فات', byShop: 'المكان لغى الحجز',
  board: 'الحيطة', deposits: 'العربون', rules: 'القواعد', today: 'النهارده', earlier: 'اليوم اللي قبله', later: 'اليوم اللي بعده',
  keysLeft: (n) => `فاضل ${n}`, dayOff: 'إجازة', booked: (n) => `الحجوزات: ${n}`,
  held: 'بيدفع العربون', came: 'حضر', missed: 'ماحضرش', blocked: 'المفتاح متشال', paid: (m) => `دفع ${m}`, phoneNone: 'حجز بالتليفون', noDep: 'من غير عربون',
  didCome: 'حضر', didNot: 'ماحضرش', keepsIt: (m) => `العربون ليك: ${m}`, cancelIt: 'إلغاء ورد العربون', cancelPlain: 'إلغاء الحجز', cancelSure: (n) => `إلغاء حجز ${n}؟`,
  shut: 'إغلاق', byPhone: 'احجز لحد', forWhom: 'الاسم', bookIt: 'اديله المفتاح', takeDown: 'شيل المفتاح ده', takeDownWhy: 'محدش هيقدر يحجزه لحد ما ترجعه.', hangUp: 'علّق المفتاح تاني',
  ledgerIn: 'لناس لسه جاية', ledgerKept: 'من ناس ماحضرتش', ledgerBack: 'رجع لأصحابه', none: 'مفيش حاجة لسه',
  rulePrices: 'كل مفتاح بكام', minutes: 'الدقايق', price: 'السعر', depositWord: 'العربون', save: 'حفظ', saved: 'اتحفظ',
  ruleBack: 'ترجيع المفتاح', ruleBackWhy: 'اللي يرجّع المفتاح قبل المعاد بالمدة دي ياخد العربون. الحجوزات القديمة ماشية بقاعدتها.', hoursBefore: (n) => `قبلها بـ ${n} ساعة`,
  signIn: 'افتح المكتب', email: 'الإيميل', password: 'كلمة السر', wrong: 'الإيميل أو كلمة السر مش مظبوطين.',
  bothTitle: 'مفتاح واحد لكل معاد.', bothWhy: 'موبايل العميل ومكتب المكان على نفس الحيطة. خد مفتاح من هنا وشوف هناك.', someone: 'خلّي حد تاني يحجز', startOver: 'ابدأ من الأول', openPhone: 'افتح صفحة العميل', openDesk: 'افتح المكتب',
  now: 'دلوقتي', loading: 'بنجيب المفاتيح', oops: 'الحيطة مفتحتش', again: 'جرّب تاني', offlineBar: 'مفيش إنترنت. ممكن الحيطة تكون قديمة.', language: 'اللغة',
  problem: {
    taken: 'حد سبقك للمفتاح ده. ممكن اللي جنبه لسه موجود.', too_soon: 'المعاد ده بدأ خلاص.', closed: 'المكان مقفول وقتها.', hold_over: 'وقت الحجز خلص والمفتاح رجع مكانه. خده تاني لو لسه موجود.',
    too_late: 'فات وقت التغيير.', too_many: 'كده كتير. ممكن تحجز تلاتة في نفس الوقت، وخمسة بالكتير. كمّل واحد أو رجّعه الأول.', no_name: 'اكتب اسم عشان المفتاح يبقى له صاحب.', not_allowed: 'مش ممكن هنا.',
    changed: 'حد غيّر ده وإنت بتعدل. دي النسخة الجديدة.', bad_amount: 'العربون مينفعش يزيد عن السعر.', offline: 'مفيش إنترنت. مفيش حاجة اتغيرت، جرّب تاني.',
  },
}

export type T = typeof en
export const words: Record<Lang, T> = { en, ar }

const locale = (l: Lang) => (l === 'ar' ? 'ar-EG-u-nu-latn' : 'en-GB')
export const format = (lang: Lang, tz: string) => {
  const make = (o: Intl.DateTimeFormatOptions) => { const f = new Intl.DateTimeFormat(locale(lang), { timeZone: tz, ...o }); return (at: number) => f.format(at) }
  const time12 = new Intl.DateTimeFormat(lang === 'ar' ? 'ar-EG-u-nu-latn' : 'en-US', { timeZone: tz, hour: 'numeric', minute: '2-digit', hour12: true })
  const longWeekday = make({ weekday: 'long' }), when = (at: number) => `${longWeekday(at)} ${time12.format(at)}`
  return {
    weekday: make({ weekday: 'short' }), longWeekday, date: make({ day: 'numeric' }), month: make({ month: 'long' }),
    day: make({ weekday: 'long', day: 'numeric', month: 'long' }), time: (at: number) => time12.format(at).replace(/\s/g, '\u00a0'),
    when,
    /** A deadline. A weekday alone is clear for six days. */
    until: (at: number, now: number) => {
      if (at - now < 6 * 1440 * MIN) return when(at)
      const date = `${longWeekday(at)} ${make({ day: 'numeric' })(at)} ${make({ month: 'long' })(at)}`
      return lang === 'ar' ? `يوم ${date} الساعة ${time12.format(at)}` : `${date} at ${time12.format(at)}`
    },
    money: (p: number) => (lang === 'ar' ? `${(p / 100).toLocaleString('en-US')} ج.م` : `EGP ${(p / 100).toLocaleString('en-US')}`),
    length: (m: number) => {
      const [h, r] = [Math.floor(m / 60), m % 60]
      if (lang === 'ar') return [h && (h === 1 ? 'ساعة' : h === 2 ? 'ساعتين' : `${h} ساعات`), r && (r === 30 && h ? 'نص' : `${r} دقيقة`)].filter(Boolean).join(' و')
      return [h && `${h} h`, r && `${r} min`].filter(Boolean).join(' ')
    },
    hours: (n: number) => (lang === 'ar' ? (n === 24 ? 'يوم' : `${n} ساعة`) : n === 24 ? 'a day' : `${n} hours`),
    stamp,
  }
}
export type Format = ReturnType<typeof format>

export const Say = createContext<{ lang: Lang; t: T; f: Format; setLang(l: Lang): void }>(null!)
export const useSay = () => useContext(Say)
