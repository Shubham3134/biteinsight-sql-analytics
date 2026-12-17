"""
Generates a realistic, synthetic food-delivery dataset (Indian cities, 2025)
for the SQL analytics project. Fixed seed -> same data every run.

Output: ../data/*.csv
"""
import csv
import os
import random
from datetime import date, datetime, timedelta

random.seed(2025)
OUT = os.path.join(os.path.dirname(__file__), "..", "data")
os.makedirs(OUT, exist_ok=True)

CITIES = [
    (1, "Bengaluru", "Karnataka", 1.30),
    (2, "Delhi", "Delhi", 1.25),
    (3, "Mumbai", "Maharashtra", 1.20),
    (4, "Hyderabad", "Telangana", 1.00),
    (5, "Pune", "Maharashtra", 0.80),
    (6, "Kolkata", "West Bengal", 0.70),
]
CUISINES = {
    "North Indian": (["Paneer Butter Masala", "Dal Makhani", "Butter Naan", "Chole Bhature", "Kadai Paneer", "Jeera Rice"], (120, 380)),
    "South Indian": (["Masala Dosa", "Idli Vada", "Uttapam", "Rava Dosa", "Filter Coffee", "Pongal"], (60, 220)),
    "Biryani": (["Chicken Biryani", "Mutton Biryani", "Veg Biryani", "Egg Biryani", "Raita", "Chicken 65"], (150, 450)),
    "Chinese": (["Veg Hakka Noodles", "Chilli Chicken", "Manchurian", "Fried Rice", "Spring Rolls", "Momos"], (110, 320)),
    "Pizza": (["Margherita Pizza", "Farmhouse Pizza", "Pepperoni Pizza", "Garlic Bread", "Pasta Alfredo", "Choco Lava Cake"], (150, 550)),
    "Fast Food": (["Veg Burger", "Chicken Burger", "French Fries", "Wrap", "Cold Coffee", "Sandwich"], (80, 260)),
    "Desserts": (["Gulab Jamun", "Rasmalai", "Brownie", "Ice Cream Tub", "Kulfi", "Cheesecake"], (70, 300)),
}
NONVEG_WORDS = ("Chicken", "Mutton", "Egg", "Pepperoni")
FIRST = ["Aarav", "Vivaan", "Aditya", "Arjun", "Sai", "Reyansh", "Ishaan", "Rohan", "Kabir", "Ananya",
         "Diya", "Saanvi", "Aadhya", "Kavya", "Priya", "Neha", "Pooja", "Riya", "Sneha", "Amit",
         "Rahul", "Vikram", "Sanjay", "Meera", "Nisha", "Karan", "Tanvi", "Harsh", "Simran", "Varun"]
LAST = ["Sharma", "Verma", "Singh", "Kumar", "Gupta", "Reddy", "Iyer", "Nair", "Das", "Patel",
        "Mehta", "Joshi", "Rao", "Banerjee", "Chatterjee", "Khan", "Yadav", "Mishra", "Pillai", "Shah"]
REST_WORDS = ["Spice", "Tandoor", "Dosa", "Biryani", "Wok", "Slice", "Bite", "Sweet", "Curry", "Grill",
              "Masala", "Tadka", "Bowl", "Kitchen", "House", "Corner", "Express", "Junction", "Hub", "Point"]


def wcsv(name, header, rows):
    with open(os.path.join(OUT, name), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(header)
        w.writerows(rows)


# ---- cities
wcsv("cities.csv", ["city_id", "city_name", "state"], [(c[0], c[1], c[2]) for c in CITIES])
city_weight = {c[0]: c[3] for c in CITIES}

# ---- restaurants
restaurants = []
used = set()
rid = 1
for city_id, *_ in CITIES:
    n = int(22 * city_weight[city_id])
    for _ in range(n):
        cuisine = random.choice(list(CUISINES))
        while True:
            name = f"{random.choice(REST_WORDS)} {random.choice(REST_WORDS)}"
            if (name, city_id) not in used and name.split()[0] != name.split()[1]:
                used.add((name, city_id))
                break
        rating = round(min(4.9, max(2.8, random.gauss(4.0, 0.35))), 1)
        lo, hi = CUISINES[cuisine][1]
        cost_for_two = int(round(random.uniform(lo * 1.6, hi * 1.8), -1))
        onboarded = date(2023, 1, 1) + timedelta(days=random.randint(0, 700))
        restaurants.append([rid, name, city_id, cuisine, rating, cost_for_two, onboarded.isoformat()])
        rid += 1
wcsv("restaurants.csv", ["restaurant_id", "restaurant_name", "city_id", "cuisine", "rating", "cost_for_two", "onboarded_on"], restaurants)

# quality multiplier: better-rated restaurants get more orders
rest_pop = {r[0]: (r[4] - 2.5) ** 2 * random.uniform(0.6, 1.4) for r in restaurants}
rest_by_city = {}
for r in restaurants:
    rest_by_city.setdefault(r[2], []).append(r)

# ---- menu items
menu = []
menu_by_rest = {}
mid = 1
for r in restaurants:
    items, (lo, hi) = CUISINES[r[3]]
    chosen = random.sample(items, k=random.randint(4, 6))
    for it in chosen:
        price = int(round(random.uniform(lo, hi), -1))
        veg = 0 if any(w in it for w in NONVEG_WORDS) else 1
        category = "Beverage" if "Coffee" in it else ("Dessert" if r[3] == "Desserts" or it in ("Choco Lava Cake",) else ("Side" if it in ("Raita", "Butter Naan", "Garlic Bread", "French Fries", "Jeera Rice") else "Main"))
        menu.append([mid, r[0], it, category, veg, price])
        menu_by_rest.setdefault(r[0], []).append((mid, price))
        mid += 1
wcsv("menu_items.csv", ["item_id", "restaurant_id", "item_name", "category", "is_veg", "price"], menu)

# ---- customers (clean table) + raw table with dirty rows for the cleaning exercise
customers = []
for cid in range(1, 3001):
    city = random.choices([c[0] for c in CITIES], weights=[c[3] for c in CITIES])[0]
    fn, ln = random.choice(FIRST), random.choice(LAST)
    gender = "F" if fn in ("Ananya", "Diya", "Saanvi", "Aadhya", "Kavya", "Priya", "Neha", "Pooja", "Riya", "Sneha", "Meera", "Nisha", "Tanvi", "Simran") else "M"
    signup = date(2024, 1, 1) + timedelta(days=int(random.betavariate(2, 2) * 700))
    email = f"{fn.lower()}.{ln.lower()}{cid}@example.com"
    customers.append([cid, f"{fn} {ln}", gender, email, city, signup.isoformat()])

raw = [list(c) for c in customers]
dirty = []
for c in random.sample(customers, 60):          # exact duplicates
    dirty.append(list(c))
for c in random.sample(customers, 40):          # messy casing / spaces in name and email
    d = list(c); d[1] = "  " + d[1].upper() + " "; d[3] = d[3].upper(); dirty.append(d)
for c in random.sample(raw, 25):                # missing email in the raw feed
    c[3] = ""
raw.extend(dirty)
random.shuffle(raw)
wcsv("customers_raw.csv", ["customer_id", "full_name", "gender", "email", "city_id", "signup_date"], raw)

# customer behaviour: heavy / medium / light users
cust_freq = {c[0]: random.choices([0.2, 1, 3.5], weights=[0.35, 0.45, 0.20])[0] for c in customers}

# ---- delivery partners
partners = []
pid = 1
for city_id, *_ in CITIES:
    for _ in range(int(35 * city_weight[city_id])):
        fn, ln = random.choice(FIRST[:9] + FIRST[19:]), random.choice(LAST)
        partners.append([pid, f"{fn} {ln}", city_id, random.choices(["Bike", "Scooter", "Bicycle"], [0.6, 0.32, 0.08])[0],
                         (date(2023, 6, 1) + timedelta(days=random.randint(0, 500))).isoformat()])
        pid += 1
wcsv("delivery_partners.csv", ["partner_id", "partner_name", "city_id", "vehicle_type", "joined_on"], partners)
partners_by_city = {}
for p in partners:
    partners_by_city.setdefault(p[2], []).append(p)
partner_speed = {p[0]: random.gauss(0, 3) + (4 if p[3] == "Bicycle" else 0) for p in partners}

# ---- orders + order_items (2025)
HOUR_W = [1, 0.5, 0.3, 0.2, 0.1, 0.1, 0.3, 1.5, 3, 3, 2, 2.5, 6, 8, 6, 3, 2.5, 3, 4.5, 7, 10, 9, 5, 2.5]
MONTH_W = [0.92, 0.88, 0.95, 0.97, 1.0, 1.05, 1.15, 1.1, 1.05, 1.18, 1.22, 1.30]   # monsoon + festive bump
city_ids = [c[0] for c in CITIES]
cust_by_city = {}
for c in customers:
    cust_by_city.setdefault(c[4], []).append(c)

orders, order_items = [], []
oid = 1
start = date(2025, 1, 1)
for day in range(365):
    d = start + timedelta(days=day)
    weekend = d.weekday() >= 5
    n = int(random.gauss(68, 6) * MONTH_W[d.month - 1] * (1.25 if weekend else 1.0))
    for _ in range(n):
        city = random.choices(city_ids, weights=[city_weight[c] for c in city_ids])[0]
        clist = cust_by_city[city]
        cust = random.choices(clist, weights=[cust_freq[c[0]] for c in clist])[0]
        if date.fromisoformat(cust[5]) > d:      # can't order before signup
            continue
        rl = rest_by_city[city]
        rest = random.choices(rl, weights=[rest_pop[r[0]] for r in rl])[0]
        if date.fromisoformat(rest[6]) > d:
            continue
        partner = random.choice(partners_by_city[city])
        hour = random.choices(range(24), weights=HOUR_W)[0]
        ts = datetime(d.year, d.month, d.day, hour, random.randint(0, 59), random.randint(0, 59))
        status = random.choices(["Delivered", "Cancelled", "Refunded"], weights=[0.915, 0.065, 0.02])[0]
        pay = random.choices(["UPI", "Card", "Cash on Delivery", "Wallet"], weights=[0.58, 0.18, 0.14, 0.10])[0]
        peak = hour in (12, 13, 19, 20, 21)
        mins = max(12, int(random.gauss(31 + (6 if peak else 0) + (3 if city in (1, 3) else 0) + partner_speed[partner[0]], 6)))
        # basket
        items = random.sample(menu_by_rest[rest[0]], k=min(len(menu_by_rest[rest[0]]), random.choices([1, 2, 3, 4], [0.35, 0.38, 0.19, 0.08])[0]))
        subtotal = 0
        lines = []
        for item_id, price in items:
            q = random.choices([1, 2, 3], [0.75, 0.2, 0.05])[0]
            subtotal += q * price
            lines.append([oid, item_id, q, price])
        discount = round(subtotal * random.choice([0, 0, 0, 0.1, 0.15, 0.2]), 2) if subtotal > 199 else 0
        fee = 0 if subtotal >= 499 else random.choice([20, 25, 30, 35])
        cust_rating = ""
        if status == "Delivered" and random.random() < 0.62:
            base = 4.6 - max(0, mins - 35) * 0.06 + (rest[4] - 4.0) * 0.5
            cust_rating = max(1, min(5, round(random.gauss(base, 0.7))))
        orders.append([oid, cust[0], rest[0], partner[0] if status != "Cancelled" or random.random() < 0.5 else "",
                       ts.strftime("%Y-%m-%d %H:%M:%S"), status, pay, discount, fee,
                       mins if status != "Cancelled" else "", cust_rating])
        order_items.extend(lines)
        oid += 1

wcsv("orders.csv", ["order_id", "customer_id", "restaurant_id", "partner_id", "order_ts", "status", "payment_method",
                    "discount", "delivery_fee", "delivery_minutes", "customer_rating"], orders)
wcsv("order_items.csv", ["order_id", "item_id", "quantity", "unit_price"], order_items)

print(f"restaurants={len(restaurants)} menu_items={len(menu)} customers={len(customers)} raw_customers={len(raw)} "
      f"partners={len(partners)} orders={len(orders)} order_items={len(order_items)}")
