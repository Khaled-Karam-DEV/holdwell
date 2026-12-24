import 'types.dart';

/// The invented shop of the web demo. contract/wall.json says whether it is still the same one.
const demoPage = ShopPage(
  shop: Shop(
    id: 'naseem',
    slug: 'naseem',
    name: Words('Naseem', 'نسيم'),
    about: Words('Hair studio, Zamalek', 'صالون شعر، الزمالك'),
    timezone: 'Africa/Cairo',
    handBackHours: 24,
    step: 30,
    holdMinutes: 10,
    daysAhead: 14,
  ),
  services: [
    Service(id: 'fringe', name: Words('Fringe trim', 'قص غرة'), minutes: 30, price: 20000, deposit: 0),
    Service(id: 'cut', name: Words('Cut and blow-dry', 'قص وسشوار'), minutes: 60, price: 65000, deposit: 15000),
    Service(id: 'colour', name: Words('Full colour', 'صبغة كاملة'), minutes: 120, price: 190000, deposit: 50000),
    Service(id: 'keratin', name: Words('Keratin', 'كيراتين'), minutes: 150, price: 240000, deposit: 60000),
  ],
  people: [
    Person(
      id: 'nadia',
      name: Words('Nadia', 'نادية'),
      tone: 0,
      services: {'fringe', 'cut', 'colour', 'keratin'},
      hours: [
        [(600, 1080)],
        [],
        [(600, 1080)],
        [(600, 1080)],
        [(600, 1080)],
        [(600, 1080)],
        [(600, 1080)],
      ],
    ),
    Person(
      id: 'omar',
      name: Words('Omar', 'عمر'),
      tone: 1,
      services: {'fringe', 'cut', 'colour'},
      hours: [
        [],
        [],
        [(600, 1080)],
        [(600, 1080)],
        [(600, 1080)],
        [(600, 1080)],
        [(600, 1080)],
      ],
    ),
    Person(
      id: 'salma',
      name: Words('Salma', 'سلمى'),
      tone: 2,
      services: {'fringe', 'cut', 'colour', 'keratin'},
      hours: [
        [(720, 1080)],
        [],
        [(720, 1080)],
        [(720, 1080)],
        [(720, 1080)],
        [(720, 1080)],
        [(720, 1080)],
      ],
    ),
  ],
);
