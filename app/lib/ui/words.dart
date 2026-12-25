import '../data/clock.dart';
import '../data/types.dart';

/// Everything the app says. Sentences the web page says too are held to it by contract/words.json.
class Say {
  const Say._({
    required this.lang,
    required this.other,
    required this.pickWhat,
    required this.anyone,
    required this.withWhom,
    required this.whichDay,
    required this.how,
    required this.howFree,
    required this.howPaid,
    required this.howBack,
    required this.noDeposit,
    required this.deposit,
    required this.takeKey,
    required this.noKey,
    required this.noServices,
    required this.closedDay,
    required this.allGone,
    required this.nextFree,
    required this.myKeys,
    required this.noMine,
    required this.back,
    required this.heldFor,
    required this.tied,
    required this.tiedFree,
    required this.yourName,
    required this.phone,
    required this.optional,
    required this.payThere,
    required this.payNow,
    required this.leave,
    required this.keep,
    required this.putBack,
    required this.pretend,
    required this.yours,
    required this.seeYou,
    required this.untilWhen,
    required this.untilPast,
    required this.untilNone,
    required this.takeAnother,
    required this.hangBack,
    required this.sure,
    required this.sureLate,
    required this.sureNone,
    required this.keepIt,
    required this.handedBack,
    required this.depositBack,
    required this.depositKept,
    required this.past,
    required this.byShop,
    required this.paid,
    required this.loading,
    required this.oops,
    required this.again,
    required this.language,
    required this.keysLeft,
    required this.problems,
    required this.wallTab,
    required this.somethingWrong,
    required this.checking,
    required this.noShop,
    required this.noMinePhone,
    required this.demoSomeoneElse,
    required this.demoStartOver,
    required this.clear,
    required this.demoTag,
    required this.remindVisit,
    required this.remindBack,
    required this.remindCheck,
    required this.lastChecked,
    required this.noConnection,
    required this.cantCheck,
    required this.remindTitle,
    required this.remindWhy,
    required this.remindMe,
    required this.remindOn,
    required this.remindOff,
    required this.remindBroken,
    required this.phoneSettings,
    required this.remindNow,
    required this.remindSoon,
  });
  final Lang lang;
  final String other,
      pickWhat,
      anyone,
      withWhom,
      whichDay,
      how,
      howFree,
      noDeposit,
      noServices,
      closedDay,
      allGone,
      myKeys,
      noMine,
      back,
      heldFor,
      tied,
      tiedFree,
      yourName,
      phone,
      optional,
      payThere,
      payNow,
      keep,
      putBack,
      pretend,
      untilPast,
      untilNone,
      takeAnother,
      hangBack,
      sureNone,
      keepIt,
      handedBack,
      past,
      byShop,
      loading,
      oops,
      again,
      language,
      wallTab,
      somethingWrong,
      checking,
      noShop,
      noMinePhone,
      demoSomeoneElse,
      demoStartOver,
      clear,
      demoTag,
      remindCheck,
      noConnection,
      cantCheck,
      remindTitle,
      remindWhy,
      remindMe,
      remindOn,
      remindOff,
      remindBroken,
      phoneSettings,
      remindNow,
      remindSoon;
  final String Function(String) howPaid, howBack, deposit, noKey, nextFree, leave, yours, untilWhen, sure, sureLate, depositBack, depositKept, paid, remindVisit, remindBack, lastChecked;
  final String Function(String, String) takeKey, seeYou;
  final String Function(int) keysLeft;
  final Map<Problem, String> problems;

  /// The one sentence about what just failed, or null when nothing did.
  String? note({required bool checking, required bool unknown, required Problem? problem}) =>
      checking ? this.checking : (unknown ? somethingWrong : (problem == null ? null : problems[problem]));

  static Say of(Lang lang) => lang == Lang.ar ? _ar : _en;
}

final _en = Say._(
  lang: Lang.en,
  other: 'العربية',
  pickWhat: 'What are you coming for?',
  anyone: 'Anyone',
  withWhom: 'Who with?',
  whichDay: 'Which day?',
  how: 'Each key is one free time.',
  howFree: "Take one and it's yours.",
  howPaid: (a) => "Take one, leave $a, and it's yours.",
  howBack: (a) => 'Hang it back $a before and your deposit comes back.',
  noDeposit: 'No deposit',
  deposit: (a) => '$a to hold it',
  takeKey: (a, b) => 'Take the $a key, with $b',
  noKey: (a) => '$a, no key left',
  noServices: "There's nothing to book here yet.",
  closedDay: 'Closed this day',
  allGone: 'Every key is taken',
  nextFree: (a) => 'Next free key: $a',
  myKeys: 'My keys',
  noMine: 'No keys yet',
  back: 'Back',
  heldFor: 'Held for you',
  tied: 'It stays tied to the hook until the deposit is in.',
  tiedFree: 'It stays tied to the hook until you say who you are.',
  yourName: 'Your name',
  phone: 'Phone',
  optional: 'optional',
  payThere: 'Left to pay there',
  payNow: 'Deposit now',
  leave: (a) => 'Leave $a',
  keep: 'Keep this key',
  putBack: 'Put it back',
  pretend: 'Demo payment. No card is asked for and no money moves.',
  yours: (a) => '$a is yours',
  seeYou: (a, b) => '$a, with $b',
  untilWhen: (a) => 'Hang it back by $a and your deposit comes back.',
  untilPast: "It's too close to the day for the deposit to come back.",
  untilNone: 'If plans change, hang it back so someone else can have it.',
  takeAnother: 'Back to the wall',
  hangBack: 'Hang it back',
  sure: (a) => '$a comes back to you',
  sureLate: (a) => 'The shop keeps $a',
  sureNone: 'The time goes back on the wall',
  keepIt: 'Keep the key',
  handedBack: 'Hung back',
  depositBack: (a) => '$a returned',
  depositKept: (a) => '$a kept by the shop',
  past: 'Been',
  byShop: 'Cancelled by the shop',
  paid: (a) => '$a paid',
  loading: 'Getting the keys',
  oops: "The wall didn't load",
  again: 'Try again',
  language: 'Language',
  wallTab: 'The wall',
  somethingWrong: 'Something went wrong here.',
  checking: "No answer yet. We're checking if it went through.",
  noShop: 'There is no shop here.',
  noMinePhone: 'Take a key from the wall. Keys live on this phone only, and removing the app clears this list.',
  demoSomeoneElse: 'Let someone else book',
  demoStartOver: 'Start over',
  clear: 'Clear',
  demoTag: 'Demo',
  remindVisit: (a) => 'Your key is for $a.',
  remindBack: (a) => 'Hang it back by $a and your deposit comes back.',
  remindCheck: 'Open the app to check.',
  lastChecked: (a) => 'Last checked: $a',
  noConnection: 'No connection.',
  cantCheck: "This phone can't check this key any more. To change it, call the shop.",
  remindTitle: 'Reminders',
  remindWhy: 'This phone can remind you before your visit, and before the last moment to get a deposit back.',
  remindMe: 'Remind me',
  remindOn: 'Reminders are on. You can turn them off in My keys.',
  remindOff: "Reminders are off, because their notifications are turned off on this phone. You can turn them on in the phone's settings.",
  remindBroken: "Reminders don't work on this phone right now. Your keys are safe.",
  phoneSettings: 'Open settings',
  remindNow: 'See a reminder now',
  remindSoon: 'It comes in 5 seconds. You can lock the phone.',
  keysLeft: (n) => n == 1 ? '1 key left' : '$n keys left',
  problems: const {
    Problem.taken: 'Someone took that key first. The ones next to it may still be there.',
    Problem.tooSoon: 'That time has already started.',
    Problem.closed: "The shop isn't open then.",
    Problem.holdOver: "The hold ran out, so the key went back on its hook. Take it again if it's still there.",
    Problem.tooLate: "It's too late to change this one.",
    Problem.tooMany: "That's one key too many. You can hold three at a time and keep five. Finish one or hang one back first.",
    Problem.noName: 'Write a name so the key has an owner.',
    Problem.notAllowed: "That isn't possible here.",
    Problem.changed: "Someone changed this while you were editing. Here's the new version.",
    Problem.badAmount: "The deposit can't be more than the price.",
    Problem.offline: 'No connection. Nothing was changed, so you can try again.',
  },
);

final _ar = Say._(
  lang: Lang.ar,
  other: 'English',
  pickWhat: 'جاي لإيه؟',
  anyone: 'أي حد',
  withWhom: 'مع مين؟',
  whichDay: 'أي يوم؟',
  how: 'كل مفتاح هو معاد فاضي.',
  howFree: 'خد مفتاح والمعاد بقى بتاعك.',
  howPaid: (a) => 'خد مفتاح، ادفع $a، والمعاد بقى بتاعك.',
  howBack: (a) => 'رجّعه قبل المعاد بـ $a والعربون يرجعلك.',
  noDeposit: 'من غير عربون',
  deposit: (a) => 'العربون $a',
  takeKey: (a, b) => 'خد مفتاح $a مع $b',
  noKey: (a) => '$a، مفيش مفتاح',
  noServices: 'لسه مفيش حاجة تتحجز هنا.',
  closedDay: 'مقفول اليوم ده',
  allGone: 'كل المفاتيح اتاخدت',
  nextFree: (a) => 'أقرب مفتاح فاضي: $a',
  myKeys: 'مفاتيحي',
  noMine: 'مفيش مفاتيح لسه',
  back: 'رجوع',
  heldFor: 'محجوز ليك',
  tied: 'هيفضل مربوط بمكانه لحد ما تدفع العربون.',
  tiedFree: 'هيفضل مربوط بمكانه لحد ما تكتب اسمك.',
  yourName: 'اسمك',
  phone: 'الموبايل',
  optional: 'اختياري',
  payThere: 'الباقي تدفعه هناك',
  payNow: 'العربون دلوقتي',
  leave: (a) => 'ادفع $a',
  keep: 'خد المفتاح',
  putBack: 'رجّعه مكانه',
  pretend: 'دفع تجريبي. مش هنطلب كارت ومفيش فلوس بتتحرك.',
  yours: (a) => 'معاد $a بقى بتاعك',
  seeYou: (a, b) => '$a، مع $b',
  untilWhen: (a) => 'رجّعه قبل $a والعربون يرجعلك.',
  untilPast: 'المعاد قريب، فالعربون مش هيرجع.',
  untilNone: 'لو ظروفك اتغيرت، رجّعه عشان حد تاني ياخده.',
  takeAnother: 'ارجع للحيطة',
  hangBack: 'رجّع المفتاح',
  sure: (a) => 'هيرجعلك $a',
  sureLate: (a) => 'المكان هياخد $a',
  sureNone: 'المعاد هيرجع على الحيطة',
  keepIt: 'خلّي المفتاح معايا',
  handedBack: 'رجع مكانه',
  depositBack: (a) => 'رجعلك $a',
  depositKept: (a) => 'المكان أخد $a',
  past: 'فات',
  byShop: 'المكان لغى الحجز',
  paid: (a) => 'دفع $a',
  loading: 'بنجيب المفاتيح',
  oops: 'الحيطة مفتحتش',
  again: 'جرّب تاني',
  language: 'اللغة',
  wallTab: 'الحيطة',
  somethingWrong: 'حصلت مشكلة هنا.',
  checking: 'لسه مفيش رد. بنتأكد لو العملية تمت.',
  noShop: 'مفيش مكان بالعنوان ده.',
  noMinePhone: 'خد مفتاح من الحيطة. المفاتيح محفوظة على الموبايل ده بس، ولو مسحت التطبيق القائمة بتتمسح.',
  demoSomeoneElse: 'خلّي حد تاني يحجز',
  demoStartOver: 'ابدأ من الأول',
  clear: 'مسح',
  demoTag: 'تجريبي',
  remindVisit: (a) => 'مفتاحك معاده $a.',
  remindBack: (a) => 'رجّعه قبل $a والعربون يرجعلك.',
  remindCheck: 'افتح التطبيق واتأكد.',
  lastChecked: (a) => 'آخر مراجعة: $a',
  noConnection: 'مفيش إنترنت.',
  cantCheck: 'الموبايل ده مبقاش يقدر يراجع المفتاح ده. لو عايز تغيّره، كلّم المكان.',
  remindTitle: 'التذكير',
  remindWhy: 'الموبايل ممكن يفكّرك قبل معادك، وقبل آخر وقت ترجّع فيه العربون.',
  remindMe: 'فكّرني',
  remindOn: 'التذكير شغال. تقدر تقفله من مفاتيحي.',
  remindOff: 'التذكير مقفول عشان إشعاراته مقفولة على الموبايل ده. ممكن تفتحها من إعدادات الموبايل.',
  remindBroken: 'التذكير مش شغال على الموبايل ده دلوقتي. مفاتيحك في أمان.',
  phoneSettings: 'افتح الإعدادات',
  remindNow: 'شوف تذكير دلوقتي',
  remindSoon: 'هييجي بعد 5 ثواني. ممكن تقفل الشاشة.',
  keysLeft: (n) => 'فاضل $n',
  problems: const {
    Problem.taken: 'حد سبقك للمفتاح ده. ممكن اللي جنبه لسه موجود.',
    Problem.tooSoon: 'المعاد ده بدأ خلاص.',
    Problem.closed: 'المكان مقفول وقتها.',
    Problem.holdOver: 'وقت الحجز خلص والمفتاح رجع مكانه. خده تاني لو لسه موجود.',
    Problem.tooLate: 'فات وقت التغيير.',
    Problem.tooMany: 'كده كتير. ممكن تحجز تلاتة في نفس الوقت، وخمسة بالكتير. كمّل واحد أو رجّعه الأول.',
    Problem.noName: 'اكتب اسم عشان المفتاح يبقى له صاحب.',
    Problem.notAllowed: 'مش ممكن هنا.',
    Problem.changed: 'حد غيّر ده وإنت بتعدل. دي النسخة الجديدة.',
    Problem.badAmount: 'العربون مينفعش يزيد عن السعر.',
    Problem.offline: 'مفيش إنترنت. مفيش حاجة اتغيرت، جرّب تاني.',
  },
);

const _short = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const _weekdays = {
  Lang.en: ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'],
  Lang.ar: ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'],
};
const _months = {
  Lang.en: ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'],
  Lang.ar: ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'],
};

/// Days, times and money, in the shop's time. Digits are 0-9 in both languages.
class Format {
  const Format(this.lang, this.clock);
  final Lang lang;
  final Clock clock;
  bool get _ar => lang == Lang.ar;

  String shortWeekday(DateTime day) => _ar ? longWeekday(day) : _short[weekday(day)];
  String longWeekday(DateTime day) => _weekdays[lang]![weekday(day)];

  /// Tuesday 12 January
  String day(DateTime at) {
    final d = clock.day(at);
    return '${longWeekday(d)}${_ar ? '،' : ''} ${d.day} ${_months[lang]![d.month - 1]}';
  }

  /// 1:30 PM, never broken over two lines.
  String time(DateTime at) {
    final m = clock.minute(at), late = m >= 720;
    return '${stamp(m)}\u00a0${_ar ? (late ? 'م' : 'ص') : (late ? 'PM' : 'AM')}';
  }

  /// Tuesday 1:30 PM
  String when(DateTime at) => '${longWeekday(clock.day(at))} ${time(at)}';

  /// Between two things on one line.
  String get comma => _ar ? '، ' : ', ';

  /// Thursday 14 January at 10:00 AM, inside a sentence. With the date, because a reminder can come a week late.
  String dayAt(DateTime at) {
    final d = clock.day(at), date = '${longWeekday(d)} ${d.day} ${_months[lang]![d.month - 1]}';
    return _ar ? 'يوم $date الساعة ${time(at)}' : '$date at ${time(at)}';
  }

  /// A deadline. A weekday alone is clear for six days.
  String until(DateTime at, {required DateTime now}) => at.difference(now) < const Duration(days: 6) ? when(at) : dayAt(at);

  /// From whole piastres.
  String money(int p) {
    final pounds = '${p ~/ 100}'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
    final rest = '${p % 100}'.padLeft(2, '0').replaceFirst(RegExp(r'0+$'), '');
    final sum = rest.isEmpty ? pounds : '$pounds.$rest';
    return _ar ? '$sum ج.م' : 'EGP $sum';
  }

  String length(int minutes) {
    final h = minutes ~/ 60, m = minutes % 60;
    if (!_ar) return [if (h > 0) '$h h', if (m > 0) '$m min'].join(' ');
    return [
      if (h > 0)
        switch (h) {
          1 => 'ساعة',
          2 => 'ساعتين',
          _ => '$h ساعات',
        },
      if (m > 0) m == 30 && h > 0 ? 'نص' : '$m دقيقة',
    ].join(' و');
  }

  String hours(int n) => n == 24 ? (_ar ? 'يوم' : 'a day') : (_ar ? '$n ساعة' : '$n hours');
}
