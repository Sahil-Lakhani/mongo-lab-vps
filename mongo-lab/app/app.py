import logging, os, re
from flask import Flask, request, jsonify, render_template_string
from pymongo import MongoClient
from pymongo.errors import OperationFailure
from bson import json_util

# Log every query so there is evidence for the report (view with: docker compose logs app)
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("lab-app")

client = MongoClient(os.environ.get("MONGO_URI", "mongodb://mongo:27017/"), serverSelectionTimeoutMS=3000)
db = client["security_lab"]
app = Flask(__name__)

PAGE = """
<h2>Product search - Experiment 1</h2>
<form action="/search/unsafe"><input name="q" size="50"> <button>Search (UNSAFE $where)</button></form><br>
<form action="/search/safe"><input name="q" size="50"> <button>Search (SAFE)</button></form>
"""

@app.get("/")
def index():
    return render_template_string(PAGE)

# ---------- VULNERABLE: user text is pasted into JavaScript that MongoDB executes ----------
@app.get("/search/unsafe")
def search_unsafe():
    q = request.args.get("q", "")
    js = f"this.status == 'public' && this.name.includes('{q}')"
    log.warning("UNSAFE $where query: %s", js)
    try:
        results = list(db.products.find({"$where": js}, {"_id": 0}).limit(100))
    except OperationFailure as e:
        msg = (e.details or {}).get("errmsg", str(e))
        log.error("MongoDB rejected query: %s", msg)
        return jsonify(error=msg), 400
    return jsonify(query=js, count=len(results), results=results)

# ---------- SAFE: validated input, structured operators, no JavaScript ----------
@app.get("/search/safe")
def search_safe():
    q = request.args.get("q", "")
    if not isinstance(q, str) or len(q) > 50 or not re.fullmatch(r"[\w \-]*", q):
        log.warning("SAFE search rejected input: %r", q)
        return jsonify(error="Invalid search: letters, numbers, spaces and - only, max 50 chars"), 400
    filt = {"status": "public", "name": {"$regex": re.escape(q), "$options": "i"}}
    log.info("SAFE query: %s", filt)
    results = list(db.products.find(filt, {"_id": 0, "internal_note": 0}).limit(100))
    return jsonify(query=str(filt), count=len(results), results=results)

# ---------- VULNERABLE LOGIN: raw JSON goes straight into the query ----------
@app.post("/login/unsafe")
def login_unsafe():
    data = request.get_json(force=True, silent=True) or {}
    query = {"username": data.get("username"), "password": data.get("password")}
    log.warning("UNSAFE login query: %s", query)
    user = db.users.find_one(query)
    if user:
        return jsonify(message="Login successful", user=user["username"], role=user["role"])
    return jsonify(error="Invalid username or password"), 401

# ---------- SAFE LOGIN: type checks, lookup by username, compare in Python ----------
import hmac
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError, InvalidHashError
ph = PasswordHasher()

def password_ok(stored, given):
    # Exp 4: stored passwords are argon2id hashes after the fix; before it they were plaintext.
    if stored.startswith("$argon2"):
        try:
            return ph.verify(stored, given)
        except (VerifyMismatchError, InvalidHashError):
            return False
    return hmac.compare_digest(stored, given)

@app.post("/login/safe")
def login_safe():
    data = request.get_json(force=True, silent=True)
    if not isinstance(data, dict):
        return jsonify(error="Invalid request"), 400
    username = data.get("username")
    password = data.get("password")
    if not isinstance(username, str) or not isinstance(password, str) \
       or not (1 <= len(username) <= 50) or not (1 <= len(password) <= 128):
        log.warning("SAFE login rejected input types: username=%s password=%s", type(username).__name__, type(password).__name__)
        return jsonify(error="Invalid username or password"), 400
    user = db.users.find_one({"username": username}, {"password": 1, "role": 1, "username": 1})
    if not user or not password_ok(user["password"], password):
        log.warning("SAFE login failed for username=%r", username)
        return jsonify(error="Invalid username or password"), 401
    log.info("SAFE login success for %s", username)
    return jsonify(message="Login successful", user=user["username"], role=user["role"])

# ================= Experiment 3: over-privileged database connection =================

# Shows which MongoDB user the app is logged in as, and that user's roles (evidence for the report).
@app.get("/dbuser")
def dbuser():
    info = db.command("connectionStatus")["authInfo"]
    return jsonify(logged_in_as=info["authenticatedUsers"], roles=info["authenticatedUserRoles"])

# ---------- VULNERABLE EXPORT: the caller picks ANY database and collection ----------
# The bug is the same in every stage. HOW MUCH it leaks depends only on the app's database login.
@app.get("/export/unsafe")
def export_unsafe():
    dbname = request.args.get("db", "security_lab")
    coll = request.args.get("collection", "products")
    log.warning("UNSAFE export requested: %s.%s", dbname, coll)
    try:
        docs = list(client[dbname][coll].find({}, {"_id": 0}).limit(20))
    except OperationFailure as e:
        msg = (e.details or {}).get("errmsg", str(e))
        log.error("MongoDB refused export: %s", msg)
        return jsonify(error=msg), 403
    # json_util handles MongoDB-only types (binary IDs, dates) that Flask's jsonify cannot encode
    body = json_util.dumps({"source": f"{dbname}.{coll}", "count": len(docs), "results": docs})
    return app.response_class(body, mimetype="application/json")

# ---------- SAFE EXPORT: fixed database, allow-listed collection, fixed fields ----------
EXPORTABLE = {"products": {"_id": 0, "name": 1, "category": 1, "price": 1}}

@app.get("/export/safe")
def export_safe():
    dbname = request.args.get("db", "security_lab")
    coll = request.args.get("collection", "products")
    if dbname != "security_lab" or coll not in EXPORTABLE:
        log.warning("SAFE export rejected: %r.%r", dbname, coll)
        return jsonify(error="Export not allowed"), 400
    docs = list(db[coll].find({"status": "public"}, EXPORTABLE[coll]).limit(20))
    return jsonify(source=f"security_lab.{coll}", count=len(docs), results=docs)

# ================= Experiment 4: sensitive field exposure =================

# ---------- VULNERABLE PROFILE: returns the WHOLE user document ----------
@app.get("/profile/unsafe")
def profile_unsafe():
    user = db.users.find_one({"username": request.args.get("username", "")}, {"_id": 0})
    return jsonify(user) if user else (jsonify(error="Not found"), 404)

# ---------- SAFE PROFILE: allow-list of public fields only ----------
PUBLIC_PROFILE = {"_id": 0, "username": 1, "name": 1, "role": 1}

@app.get("/profile/safe")
def profile_safe():
    user = db.users.find_one({"username": request.args.get("username", "")}, PUBLIC_PROFILE)
    return jsonify(user) if user else (jsonify(error="Not found"), 404)

# ================= Experiment 5: unindexed, unbounded queries (denial of service) =================
import time
from pymongo.errors import ExecutionTimeout

def timed(cursor):
    t = time.perf_counter()
    docs = list(cursor)
    return docs, round((time.perf_counter() - t) * 1000, 1)

# ---------- VULNERABLE ORDERS: any filter, any limit (0 = everything), no time limit ----------
# Nothing stops one request from making MongoDB read and sort the whole collection.
@app.get("/orders/unsafe")
def orders_unsafe():
    filt = {}
    if request.args.get("customer"):
        filt["customer"] = request.args["customer"]
    limit = int(request.args.get("limit", 0))
    log.warning("UNSAFE orders query: %s limit=%s", filt, limit)
    docs, ms = timed(db.orders.find(filt, {"_id": 0}).sort("created_at", -1).limit(limit))
    return jsonify(count=len(docs), took_ms=ms, first=docs[:2])

# ---------- SAFE ORDERS: customer required and validated, max 50 rows, 500 ms time limit ----------
# Fast because of the index {customer: 1, created_at: -1}; the limits stop abuse even without it.
@app.get("/orders/safe")
def orders_safe():
    customer = request.args.get("customer", "")
    limit = request.args.get("limit", "20")
    if not re.fullmatch(r"cust\d{5}", customer) or not limit.isdigit() or not 1 <= int(limit) <= 50:
        log.warning("SAFE orders rejected: customer=%r limit=%r", customer, limit)
        return jsonify(error="customer must look like cust00042 and limit must be 1-50"), 400
    try:
        docs, ms = timed(db.orders.find({"customer": customer}, {"_id": 0})
                         .sort("created_at", -1).limit(int(limit)).max_time_ms(500))
    except ExecutionTimeout:
        log.error("SAFE orders query hit the 500 ms time limit")
        return jsonify(error="Query took too long"), 503
    return jsonify(count=len(docs), took_ms=ms, first=docs[:2])


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
