# Leanrrr App Store optimisation (26 Nov 2026)

Research: Apple's App Store search suggestions (what people type) for AU, NZ, UK, US, CA, MX, IN and SG, and the top 200
results for each candidate term with the top-10 apps' rating counts (how hard the term is). Raw data:
scratchpad `aso/hints.json` and `aso/rank.json` (not kept in the repo).

## Where Leanrrr stands
- **Ranks for almost nothing.** Of ~60 term/store pairs checked, Leanrrr appears once: #49 for "fast food macros" in
  Australia. The name "Leanrrr" carries no keywords, and the name is the strongest ranking field.
- **0 ratings**, and the app never asks for one (no `requestReview` anywhere). Ratings count drives both ranking and
  whether people tap.
- **Big generic terms are out of reach for now.** "calorie counter", "calorie tracker", "macro tracker", "contar calorías":
  the top 10 have a median of 5k (AU) to 100k (US) ratings (MyFitnessPal, MyNetDiary, Lose It!, Fitia, Yazio).
- **The fast-food niche is real and weak.** People type these into App Store search (suggested by Apple):
  - US: *fast food macros, fast food calories, fast food calorie counter, fast food nutrition, high protein fast food,
    low calorie fast food, healthy fast food, healthy eating out, eat out healthy, restaurant calories, menu calories,
    macro friendly*
  - AU / UK / CA: *fast food macros, menu calories, eat out healthy, calorie counter australia, takeaway calories* (UK, AU)
  - MX: *calorias comida rapida, contar calorias, contador de calorias, bajar de peso, comida saludable*
  - CA (French): *compteur de calories, perte de poids, suivi alimentaire, planificateur de repas*
  - SG / US (Chinese): *卡路里, 卡路里计算, 热量, 热量计算, 减肥, 减脂, 饮食记录*
  - India: searches are in English (*calorie tracker indian, diet plan, weight loss*); Hindi-script searches are near zero.

  Who ranks there: MenuFit (55k ratings in the US, 200–1,000 elsewhere) and a handful of tiny apps titled
  "… – Fast Food Macros" (CalorieCap, MacroMate, Fastfoodie, CheatCode: 0–100 ratings each). Outside the US, MenuFit is
  small too. Leanrrr's real menu data can win this niche.

## Which listing each store searches (Apple's table)
| Store | Searches these listings | Leanrrr has |
|---|---|---|
| Australia, New Zealand | English (Australia) + English (U.K.) | AU only |
| United States | English (U.S.) + Spanish (Mexico), Chinese (Simplified), French, + 6 others | ES-MX |
| Canada | English (Canada) + French (Canada) | FR-CA |
| Mexico | Spanish (Mexico) + English (U.K.) | ES-MX |
| UK, South Africa | English (U.K.) | none (falls back to AU) |
| India | English (U.K.) + Hindi + 10 Indian languages | Hindi |
| Singapore | English (U.K.) + Chinese (Simplified) | none |

So **English (U.K.)** is the biggest gap: it is the main listing in the UK, India, Singapore, South Africa and Malaysia,
and a second searched listing in Australia, NZ and Mexico (a second 100-character keyword field for Australia).
**English (Canada)** is Canada's main listing and is missing too.

## Recommended listings
**Entered in App Store Connect on 26 Nov 2026** (version 1.7, not yet submitted): names and subtitles on App Information,
keywords on all eight listings, and new English (U.K.), English (U.S.), English (Canada) and Chinese (Simplified)
listings with description, promotional text, What's New and support/privacy URLs. Screenshots fall back to the English
(Australia) set. Changes go live when 1.7 is approved.

Rules followed: the name carries the top phrase; name, subtitle and keywords never repeat a word within a listing
(Apple combines words across the three); keywords are comma-separated with no spaces, singular, no brand names of
restaurants (Apple rejects other companies' trademarks in keywords); counts are Apple's limits (30 / 30 / 100).

| Listing | Name | Subtitle | Keywords |
|---|---|---|---|
| **English (Australia)** (AU, NZ) | Leanrrr: Fast Food Macros (25) | Healthy Eating Out & Calories (29) | restaurant,menu,counter,tracker,protein,high,low,nutrition,diet,meal,finder,friendly,order,australia (100) |
| **English (U.K.)** *new* (UK, IN, SG, ZA, MY; also searched in AU, NZ, MX) | Leanrrr: Takeaway Calories (26) | Fast Food Macros & Protein (26) | counter,tracker,healthy,eating,out,restaurant,menu,high,low,nutrition,diet,meal,weight,loss,india,uk (100) |
| **English (U.S.)** *new* | Leanrrr: Fast Food Macros (25) | Healthy Eating Out & Calories (29) | restaurant,menu,nutrition,protein,high,low,counter,tracker,friendly,diet,meal,finder,weight,loss (96) |
| **English (Canada)** *new* | Leanrrr: Fast Food Macros (25) | Healthy Eating Out & Calories (29) | restaurant,menu,nutrition,protein,high,low,counter,tracker,friendly,diet,meal,finder,canada (91) |
| **French (Canada)** | Leanrrr – Calories fast-food (28) | Compteur de macros au resto (27) | protéines,repas,santé,suivi,alimentaire,perte,poids,nutrition,menu,restaurant,diète,régime,minceur (98) |
| **Spanish (Mexico)** (MX; also searched in the US) | Leanrrr: Macros Comida Rápida (29) | Contar calorías y proteína (26) | contador,dieta,bajar,peso,saludable,restaurante,menu,nutricion,alta,baja,comer,fuera,sano,gym (93) |
| **Hindi** (searched in India) | Leanrrr: फ़ास्ट फ़ूड कैलोरी (27) | मैक्रोज़, प्रोटीन, डाइट ट्रैकर (30) | indian,diet,plan,weight,loss,calorie,counter,protein,veg,vegetarian,gym,fat,macro,वज़न,डाइट,प्रोटीन (99) |
| **Chinese (Simplified)** *new* (SG; also searched in the US) | Leanrrr - 快餐热量计算与外食减脂 (21) | 卡路里、蛋白质与宏量营养素记录 (15) | 卡路里,热量,减肥,减脂,饮食记录,蛋白质,营养,外卖,餐厅,健身,低卡,高蛋白,食物热量,计算器,卡路里计算,热量计算,健康饮食,汉堡,炸鸡,快餐店,体重 (78) |

Why these:
- **"Leanrrr: Fast Food Macros"** matches the exact phrase people type in AU, US, UK and CA, and every other app using it
  has fewer than 100 ratings. The subtitle adds *healthy eating out* and *calories*, so Apple can also match "healthy
  eating out", "eat out healthy", "fast food calories", "restaurant calories", "menu calories", "low calorie fast food"
  and "high protein fast food" from words spread across the three fields.
- **It also fixes the name clash.** App Store Connect refused "Leanrrr" on its own for English (U.S.) and Chinese; a
  name with a descriptor is unique, so those listings can be saved.
- **English (U.K.)** leads with *takeaway*, the UK and Australian word, and its keywords add *weight, loss, india, uk*,
  so Australia gets words the AU listing has no room for. Indian users read this listing (not the Hindi one) by default.
- **Hindi keywords are mostly English** on purpose: India searches the Hindi listing too, and Indians search in English,
  so it works as extra keyword space (*indian, veg, vegetarian, diet plan, weight loss*).
- **Spanish** targets *comida rápida* and *contar calorías*; the US store searches this listing as well, which reaches
  Spanish-speaking US users.
- The Home Screen name stays "Leanrrr" (that's the app's display name, not the App Store name).

## Next steps beyond the text (ranked)
1. **Ask for ratings.** Add `RequestReviewAction` after a good moment (a streak milestone, a weekly check-in done, the
   5th logged meal), at most a few times a year as Apple allows. With 0 ratings, this matters as much as keywords.
2. ~~Add English (U.K.), English (U.S.), English (Canada) and Chinese (Simplified)~~ done 26 Nov 2026 (UK and Canada
   use the en-US description with British spelling).
3. **Custom product pages with keywords** (App Store Connect → Custom Product Pages): Apple now shows them in search for
   assigned keywords. One page each for "high protein fast food" and "low calorie fast food", with matching screenshots.
4. **Localized screenshot captions** for French, Spanish, Hindi and Chinese (they show the Australian English set today).
5. **Re-check rankings in 4–6 weeks** with the same terms (the scripts are quick to re-run) and swap out keywords that
   don't move.

Optional, more aggressive: the US store also searches the French (France) listing, so a French (France) listing could carry
extra English US keywords. It works but is a grey area; not recommended for now.

Sources: [Apple: App Store localizations](https://developer.apple.com/help/app-store-connect/reference/app-store-localizations/),
[asoagency: cross-localization](https://asoagency.io/blogs/app-store-cross-localization),
[storelit: cross-localization](https://storelit.co/blog/app-store-cross-localization-double-keywords).
