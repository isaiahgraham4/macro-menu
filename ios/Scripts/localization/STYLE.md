# Leanrrr translation style guide

Leanrrr is an iPhone app that finds fast-food orders that fit your calories and macros, and logs what you eat. Tone:
friendly, short, plain, a little playful; never clinical, never salesy. Write the way the app's English is written: short
sentences, everyday words, sentence case for titles and buttons (only the first word capitalised, as in the English).
Translate meaning, not word for word, but keep it as short as the English — most strings sit in buttons, chips, rows and
widgets with little room.

## Languages
| Code | Language | Address the user as | Notes |
|---|---|---|---|
| en-US | US English | you | Only change what differs from the Australian source: spelling (colour→color, favourite→favorite, recognise→recognize, organise→organize, centre→center, litre→liter, metre→meter, grey→gray, programme→program, catalogue→catalog, practise→practice, travelling→traveling, cancelled→canceled, jewellery→jewelry, "takeaway"→"takeout", "chips" meaning fries→"fries", "mobile"→"phone", "maths"→"math", "fortnight"→"two weeks"). Keep "Cal". If nothing differs, return null. |
| fr | French (written for Canada, valid everywhere) | vous | Neutral French that reads naturally in Québec ("courriel", "cellulaire" is fine but prefer "téléphone"). Meals use Québec usage: **Déjeuner = breakfast, Dîner = lunch, Souper = dinner**. No space before ? ! ; (Canadian typography); a normal space before ":" only. Use « » quotes. |
| es | Spanish (Latin American, valid everywhere) | tú | Neutral Latin American: "celular", "app", "agregar", "ingresar", "computadora", "papas fritas", "comida rápida". Desayuno / Almuerzo / Cena. |
| zh-Hans | Simplified Chinese | 你 | Natural mainland/Singapore usage, no spaces between Chinese and numbers except around Latin words/units (e.g. "40 克蛋白质" is fine either way — be consistent: put a space between a number and a Latin unit like "g" or "Cal", none before Chinese units). Full-width punctuation. 早餐 / 午餐 / 晚餐 / 加餐. |
| hi | Hindi (Devanagari) | आप | Everyday Hindi as used in Indian apps: common English loanwords are fine and often better (ऐप, लॉग, प्रोटीन, कैलोरी, मैक्रोज़, बारकोड, स्कैन, विजेट, रिमाइंडर). Keep numerals Western (0–9). नाश्ता / लंच / डिनर / स्नैक. |

## Never translate
Leanrrr, Even Leanrrr (the subscription's name), Apple Watch, Apple Health → use the localized Health app name
(fr "Santé", es "Salud", zh "健康", hi "स्वास्थ्य"), iCloud, Siri, App Store, Apple Account (fr "compte Apple", es "Cuenta de
Apple", zh "Apple 账户", hi "Apple अकाउंट"), Apple Intelligence, Face ID, restaurant and food names (McDonald's, KFC,
Big Mac, Zinger…), brand-like colour pack names that are proper nouns (Sunshine, Revved, Anytime) — keep those in English.
Feature names that are plain descriptions (Plan ahead, Quick add, Weekly review, Copycat recipes, Takeaway roulette,
Ask Leanrrr) SHOULD be translated as plain descriptive phrases; keep "Leanrrr" inside them.

## Units and numbers
- "Cal" = kilocalories (food Calories). fr "Cal", es "Cal", zh "千卡", hi "कैलोरी" (or "Cal" where space is tight, e.g. in a
  figure like "%lld Cal" in a widget → zh "%lld 千卡", hi "%lld कैलोरी").
- "g" grams: keep "g" in fr/es/hi; zh "克" in sentences, "g" in compact figures is fine — prefer "克".
- kJ, kg, lb, mL, L, oz, km keep their symbols. "min" → fr "min", es "min", zh "分钟", hi "मिनट".
- Macro words: Protein / Carbs / Fat / Fibre / Sugar / Sodium / Saturated fat →
  fr Protéines / Glucides / Lipides / Fibres / Sucres / Sodium / Gras saturés;
  es Proteína / Carbohidratos / Grasa / Fibra / Azúcar / Sodio / Grasa saturada;
  zh 蛋白质 / 碳水 / 脂肪 / 膳食纤维 / 糖 / 钠 / 饱和脂肪;
  hi प्रोटीन / कार्ब्स / फ़ैट / फ़ाइबर / शुगर / सोडियम / सैचुरेटेड फ़ैट.
- "macros" (the three together) → fr "macros", es "macros", zh "宏量营养素" (or "三大营养素" in long text; "宏量" alone is wrong), hi "मैक्रोज़".

## Glossary (use consistently)
| English | fr | es | zh-Hans | hi |
|---|---|---|---|---|
| log (verb: record food) | consigner / ajouter (to the journal) — prefer "Ajouter" on buttons, "consigner" in sentences | registrar | 记录 | लॉग करना |
| log (noun: food diary) | journal | registro | 记录 | लॉग |
| Today (tab) | Aujourd’hui | Hoy | 今天 | आज |
| Find (tab) | Trouver | Buscar | 发现 | खोजें |
| Progress (tab) | Progrès | Progreso | 进度 | प्रगति |
| My foods | Mes aliments | Mis alimentos | 我的食物 | मेरे खाने |
| Settings | Réglages | Ajustes | 设置 | सेटिंग्स |
| meal | repas | comida | 一餐 / 餐 | खाना / मील |
| restaurant | restaurant | restaurante | 餐厅 | रेस्टोरेंट |
| order (what you buy) | commande | pedido | 点单 | ऑर्डर |
| serve / serving | portion | porción | 份 | सर्विंग |
| target (daily goal) | objectif | objetivo | 目标 | लक्ष्य |
| left (remaining) | restant(s) | restante(s) / te quedan | 剩余 | बाकी |
| streak | série | racha | 连续打卡 | स्ट्रीक |
| check-in (weekly) | bilan | revisión | 每周复盘 | चेक-इन |
| weigh-in | pesée | pesaje | 称重 | वज़न |
| pin / pinned | épingler / épinglé | fijar / fijado | 置顶 | पिन करें / पिन किए गए |
| barcode | code-barres | código de barras | 条形码 | बारकोड |
| nutrition label | étiquette nutritionnelle | etiqueta nutricional | 营养成分表 | न्यूट्रिशन लेबल |
| colour pack | ensemble de couleurs | paquete de colores | 配色包 | कलर पैक |
| widget | widget | widget | 小组件 | विजेट |
| maintenance (calories) | maintien | mantenimiento | 维持热量 | मेंटेनेंस |
| recipe | recette | receta | 食谱 | रेसिपी |
| share | partager | compartir | 分享 | शेयर करें |
| Premium (feature lock label) | Premium | Premium | 高级版 | प्रीमियम |
| Breakfast / Lunch / Dinner / Snacks | Déjeuner / Dîner / Souper / Collations | Desayuno / Almuerzo / Cena / Snacks | 早餐 / 午餐 / 晚餐 / 加餐 | नाश्ता / लंच / डिनर / स्नैक्स |

## Format specifiers (critical)
Keys contain `%@` (text), `%lld` (whole number), `%f`/`%.1f` (decimal). Your translation MUST contain exactly the same
specifiers, the same number of times. If the word order must change and there are two or more specifiers, use positional
forms: `%1$@`, `%2$lld` (number = order in the English key). Never translate, add or drop a specifier. Keep `\n` line
breaks, `**bold**` / `*italic*` Markdown markers, `^[…](inflect: true)` syntax, and leading/trailing spaces or punctuation
like "·" exactly as in the key where they matter for layout.

## Plurals
If the key has exactly ONE number specifier (`%lld`) and the wording depends on the count (items, days, foods, weeks,
times, Cal is NOT plural), return an object instead of a string:
- fr: {"one": "…", "other": "…"} — French "one" covers 0 and 1.
- es: {"one": "…", "other": "…"}
- hi: {"one": "…", "other": "…"}
- zh-Hans: plain string (no plural forms).
- en-US: only if the English needs it, e.g. "%lld days" → {"one": "%lld day", "other": "%lld days"}; otherwise null.
Each plural form must still contain the `%lld` (the "one" form may drop it, e.g. "Un jour", only if natural).

## Output format
Return a JSON object mapping each English key exactly as given → translation (string, plural object, or null for
"identical to English" — only use null for en-US, or for strings that are only a brand/number/symbol). Valid JSON, UTF-8,
no comments, every key from the chunk present.
