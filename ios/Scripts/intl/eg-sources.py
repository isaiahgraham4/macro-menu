#!/usr/bin/env python3
"""Egypt: KFC, McDonald's and Calories -> eg-kfc-source.json, eg-mcd-source.json, eg-calories-source.json (see SOURCE-FORMAT.md).

The rows below were read in a browser on 28 Dec 2026 and are kept here as published:
  KFC         "Nutritional Values | Egypt Market" sheet (2 pages, undated). KFC Egypt's own site refuses visitors from Australia
              (403), so it was read from a public copy: https://www.scribd.com/document/798521492/NUTRITIONAL-INFO-EGYPT
  McDonald's  the nutrition panel on every item page linked from https://mcdonalds.eg/eat/menu/page/full-menu
  Calories    item descriptions on the chain's own ordering site, https://order.calories-eg.com/
KFC_SHA and MCD_SHA are the first 16 digits of the SHA-256 worked out in the browser from the page itself, so a slip in these
tables stops the script.

No allergens for any of them: McDonald's Egypt leaves its table empty for items such as the Beefburger and McNuggets, KFC's
sheet is undated and gives none for its sides, and Calories publishes none.

Run: python3 ios/Scripts/intl/eg-sources.py
"""
import hashlib
import json
import pathlib
import re

HERE = pathlib.Path(__file__).parent
CHECKED = '2026-12-28'

# name | serving | kcal fat sat trans cholesterol sodium salt carbs fibre sugars added-sugar protein
KFC_SHA = 'a1934ea965af9327'
KFC = """Rib OR|1 Pc|483.2 25.4 8.0 0.0 104.8 1334.7 3.4 23.3 0.0 0.0 0.0 40.2
Rib OR|1 Pc|332.4 14.3 6.1 0.0 56.2 686.9 1.7 4.8 7.3 0.0 0.0 46.1
Wing OR|1 Pc|249.0 13.7 5.9 0.0 0.0 1078.8 2.7 7.6 2.5 0.0 0.0 23.8
Keel OR|1 Pc|322.5 13.0 5.6 0.0 30.6 948.6 2.4 3.1 3.9 0.0 0.0 48.3
Drumstick OR|1 Pc|250.7 11.9 5.1 0.0 21.2 717.1 1.8 7.2 4.3 0.0 0.0 28.7
Thigh OR|1 Pc|351.8 18.9 7.5 0.1 21.2 1158.3 2.9 3.1 4.1 0.0 0.0 42.7
Strip OR|1 Pc|122.0 5.6 2.6 0.0 0.0 235.0 0.6 4.7 1.8 0.0 0.0 12.9
Rib HS|1 Pc|523.4 28.4 12.5 0.1 45.8 1555.5 4.0 16.4 5.2 0.0 0.0 50.4
Wing HS|1 Pc|229.7 12.5 5.2 0.0 0.0 597.6 1.5 10.8 2.6 0.0 0.0 18.4
Keel HS|1 Pc|301.4 12.7 5.5 0.0 20.8 761.1 1.9 18.0 4.1 0.0 0.0 28.7
Drumstick HS|1 Pc|307.3 16.2 0.1 0.1 13.4 798.0 2.0 17.1 3.1 0.0 0.0 23.3
Thigh HS|1 Pc|515.6 30.2 13.7 0.1 0.0 1393.2 3.5 28.0 5.3 0.0 0.0 33.0
Strip HS|1 Pc|123.4 5.6 2.7 0.0 0.0 427.7 1.1 7.8 2.0 0.0 0.0 10.3
Zinger Sandwich|1 Pc|583.6 18.1 7.1 0.1 10.7 888.0 2.3 62.4 7.4 0.0 0.0 42.8
Zinger Monster Sandwich|1 Pc|1274.0 50.5 19.6 0.2 53.9 2940.0 7.5 110.8 17.1 0.0 0.0 94.1
Fillet Monster Sandwich|1 Pc|1043.3 30.0 12.0 0.1 32.6 2778.2 7.1 93.4 17.8 0.0 0.0 100.0
Mighty Zinger Sandwich|1 Pc|906.6 35.1 12.6 0.0 22.9 1640.0 4.2 74.5 9.7 0.0 0.0 73.0
Twister Sandwich OR|1 Pc|480.0 18.0 6.4 0.1 10.1 506.0 1.3 20.5 7.8 0.0 0.0 59.0
Twister Sandwich Spicy|1 Pc|557.6 17.7 6.3 0.1 16.2 1530.0 3.9 32.8 7.5 0.0 0.0 66.7
Chicken Fillet Sandwich|1 Pc|476.8 11.1 3.9 0.0 13.2 1617.0 4.1 42.5 8.6 0.0 0.0 51.6
Fillet Supreme|1 Pc|529.5 14.5 5.3 0.0 13.2 1837.5 4.7 42.6 6.8 0.0 0.0 57.2
Zinger Supreme|1 Pc|537.0 13.2 5.1 0.0 14.7 1493.1 3.8 35.1 7.4 0.0 0.0 69.5
Fries - Medium|Medium|339.6 14.0 6.5 0.0 0.0 588.6 1.5 49.7 2.1 0.0 0.0 3.6
Fries - Large|Large|433.1 17.8 8.3 0.1 0.0 750.6 1.9 63.4 2.6 0.0 0.0 4.6
Fries - Family|Family|863.1 35.6 16.5 0.1 0.0 1495.8 3.8 126.3 5.3 0.0 0.0 9.2
Coleslaw - Small|Small|96.3 1.7 0.3 0.0 7.3 246.1 0.6 19.5 1.2 4.0 0.0 0.8
Coleslaw - Large|Large|255.6 4.4 0.7 0.0 19.3 653.2 1.7 51.8 3.1 10.5 0.0 2.1
Dinner Roll (Bun)|1 Pc|71.0 0.1 0.0 0.0 0.0 70.0 0.2 15.1 0.8 0.0 0.0 2.5
Shrimp|5 Pcs|225.9 10.3 5.0 0.0 0.0 792.0 2.0 15.0 1.9 0.0 0.0 18.3
Rice with Breast|1 Pc|364.5 6.7 3.3 0.0 0.0 1580.0 4.0 68.1 2.7 0.0 0.0 8.0
Plain Rice|Regular|365.4 5.4 2.7 0.0 12.0 1398.7 3.6 74.0 3.1 0.0 0.0 5.2
Cheese Sauce - Small|Small|125.1 8.8 5.1 0.3 0.0 4.3 0.1 6.6 0.0 3.3 0.0 5.0
Cheese Sauce - Medium|Medium|273.0 19.2 11.2 0.6 0.0 9.5 0.3 14.4 0.0 7.2 0.0 10.8
Tomia Sauce|Regular|145.0 6.6 0.9 0.1 0.0 335.0 0.9 21.1 1.6 0.0 0.0 0.4
Tomia Sauce - Medium|Medium|272.6 12.3 1.7 0.2 0.0 629.8 1.6 39.6 2.9 0.0 0.0 0.8
Dynamite Sauce|Regular|137.8 13.9 1.1 0.0 0.0 333.0 0.8 3.6 0.0 1.1 0.7 0.3
Sweet Chili Sauce|Regular|53.8 0.5 0.0 0.0 0.0 63.6 0.2 13.4 0.1 12.8 10.4 0.2
BBQ Rizo Sauce|Regular|56.2 0.1 0.0 0.0 0.0 380.0 1.0 13.5 0.0 1.8 1.8 0.5
Spicy Rizo Sauce|Regular|61.2 0.0 0.0 0.0 0.0 570.0 1.4 14.4 0.4 3.2 0.0 0.9
Pepsi - Can|Can|131.1 0.0 0.0 0.0 0.0 5.7 0.0 34.3 0.0 34.3 0.0 0.0
Diet Pepsi - Can|Can|1.0 0.0 0.0 0.0 0.0 38.9 0.1 0.0 0.0 0.0 0.0 0.0
Mirinda - Can|Can|62.4 0.0 0.0 0.0 0.0 34.3 0.1 15.6 0.0 15.6 0.0 0.0
Mountain Dew - Can|Can|146.7 0.0 0.0 0.0 0.0 34.3 0.1 37.5 0.0 37.5 0.0 0.0
7 Up - Can|Can|59.3 0.0 0.0 0.0 0.0 74.9 0.2 15.6 0.0 15.6 0.0 0.0
Pepsi - Extra Large|1L|397.3 0.0 0.0 0.0 0.0 17.1 0.0 104.1 0.0 104.1 0.0 0.0
Diet Pepsi - Extra Large|1L|3.1 0.0 0.0 0.0 0.0 117.9 0.3 0.0 0.0 0.0 0.0 0.0
Mirinda - Extra Large|1L|189.2 0.0 0.0 0.0 0.0 104.1 0.3 47.3 0.0 47.3 0.0 0.0
Mountain Dew - Extra Large|1L|444.6 0.0 0.0 0.0 0.0 104.1 0.3 113.5 0.0 113.5 0.0 0.0
7 Up - Extra Large|1L|179.7 0.0 0.0 0.0 0.0 227.0 0.6 47.3 0.0 47.3 0.0 0.0
Pepsi - Family Size|2 L|794.6 0.0 0.0 0.0 0.0 34.2 0.1 208.1 0.0 208.1 0.0 0.0
Diet Pepsi - Family Size|2 L|6.3 0.0 0.0 0.0 0.0 235.8 0.6 0.0 0.0 0.0 0.0 0.0
Mirinda - Family Size|2 L|378.4 0.0 0.0 0.0 0.0 208.1 0.5 94.6 0.0 94.6 0.0 0.0
Mountain Dew - Family Size|2 L|889.2 0.0 0.0 0.0 0.0 208.1 0.5 227.0 0.0 227.0 0.0 0.0
7 Up - Family Size|2 L|359.5 0.0 0.0 0.0 0.0 454.1 1.2 94.6 0.0 94.6 0.0 0.0"""

# name | average weight g | kcal | protein | carbs | fat | saturated | sugars | sodium mg | allergen marks (not used)
MCD_SHA = '8310b74ce91134c4'
MCD = """Big Mac®|230.9|536.82|27.82|52.43|32.48|8.35|9.61|1028.01|cmsgeh
Big Tasty®|367.5|946.97|52.64|56.85|55.87|16.77|7.03|1616.77|cmsgeh
Double Big Tasty®|456|1186|75|53|74|26.4|9|590|
McRoyale®|333.5|880.07|47.45|55.32|51.39|17.87|7.76|1215.65|musgeh
Double McRoyale®|497.8|1351.04|85.35|56.22|85.98|32.57|8.31|2810.85|musgeh
McDouble®|161|385.66|25.5|35.14|21.05|5.94|9.32|956.68|musg
Little Tasty|178.20|405.93|25.36|30.59|25.49|6.58|6.66|890.48|cmsge
Cheeseburger|117|304.53|16.73|33.98|13.52|3.26|8.24|717.98|musg
Double Cheeseburger|168.3|433.51|28.07|34.88|25.18|5.94|8.42|1090.67|musg
Cheeseburger Deluxe|151.1|334.99|16.82|32.95|17.47|3.9|8.95|759.14|musge
Beefburger|102.7|251.9|14.09|33.08|9.37|3.26|8.24|345.28|
Double Beefburger|139.7|328.26|22.78|33.08|16.88|5.94|8.42|690.27|usg
McChicken®|196.74|749.66|17.86|56.34|20.68|5.25|6.22|734.4|usgeh
Double McChicken®|268.88|1197.66|26.87|71.63|30.06|7.92|6.37|994.10|usgeh
Chicken Mac®|241.9|656.31|25.64|61.75|37.11|6.82|5.82|1183.46|
Big Tasty® Chicken|334.16|866.87|46.39|70.52|44.21|5.54|6.83|1499.77|musgeh
Grand Chicken Premier|312.21|854.89|47.08|69.37|44.06|6.5|5.64|1245.37|
Grand Chicken Spicy|284.8|799.21|39.3|71.83|40.86|5.25|5.08|1218.17|musge
Chicken Fillet|228.4|469.34|21.11|56.83|17.4|5.52|10.45|966.75|
Spicy Chicken Fillet|197.2|447.6|20.44|56.97|15.26|5.54|7.41|997.52|
Chicken MACDO®|126.3|350.58|13.12|37.33|16.36|3.44|5.66|576.63|
Spicy Chicken MACDO®|126.3|350.58|13.12|37.33|16.36|3.44|5.66|576.63|
Chicken MACDO® Deluxe|153.2|405.47|15.89|38.56|20.53|3.44|5.98|776.84|
Spicy Chicken MACDO® Deluxe|153.2|405.47|15.89|38.56|20.53|3.44|5.98|776.84|
McNuggets® 4 Pieces|76|229.9|11.552|12.99|14.82|3.04|0|418|
McNuggets® 6 Pieces|114|344.85|17.32|19.49|22.23|4.56|0|627|
McNuggets® 9 Pieces|171|517.275|25.992|29.24|33.345|6.84|0|940.5|
Filet-O-Fish®|151.75|391.94|18.63|40.67|17.04|1.94|5.79|618.9|fmusge
Double Filet-O-Fish®|234.9|585.45|32.03|52.59|27.1|2.77|6.02|893.8|fmusge
McFries®|165|500|5.98|65.5|24.18|2.83|0.17|102.14|
Happy Meal® Cheeseburger|513|795.3|20.94|110.55|30.52|5.25|38.88|831.78|
Happy Meal® Beefburger|498.7|742.68|18.3|109.65|26.37|5.25|38.876|459.084|cusg
Happy Meal® McNuggets® 4 Pieces|472|720.68|15.762|89.56|31.82|5.03|30.636|531.804|
Happy Meal® Chicken MACDO®|522.3|841.36|17.33|113.9|33.36|5.43|36.3|690.43|
Happy Meal® Double Beefburger|535.7|819.04|26.99|109.65|33.88|7.93|39.056|804.074|
Happy Meal® Double Cheeseburger|564.3|924.29|32.28|111.45|42.18|7.93|39.056|1204.474|
Happy Meal® McNuggets® 6 Pieces|510|835.63|21.53|96.06|39.23|6.55|30.636|740.804|
Green Salad|284|273.66|14.19|9.57|20.51|0.05|4.92|33.65|m
Chicken Caesar Salad|212.2|128.75|18.3|4.77|4.72|2.79|2.41|14.59|
Coca-Cola|588|237.728|0|60.564|0|0.0|60.564|0|
Coca-Cola Zero|896|0|0|1|0|0.0|0|53.401|
Sprite|588|264.835|0|65.44|0|0.0|65.44|0|
Fanta|588|259.766|0|64.939|0|0.0|64.939||
Mixology Blue Curaçao|412|239.88|0.01|60.665|0.01|0.0|60.665||
Mixology Strawberry|412|236.55|0|59.665|0|0.0|59.665||
Mixology Passion Fruit|412|236.55|0|59.665|0|0.0|59.665||
Orange Juice|448|222.8||48.83|||48.83|67.2|
Water|600|0|0|NA|0|0.0|0|6.5|
Chocolate Milkshake|270|341.87|11.36|56.82|8.66|2.54|51.18|241.38|
Vanilla Milkshake|270|328.17|10.67|54.98|8.3|2.37|52.67|179.74|
Strawberry Milkshake|270|339.65|10.73|57.55|8.36|2.37|54.71|189.04|
Ice Cream Cone|89|129.86|3.72|20.89|3|1.87|16.15|54.82|m
Chocolate Fudge Sundae|168|276.95|6.66|43.51|7.62|3.98|44.97|111.72|m
Caramel Sundae|168|282.2|5.94|48.89|6.08|3.72|36.76|147.56|
Strawberry Sundae|168|240.02|5.49|41.47|4.9|2.94|39.12|86.8|m
Oreo McFlurry®|202|331.24|7.916|49.4|10.07|5.522|42.262|361.02|
Apple Pie|81|246.84|1.86|29.08|13.93|2.84|10.85|174.15|
Egg McMuffin®|132.05|274.39|18|24.3|12.3|0.53|1.72|637.97|
McFalafel|168.45|357.98|9.38|55.8|8.94|2.88|3.14|765.77|
Hash Browns|57|117.42|0.89|12.47|7.13|0.54|0.09|285|
Chicken McMuffin®|124.6|363.221|15.7275|32.6219|19.755|3.128|1.746|704.2|cmusge
Spicy Chicken McMuffin®|124.6|363.221|15.7275|32.6219|19.755|3.128|1.746|704.2|cmusge
Chicken McMuffin® with Egg|176.6|445.9|22.7|2.94|25.84|3.13|1.75|792.6|cmusge
Spicy Chicken McMuffin® with Egg|176.6|445.9|22.7|32.68|25.84|3.13|1.75|792.6|musge
Egg & Cheese Wrap|190.05|410.95|23.62|36.06|18.6|0.9|1.56|1003.27|
Big Breakfast|185|327.09|25.41|22.6|15.65|1.28|1.51|642.1|msge"""

# name | category | kcal | protein | carbs | fat | meat. Every item whose description gives all four figures.
CALORIES = """High Protein Double Grilled Chicken Meal|main|583|70|51|10|chicken
High Protein Chicken Mushroom|main|630|72|51|14|chicken
High Protein Shish Tawook Meal|main|583|70|51|10|chicken
High Protein Shrimp Meal|main|593|70|58|10|seafood
High Protein Double Steak Mushroom Meal|main|836|51|51|48|beef
High Protein Beef Lobya|main|822|54|45|48|beef
Chicken Lemon & Rice|main|502|38|69|6|chicken
Chicken Mushroom Meal|main|599|43|83|10|chicken
Gravy Chicken Mushroom|main|615|43|85|11|chicken
Creamy Lemon Parsley Chicken|main|598|43|86|8|chicken
Beef Peas & Carrots|main|680|33|77|27|beef
Beef Stew|main|705|32|75|31|beef
Beef Fasolya|main|743|39|87|26|beef
Beef & Green Beans|main|650|32|74|26|beef
Egyptian Beef Fatteh|main|600|31|57|27|beef
Beef Potato|main|706|32|81|28|beef
Potato Grilled Chicken Meal|main|579|39|81|10|chicken
Peas & Carrots Grilled Chicken Breast Meal|main|553|40|77|8|chicken
Peas & Carrots Kofta Meal|main|758|25|77|38|
Shrimp Meal|main|598|48|87|10|seafood
Fish Fillet Meal|main|624|26|97|15|fish
Super Red Caesar Salad|main|415|46|41|8|chicken
Super Chicken Caesar Salad|main|350|46|15|12|chicken
Shrimp Caesar Salad|main|237|29|15|8|seafood
Burger|main|580|34|32|34|
Mixed Berry Cheesecake|sweet|384|6|41|23|
Cherry Cheesecake|sweet|393|6|44|23|
Strawberry Cheesecake|sweet|390|6|43|23|"""


def sha(text):
    return hashlib.sha256(text.encode()).hexdigest()[:16]


def item(name, cat, serve, cal, p, c, f, meat=None, **more):
    return {'name': name, 'cat': cat, 'serve': serve, 'cal': cal, 'kj': None, 'p': p, 'c': c, 'f': f,
            'sat': more.get('sat'), 'sugar': more.get('sugar'), 'fibre': more.get('fibre'), 'sodium': more.get('sodium'), 'salt': None,
            'contains': None, 'may': None, 'vg': None, 'meat': meat}


def kfc():
    rows = [r.split('|') for r in KFC.split('\n')]
    assert sha('\n'.join(r[2] for r in rows)) == KFC_SHA, 'KFC table differs from the sheet'
    out = []
    for name, size, figures in rows:
        cal, fat, sat, _, _, sodium, _, carbs, fibre, sugar, _, protein = map(float, figures.split())
        # Rib OR is printed twice with different figures; "Rice with Breast" has 8 g protein, so it can't include the breast; 2 L bottles are shared.
        if name in ('Rib OR', 'Rice with Breast') or size == '2 L':
            continue
        meat, cat, serve = None, 'main', '1 serving'
        piece = re.fullmatch(r'(Wing|Keel|Drumstick|Thigh|Strip|Rib) (OR|HS)', name)
        if piece:
            name = f"{ {'OR': 'Original Recipe', 'HS': 'Hot & Spicy'}[piece[2]] } {piece[1]}"
            serve, meat = '1 piece', ['chicken']
        elif re.search(r'Sandwich|Supreme', name):
            name = name.replace('Sandwich OR', 'Sandwich (Original Recipe)').replace('Sandwich Spicy', 'Sandwich (spicy)')
            serve, meat = '1 sandwich', ['chicken']
        elif name == 'Shrimp':
            name, serve, meat = 'Shrimp (5 pc)', '5 pieces', ['seafood']
        elif 'Sauce' in name:
            cat, serve = 'extra', size.lower()
            base = re.sub(r' Sauce.*', '', name)
            name = f'Dipping Sauce: {base}' + (f' ({size.lower()})' if ' - ' in name else '')
        elif size in ('Can', '1L'):
            cat, serve = 'drink', {'Can': '1 can', '1L': '1 L'}[size]
            name = f"{name.split(' - ')[0]} ({ {'Can': 'can', '1L': '1 L'}[size] })"
        else:
            cat, serve = 'side', '1 roll' if 'Roll' in name else size.lower()
            name = 'Dinner Roll' if 'Roll' in name else re.sub(r' - (\w+)$', lambda m: f' ({m[1].lower()})', name)
        if name.startswith('Dipping Sauce: Cheese'):
            sodium = None                                # 4 mg printed beside 0.1 g salt
        if name == 'Hot & Spicy Drumstick':
            sat = None                                   # 0.1 g of 16.2 g fat, against 5 g or more in every other piece
        if sugar == 0 and carbs > 0:
            sugar = None                                 # printed as 0.0 for buns and breading too, so not measured
        out.append(item(name, cat, serve, cal, protein, carbs, fat, meat, sat=sat, sugar=sugar, fibre=fibre, sodium=sodium))
    return out


def mcd():
    assert sha(MCD) == MCD_SHA, "McDonald's table differs from the site"
    out = []
    for line in MCD.split('\n'):
        name, weight, *figures, _ = line.split('|')
        cal, protein, carbs, fat, sat, sugar, sodium = [float(x) if re.fullmatch(r'[\d.]+', x) else None for x in figures]
        name = name.replace('®', '')
        # Water has no carbs figure, Orange Juice no protein or fat; Chicken McMuffin with Egg prints 2.94 g carbs where its spicy twin has 32.68.
        if None in (protein, carbs, fat) or name == 'Chicken McMuffin with Egg':
            continue
        low, cat = name.lower(), 'main'
        if re.search(r'milkshake|coca|sprite|fanta|mixology', low):
            cat = 'drink'
        elif re.search(r'cone|sundae|mcflurry|\bpie\b', low):
            cat = 'sweet'
        elif re.search(r'mcmuffin|breakfast|wrap|hash|falafel', low):
            cat = 'breakfast'
        elif re.search(r'fries|green salad', low):
            cat = 'side'
        serve = f'{float(weight):g} g'
        if low.startswith('happy meal'):
            name, serve = name.replace('Happy Meal ', '') + ' Happy Meal', f'{serve}, whole meal'
        name = re.sub(r'(\d) Pieces', r'\1 pc', name)
        if low == 'coca-cola zero':
            serve = '1 serving'                          # 896 g printed, against 588 g for the other soft drinks
        if name in ('Double Big Tasty', 'Chicken Caesar Salad'):
            sodium = None                                # 590 mg against 1,617 in the single; 15 mg in a dressed chicken salad
        meat = (['fish'] if 'fish' in low else ['chicken'] if re.search(r'chicken|nugget', low) else
                ['beef'] if re.search(r'big mac|tasty|royale|mcdouble|burger', low) else None)
        out.append(item(name, cat, serve, cal, protein, carbs, fat, meat, sat=sat, sugar=sugar, sodium=sodium))
    return out


def calories():
    out = []
    for line in CALORIES.split('\n'):
        name, cat, *figures, meat = line.split('|')
        cal, p, c, f = map(float, figures)
        out.append(item(name, cat, '1 slice' if 'Cheesecake' in name else '1 serving', cal, p, c, f, [meat] if meat else None))
    return out


CHAINS = {
    'eg-kfc': ('KFC', 'Official nutrition sheet', 'https://egypt.kfc.me/',
               "KFC Egypt Nutritional Values, Egypt Market edition (undated), one serve of each item, read from a public copy because KFC Egypt's site "
               "doesn't open outside the region. Calories as published; kilojoules are worked out. KFC lists 0 g sugar for almost everything, so sugar is left "
               "blank there. No allergens: the sheet gives none for its sides. Left out: the Original Recipe Rib (listed twice with different figures), Rice "
               "with Breast (its protein doesn't include the chicken) and 2 L bottles", kfc),
    'eg-mcd': ("McDonald's", 'Official website item pages', 'https://mcdonalds.eg/eat/menu/page/full-menu',
               "mcdonalds.eg item nutrition, average weight and figures per item. Calories as published; kilojoules are worked out. Happy Meals are the whole "
               "meal. No allergens: McDonald's Egypt leaves its allergen table empty for many items. McCafé drinks and cakes have no figures. Items whose "
               "energy is more than a third away from their macros are left out (McChicken, Double McChicken)", mcd),
    'eg-calories': ('Calories', 'Official online menu', 'https://order.calories-eg.com/',
                    "Calories (Cairo) online menu, every item whose description gives calories, protein, carbs and fat. Kilojoules are worked out. Items listed "
                    "with calories only are left out. No allergens published", calories),
}

if __name__ == '__main__':
    for chain, (name, how, url, src, rows) in CHAINS.items():
        items = rows()
        (HERE / f'{chain}-source.json').write_text(json.dumps(
            {'chain': chain, 'name': name, 'how': how, 'url': url, 'src': src, 'checked': CHECKED, 'energy': 'cal', 'halal': True, 'items': items},
            ensure_ascii=False, indent=1) + '\n')
        print(chain, len(items))
