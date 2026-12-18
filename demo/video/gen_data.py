"""Fake-but-believable weekly Retool exports for the calii-ops-app demo.

Writes one CSV per (week, app, scope) in the exact column layout of
app_columns, plus manifest.json describing each file's upload slot.
Every person, order, product event and number is invented.
"""
import csv, json, math, random, datetime as dt
from pathlib import Path

random.seed(20261030)
OUT = Path(__file__).parent / "data"
LAST_WEEK = dt.date(2026, 10, 23)          # last completed Friday
NW = 30
WEEKS = [LAST_WEEK - dt.timedelta(weeks=i) for i in range(NW - 1, -1, -1)]  # 30 weeks

HUBS = {  # id: (label, city, base orders/wk, armadores, repartidores)
    "mh_contry":      ("MH Contry",      "Monterrey",   2350, 7, 6),
    "mh_cumbres":     ("MH Cumbres",     "Monterrey",   1900, 6, 5),
    "mh_san_nicolas": ("MH San Nicolás", "Monterrey",   1650, 6, 5),
    "mh_guadalupe":   ("MH Guadalupe",   "Monterrey",   1400, 5, 4),
    "mh_avicola":     ("MH Avícola",     "Saltillo",    1100, 5, 4),
    "mh_zapopan":     ("MH Zapopan",     "Guadalajara", 1250, 5, 4),
    "mh_condesa":     ("MH Condesa",     "CDMX",         900, 4, 4),
}
CITIES = ["Monterrey", "Saltillo", "Guadalajara", "CDMX"]

FIRST = ["Luis", "Ana", "Jorge", "María", "Carlos", "Fernanda", "Diego", "Sofía", "Miguel", "Valeria",
         "Ricardo", "Daniela", "Alejandro", "Paola", "Eduardo", "Karla", "Andrés", "Mariana", "Héctor",
         "Lucía", "Iván", "Gabriela", "Raúl", "Ximena", "Óscar", "Renata", "Emilio", "Camila", "Rodrigo",
         "Itzel", "Mauricio", "Brenda", "Arturo", "Regina", "Sergio", "Alondra", "Tomás", "Jimena",
         "Gerardo", "Natalia", "Pablo", "Abril", "Rubén", "Elena", "Julio", "Diana", "Adrián", "Fátima",
         "Ernesto", "Montserrat", "Hugo", "Andrea", "Manuel", "Leticia", "Saúl", "Carolina", "Efraín", "Nayeli"]
LAST = ["Treviño", "Garza", "Villarreal", "Cantú", "Salinas", "Elizondo", "Leal", "Benavides", "Montemayor",
        "Rangel", "Zambrano", "Quiroga", "Ochoa", "Padilla", "Arredondo", "Cavazos", "Escamilla", "Tamez",
        "Guajardo", "Ibarra", "Valdez", "Lozano", "Saucedo", "Barrera", "Cárdenas", "Aguilar", "Medrano",
        "Esparza", "Galván", "Ponce", "Rocha", "Serna", "Tovar", "Urías", "Zúñiga", "Bernal", "Corona"]
_used = set()
def person():
    while True:
        n = f"{random.choice(FIRST)} {random.choice(LAST)}"
        if n not in _used:
            _used.add(n); return n

# ── Story arcs, indexed by week 0..11 ─────────────────────────────────────────
def arc(hub, w):
    """Per-hub multipliers so the charts tell a story over 30 weeks."""
    t = w / (NW - 1)
    late = max(0.0, (w - (NW - 13)) / 12)          # 0 until 12 weeks ago, then 0→1
    s = dict(rate=1.0, falt=1.0, late_del=1.0, mna=1.0, vol=1.0 + 0.006 * w)
    s["late"] = late; s["carnes"] = 1.0
    if hub == "mh_cumbres":     # flat, then a climb after re-sorting shelves + reorganising the freezer
        s["rate"] = 0.85 + 0.03 * math.sin(w / 2.5) * (1 - late) + 0.19 * late
        s["falt"] = 1.3 - 0.6 * late; s["carnes"] = 1.6 - 0.9 * late
    if hub == "mh_san_nicolas": s["falt"] = 2.4 if w in (NW - 6, NW - 5) else 1.0                       # spike, then fixed
    if hub == "mh_avicola":     s["late_del"] = 2.6 - 1.7 * t                                         # late deliveries improving
    if hub == "mh_zapopan":     s["vol"] = 0.6 + 0.7 * t                                              # fast-growing hub
    if hub == "mh_condesa":     s["rate"] = 0.78 + 0.14 * t; s["mna"] = 1.6 - 0.6 * t
    if hub == "mh_contry":      s["rate"] = 1.06
    if hub == "mh_guadalupe":   s["rate"] = 0.97 - 0.06 * late
    return s

def jitter(x, pct=0.08):
    return x * random.uniform(1 - pct, 1 + pct)

# ── Rosters (stable across weeks, a couple of hires mid-way) ─────────────────
roster_arm, roster_drv = {}, {}
for h, (_, _, _, na, nd) in HUBS.items():
    roster_arm[h] = [{"id": f"op_{h[3:6]}_{i:02d}", "name": person(), "skill": random.uniform(0.85, 1.15),
                      "care": random.uniform(0.6, 1.5), "start": 0 if i < na - 1 else random.choice([0, 12, 20])}
                     for i in range(na)]
    roster_drv[h] = [{"id": f"dr_{h[3:6]}_{i:02d}", "name": person(), "speed": random.uniform(0.6, 1.6),
                      "start": 0 if i < nd - 1 else random.choice([0, 15])} for i in range(nd)]

# ── Catalog for MNA / faltantes / complaints ─────────────────────────────────
CATALOG = [  # (producto, proveedor, category, unit, price)
    ("Aguacate hass pieza", "MA", "fyv", "Pz", 18.5), ("Plátano tabasco kg", "MA", "fyv", "Kg", 24.0),
    ("Jitomate saladet kg", "MA", "fyv", "Kg", 29.0), ("Limón sin semilla kg", "MA", "fyv", "Kg", 34.0),
    ("Fresa caja 500g", "MA", "fyv", "Pz", 52.0), ("Espinaca baby 200g", "Mr. Lucky", "fyv", "Pz", 38.0),
    ("Mix de lechugas 250g", "Mr. Lucky", "fyv", "Pz", 41.0), ("Mango ataulfo kg", "MA", "fyv", "Kg", 39.0),
    ("Blueberries caja 170g", "MA", "fyv", "Pz", 64.0), ("Huevo blanco 18 pz", "Bachoco Huevo", "fyv", "Pz", 72.0),
    ("Pechuga de pollo 1kg", "Diver Alimentos", "carnes", "Kg", 139.0), ("Jamón de pavo 250g", "Qualtia", "carnes", "Pz", 58.0),
    ("Leche entera 1L", "Lyncott", "carnes", "Pz", 27.0), ("Yogurt griego natural 900g", "Lyncott", "carnes", "Pz", 84.0),
    ("Salchicha de pavo 500g", "Qualtia", "carnes", "Pz", 49.0), ("Queso panela 400g", "Único", "carnes", "Pz", 76.0),
    ("Arrachera marinada 1kg", "Diver Alimentos", "carnes", "Kg", 289.0), ("Pan de caja integral", "Europastry", "carnes", "Pz", 46.0),
    ("Arroz súper extra 1kg", "La Merced Granos", "abarrotes", "Pz", 32.0), ("Frijol negro 1kg", "La Merced Granos", "abarrotes", "Pz", 38.0),
    ("Aceite de aguacate 500ml", "Distribuidora Norte", "abarrotes", "Pz", 119.0), ("Avena en hojuelas 800g", "Distribuidora Norte", "abarrotes", "Pz", 44.0),
    ("Café molido 400g", "Tostadores del Valle", "abarrotes", "Pz", 129.0), ("Galletas de avena 300g", "Distribuidora Norte", "abarrotes", "Pz", 36.0),
    ("Atún en agua 140g", "Distribuidora Norte", "abarrotes", "Pz", 23.0), ("Pasta spaghetti 500g", "Distribuidora Norte", "abarrotes", "Pz", 21.0),
]
NOTAS_FALT = ["agotado", "merma", "error de inventario", "no se encontró en ubicación", "producto dañado", "agotado", "merma"]
COMPLAINTS = [("Mala calidad", "Aguacate hass pieza", "Venían muy maduros"), ("Mala calidad", "Fresa caja 500g", "Algunas con moho"),
              ("Faltante", "Limón sin semilla kg", "No llegó el limón"), ("Mala calidad", "Plátano tabasco kg", "Muy verdes"),
              ("Faltante", "Yogurt griego natural 900g", "No venía en la bolsa"), ("Mala calidad", "Espinaca baby 200g", "Hojas marchitas")]

def write(rel, header, rows, slot):
    p = OUT / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    with p.open("w", newline="", encoding="utf-8") as f:
        wr = csv.DictWriter(f, fieldnames=header)
        wr.writeheader()
        for r in rows:
            wr.writerow({k: ("" if r.get(k) is None else r.get(k)) for k in header})
    manifest.append({"path": rel, **slot})

def b(x): return "true" if x else "false"
def fmt_dt(d, h, m): return f"{d.isoformat()}T{h:02d}:{m:02d}:00.000-06:00"

OP_COLS = ["operator_id","city","geofence","assembler","subdivision","num_assembled","num_orders_with_missing_items",
 "num_orders_with_partial_missing","num_orders_with_full_missing","num_orders_with_bad_quality","num_orders_with_incidents",
 "num_absences_including_justified","num_idle_days","num_tardy","num_tardy_including_justified","issues_comments",
 "issues_order_ids","order_issue_ids","entries_with_missing_assembly_ids","order_total_multiplier","entries_with_missing_barcode_ids",
 "entries_with_missing_expiration_date_ids","num_orders_with_missing_barcode","num_orders_with_missing_expiration_date",
 "num_orders_with_pending_confirmation","num_orders_with_faltante_armador","last_acknowledgement_at","total_num_min_of_assembly",
 "total_idle_time_min","avg_finish_time","avg_start_time","avg_min_per_assembly","backcompat_avg_min_per_assembly",
 "num_assembled_late","percent_assembled_late","num_skus_per_hour_assembly_rate","num_skus_assembled",
 "normalized_num_assembly_minutes","num_absences","receives_bonus","performance_alerts"]
DR_COLS = ["driver_id","driver_name","driver_nickname","hub","orders_for_driver_ids","orders_data","num_orders",
 "num_undelivered_orders","num_assigned_orders","num_late_orders","num_early_orders","num_admin_incidents","num_absences",
 "num_tardy","admin_incidents","client_issues_for_driver","num_orders_with_missing_items","num_orders_with_partial_missing",
 "num_orders_with_full_missing","num_orders_with_bad_quality","num_orders_with_incidents","num_orders_with_three_or_more_wrong",
 "total_num_missing_items","issues_comments","order_issue_ids","num_driver_orders_with_eggs","num_issues_with_eggs",
 "km_per_hr","total_driving_distance_km","delivery_rate_computed_at"]
MNA_COLS = ["Producto","SKU Calii","SKU Proveedor","Código de barras","Tiers","Proveedor","Kg/Pz","Source price","Recibido",
 "MNA (kg/pz)","MNA ($)","MNA (%)","Inventario","1 en N pedidos","Out-of-stock (%)","Consumo / día","Compra deshabilitada",
 "Disponible en app","Hubs out of stock","city","Días de inventario","Represanta X% de merma total"]
RES_COLS = ["Hub","Pedidos (#)","Pendiente entrega (#)","Armadores (#)","Pedidos con faltantes armador (%)","Retrasos armado (%)",
 "Nro. de pedidos / armador / día","Comienzo armado","Finalización armado","Pendiente armado (#)","Repartidores (#)",
 "Retrasos entrega (%)","Nro. de entregas / repartidor / día","Comienzo entregas","Finalización entregas",
 "Pedidos con incidentes clientes (%)","Pedidos con mala calidad (%)","Pedidos con faltantes cliente (%)","AOV","Entregas fallidas (%)"]
FALT_COLS = ["Geofence ID","Hub","Ciudad","Item ID","Producto","Operator ID","Armador","Fecha","Inventario disponible","Notas armador","Anulado"]
PCT_COLS = ["Geofence ID","Hub","Ciudad","Faltante armador (%)"]
INC_COLS = ["Notas","Fecha","Responsable","Operador","Tipo de incidente"]

manifest = []
order_seq = 0
def order_code():
    return f"{random.choice('ABCDEFGHJKLMNPRSTUVWXYZ')}{random.choice('ABCDEFGHJK0123456789')}-{random.choice('ABCDE')}{random.randint(1,9)}-{random.randint(1,9)}"

for w, ws in enumerate(WEEKS):
    wk = ws.isoformat()
    days = [ws + dt.timedelta(days=i) for i in range(7)]
    hub_orders, hub_stats = {}, {}
    falt_events = []
    ops_by_city = {c: [] for c in CITIES}
    drv_by_city = {c: [] for c in CITIES}
    inc_by_city = {c: [] for c in CITIES}

    for h, (label, city, base, _, _) in HUBS.items():
        s = arc(h, w)
        orders = int(jitter(base * s["vol"], 0.05))
        hub_orders[h] = orders
        arms = [a for a in roster_arm[h] if a["start"] <= w]
        shares = [jitter(1, 0.25) for _ in arms]; tot = sum(shares)
        hs = dict(assembled=0, falt=0, late=0, quality=0, missing=0)
        for a, sh in zip(arms, shares):
            n = max(40, int(orders * sh / tot))
            rate = jitter(92 * a["skill"] * s["rate"], 0.06)
            skus = int(n * random.uniform(9, 13))
            minutes = skus / rate * 60
            falt = int(round(n * 0.045 * a["care"] * s["falt"] * random.uniform(0.6, 1.4)))
            bad_q = int(round(n * 0.022 * random.uniform(0.4, 1.6)))
            missing = int(round(n * 0.028 * a["care"] * random.uniform(0.5, 1.5)))
            partial = int(missing * random.uniform(0.6, 0.85)); full = missing - partial
            incidents = bad_q + missing + random.randint(0, 2)
            late_pct = max(0.0, min(30.0, random.gauss(7, 3) / s["rate"]))
            late_n = int(n * late_pct / 100)
            abs_ = random.choice([0, 0, 0, 0, 1, 1, 2]); tardy = random.choice([0, 0, 0, 1, 1, 2, 3])
            comments = [f"{c[0]} | {c[1]} | {c[2]}" for c in random.sample(COMPLAINTS, k=min(len(COMPLAINTS), max(0, incidents // 3)))]
            hs["assembled"] += n; hs["falt"] += falt; hs["late"] += late_n; hs["quality"] += bad_q; hs["missing"] += missing
            ops_by_city[city].append({
                "operator_id": a["id"], "city": city, "geofence": label, "assembler": a["name"], "subdivision": "General",
                "num_assembled": n, "num_orders_with_missing_items": missing, "num_orders_with_partial_missing": partial,
                "num_orders_with_full_missing": full, "num_orders_with_bad_quality": bad_q, "num_orders_with_incidents": incidents,
                "num_absences_including_justified": abs_ + random.choice([0, 0, 1]), "num_idle_days": random.choice([0, 0, 1]),
                "num_tardy": tardy, "num_tardy_including_justified": tardy + random.choice([0, 0, 1]),
                "issues_comments": json.dumps(comments, ensure_ascii=False), "issues_order_ids": "[]", "order_issue_ids": "[]",
                "entries_with_missing_assembly_ids": "[]", "order_total_multiplier": round(random.uniform(0.95, 1.05), 3),
                "entries_with_missing_barcode_ids": "[]", "entries_with_missing_expiration_date_ids": "[]",
                "num_orders_with_missing_barcode": random.randint(0, 4), "num_orders_with_missing_expiration_date": random.randint(0, 3),
                "num_orders_with_pending_confirmation": random.randint(0, 2), "num_orders_with_faltante_armador": falt,
                "last_acknowledgement_at": fmt_dt(days[-1], 21, random.randint(0, 59)),
                "total_num_min_of_assembly": round(minutes * 1.1, 1), "total_idle_time_min": round(random.uniform(60, 400), 1),
                "avg_finish_time": f"{random.randint(20,22)}:{random.randint(0,59):02d}", "avg_start_time": f"0{random.randint(7,8)}:{random.randint(0,59):02d}",
                "avg_min_per_assembly": round(minutes / n, 2), "backcompat_avg_min_per_assembly": round(minutes / n * 1.05, 2),
                "num_assembled_late": late_n, "percent_assembled_late": round(late_pct, 2),
                "num_skus_per_hour_assembly_rate": round(rate, 2), "num_skus_assembled": skus,
                "normalized_num_assembly_minutes": round(minutes, 1), "num_absences": abs_,
                "receives_bonus": b(rate > 95 and falt / n < 0.04), "performance_alerts": "",
            })
            for _ in range(falt):
                prod = random.choice(CATALOG)
                note = random.choice(NOTAS_FALT)
                if h == "mh_cumbres" and random.random() < 0.38 * (1 - s["late"]) + 0.04: note = "no se encontró en ubicación"
                inv = 0 if note == "agotado" else random.choice([0, 1, 2, 3, 5, 8])
                d = random.choice(days)
                falt_events.append({"Geofence ID": 100 + list(HUBS).index(h), "Hub": label, "Ciudad": city,
                    "Item ID": f"it_{random.randint(10000, 99999)}", "Producto": prod[0], "Operator ID": a["id"],
                    "Armador": a["name"], "Fecha": fmt_dt(d, random.randint(8, 20), random.randint(0, 59)),
                    "Inventario disponible": inv, "Notas armador": note, "Anulado": "No"})

        # Drivers
        drvs = [d for d in roster_drv[h] if d["start"] <= w]
        dshares = [jitter(1, 0.2) for _ in drvs]; dtot = sum(dshares)
        dl = dict(late=0, undel=0, n=0)
        for d, sh in zip(drvs, dshares):
            n = max(30, int(orders * sh / dtot))
            late_rate = min(0.35, 0.045 * d["speed"] * s["late_del"])
            orders_data, late = [], 0
            for i in range(n):
                day = random.choice(days)
                win = random.randint(9, 19)
                mins = random.gauss(-4, 6)
                if random.random() < late_rate:
                    mins = random.uniform(11, 75)
                late += mins > 10
                start = dt.datetime(day.year, day.month, day.day, win - 1, 59, 59)
                delivered = start + dt.timedelta(minutes=random.uniform(20, 115) + max(0, mins))
                orders_data.append({"user_name": "Cliente demo", "delivered_at": delivered.isoformat(timespec="milliseconds") + "-06:00",
                    "delivery_date_str": f"{['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Sep','Oct','Nov','Dic'][day.month-1]}-{day.day}",
                    "delivery_window_start_date_time": start.isoformat(timespec="milliseconds") + "-06:00",
                    "delivery_window_time": f"{(win % 12) or 12}{'am' if win < 12 else 'pm'} - {((win + 2) % 12) or 12}{'am' if win + 2 < 12 else 'pm'}",
                    "minutes_delivered_late_or_early": mins})
            undel = random.choice([0, 0, 0, 1, 1, 2])
            dl["late"] += late; dl["undel"] += undel; dl["n"] += n
            eggs = int(n * random.uniform(0.15, 0.3))
            km = random.uniform(380, 720)
            drv_by_city[city].append({
                "driver_id": d["id"], "driver_name": d["name"], "driver_nickname": d["name"].split()[0], "hub": label,
                "orders_for_driver_ids": "[]", "orders_data": json.dumps(orders_data, ensure_ascii=False), "num_orders": n,
                "num_undelivered_orders": undel, "num_assigned_orders": n, "num_late_orders": late, "num_early_orders": 0,
                "num_admin_incidents": random.choice([0, 0, 1]), "num_absences": random.choice([0, 0, 0, 1]),
                "num_tardy": random.choice([0, 0, 1, 1, 2]), "admin_incidents": "[]", "client_issues_for_driver": "[]",
                "num_orders_with_missing_items": random.randint(0, 3), "num_orders_with_partial_missing": random.randint(0, 2),
                "num_orders_with_full_missing": random.randint(0, 1), "num_orders_with_bad_quality": random.randint(0, 3),
                "num_orders_with_incidents": random.randint(0, 4), "num_orders_with_three_or_more_wrong": 0,
                "total_num_missing_items": random.randint(0, 4), "issues_comments": "[]", "order_issue_ids": "[]",
                "num_driver_orders_with_eggs": eggs, "num_issues_with_eggs": int(eggs * random.uniform(0, 0.06)),
                "km_per_hr": round(random.uniform(18, 27), 1), "total_driving_distance_km": round(km, 1),
                "delivery_rate_computed_at": fmt_dt(days[-1], 23, 30)})
            # Entregas erróneas → incidentes rows (Operador = driver name)
            for _ in range(random.choice([0, 0, 0, 1, 1, 2])):
                inc_by_city[city].append({"Notas": f"Entrega errónea pedido {order_code()} — se entregó a otro cliente",
                    "Fecha": fmt_dt(random.choice(days), random.randint(10, 20), random.randint(0, 59)),
                    "Responsable": "supervision@demo.mx", "Operador": d["name"], "Tipo de incidente": "Entrega errónea"})
        hub_stats[h] = (hs, dl, len(arms), len(drvs))

        # MNA per hub
        mna_rows = []
        for i, (prod, prov, cat, unit, price) in enumerate(CATALOG):
            base_waste = {"fyv": 0.07, "carnes": 0.035 * s["carnes"], "abarrotes": 0.01}[cat] * s["mna"]
            rec = round(jitter(orders * random.uniform(0.02, 0.09), 0.2), 1)
            mna_qty = round(rec * base_waste * random.uniform(0.3, 1.8), 2)
            mna_cost = round(mna_qty * price, 2)
            inv = round(rec * random.uniform(0.2, 0.6), 1)
            cons = round(rec / 7, 2)
            mna_rows.append({"Producto": prod, "SKU Calii": f"CAL-{1000 + i}", "SKU Proveedor": f"PRV-{5000 + i}",
                "Código de barras": f"750{random.randint(1000000000, 9999999999)}", "Tiers": random.choice(["A", "B", "C"]),
                "Proveedor": prov, "Kg/Pz": unit, "Source price": price, "Recibido": rec, "MNA (kg/pz)": mna_qty,
                "MNA ($)": mna_cost, "MNA (%)": round(mna_qty / rec * 100, 2) if rec else 0, "Inventario": inv,
                "1 en N pedidos": round(random.uniform(8, 60), 1), "Out-of-stock (%)": round(random.uniform(0, 8), 2),
                "Consumo / día": cons, "Compra deshabilitada": "false", "Disponible en app": "true", "Hubs out of stock": random.randint(0, 2),
                "city": city, "Días de inventario": str(round(inv / cons, 1)) if cons else "", "Represanta X% de merma total": ""})
        write(f"{wk}/mna__{h}.csv", MNA_COLS, mna_rows, {"app_id": "mna", "week_start": wk, "city": None, "hub_id": h})

    for c in CITIES:
        write(f"{wk}/desempeno_operadores__{c}.csv", OP_COLS, ops_by_city[c], {"app_id": "desempeno_operadores", "week_start": wk, "city": c, "hub_id": None})
        write(f"{wk}/desempeno_repartidores__{c}.csv", DR_COLS, drv_by_city[c], {"app_id": "desempeno_repartidores", "week_start": wk, "city": c, "hub_id": None})
        write(f"{wk}/incidentes__{c}.csv", INC_COLS, inc_by_city[c] or [{"Notas": "Sin incidencias relevantes", "Fecha": fmt_dt(days[0], 9, 0), "Responsable": "supervision@demo.mx", "Operador": "", "Tipo de incidente": "Otro"}],
              {"app_id": "incidentes", "week_start": wk, "city": c, "hub_id": None})
        rows = []
        for h, (label, city, *_r) in HUBS.items():
            if city != c: continue
            hs, dl, na, nd = hub_stats[h]; o = hub_orders[h]
            rows.append({"Hub": label, "Pedidos (#)": o, "Pendiente entrega (#)": random.randint(0, 6), "Armadores (#)": na,
                "Pedidos con faltantes armador (%)": round(hs["falt"] / max(hs["assembled"], 1) * 100, 2),
                "Retrasos armado (%)": round(hs["late"] / max(hs["assembled"], 1) * 100, 2),
                "Nro. de pedidos / armador / día": round(o / na / 7, 1), "Comienzo armado": fmt_dt(ws, 7, 30),
                "Finalización armado": fmt_dt(ws, 21, 40), "Pendiente armado (#)": random.randint(0, 8), "Repartidores (#)": nd,
                "Retrasos entrega (%)": round(dl["late"] / max(dl["n"], 1) * 100, 2), "Nro. de entregas / repartidor / día": round(o / nd / 7, 1),
                "Comienzo entregas": fmt_dt(ws, 9, 0), "Finalización entregas": fmt_dt(ws, 22, 10),
                "Pedidos con incidentes clientes (%)": round(random.uniform(2.5, 6.5), 2),
                "Pedidos con mala calidad (%)": round(hs["quality"] / max(hs["assembled"], 1) * 100, 2),
                "Pedidos con faltantes cliente (%)": round(hs["missing"] / max(hs["assembled"], 1) * 100, 2),
                "AOV": round(random.gauss(612, 25), 2), "Entregas fallidas (%)": round(dl["undel"] / max(dl["n"], 1) * 100, 2)})
        write(f"{wk}/resumen_operativo__{c}.csv", RES_COLS, rows, {"app_id": "resumen_operativo", "week_start": wk, "city": c, "hub_id": None})

    write(f"{wk}/faltantes_armador.csv", FALT_COLS, falt_events, {"app_id": "faltantes_armador", "week_start": wk, "city": None, "hub_id": None})
    for app, cat_mult in [("faltantes_hub_general_pct", 1.0), ("faltantes_hub_fyv_pct", 1.6), ("faltantes_hub_carnes_pct", 0.8), ("faltantes_hub_graneles_pct", 0.6)]:
        rows = []
        for h, (label, city, *_r) in HUBS.items():
            hs = hub_stats[h][0]
            rows.append({"Geofence ID": 100 + list(HUBS).index(h), "Hub": label, "Ciudad": city,
                         "Faltante armador (%)": round(hs["falt"] / max(hs["assembled"], 1) * cat_mult * random.uniform(0.9, 1.1), 4)})
        write(f"{wk}/{app}.csv", PCT_COLS, rows, {"app_id": app, "week_start": wk, "city": None, "hub_id": None})

(OUT / "manifest.json").write_text(json.dumps(manifest, indent=1, ensure_ascii=False))
print(len(manifest), "files", "weeks", WEEKS[0], "→", WEEKS[-1])
