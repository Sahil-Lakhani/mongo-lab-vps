"""MongoDB security CTF - five challenges, one flag each, plus a flag checker.

This is a DELIBERATELY VULNERABLE teaching app for a university database-security lab. It runs only
on 127.0.0.1 of the lab VPS, with fictional data, and each of the five vulnerable endpoints mirrors
one of the lab's five experiments. There is no scoring: a player finds a flag by exploiting the
endpoint, submits it, and the app says whether it is correct.

Every challenge has its own page (/c1 .. /c5) so it can be played entirely in the browser. The pages
only call the same JSON endpoints a player could call with curl; they add no new way in.

Isolation: the app opens ONE MongoDB connection per challenge, each logged in as a user that can
reach only that challenge's database (challenge 3 also reaches its own secret DB - that is its
lesson). So a successful exploit in one challenge cannot touch another challenge's data or flags.
The flag fingerprints live in a separate metadata database reached by its own read-only connection.

Fair sharing: two challenges can be made to work very hard (c1 runs player JavaScript, c5 can pull
the whole collection). So each connection has a small pool, the heavy queries carry a time limit,
and c1/c5 only run a few heavy requests at once. A busy or stopped query gets a clean 503, and the
other challenges keep working.
"""
import hashlib, logging, os, threading, time
from contextlib import contextmanager, nullcontext
from flask import Flask, request, jsonify, render_template, abort
from pymongo import MongoClient
from pymongo.errors import OperationFailure, ExecutionTimeout, InvalidName, ConnectionFailure

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("ctf")

def conn(uri, pool=4):
    # Small pool per challenge; waiting longer than 2 s for a free connection raises an error
    # (turned into a 503 below) instead of queueing forever.
    return MongoClient(uri, serverSelectionTimeoutMS=3000, maxPoolSize=pool, waitQueueTimeoutMS=2000)

# One connection per challenge, each scoped to its own database by its own login (see seed.js).
C1   = conn(os.environ["C1_URI"])["ctf_c1"]
C2   = conn(os.environ["C2_URI"])["ctf_c2"]
C3C  = conn(os.environ["C3_URI"])          # whole client: challenge 3 names its own db/collection
C4   = conn(os.environ["C4_URI"])["ctf_c4"]
C5   = conn(os.environ["C5_URI"])["ctf_c5"]
META = conn(os.environ["META_URI"])["ctf_meta"]

C1_MAX_MS = 2000      # a $where search that runs longer than this is stopped by MongoDB
C5_MAX_MS = 10000     # generous: a full pull of all 50k orders takes well under a second
C1_SLOTS  = threading.BoundedSemaphore(2)   # at most 2 c1 searches at once
C5_SLOTS  = threading.BoundedSemaphore(2)   # at most 2 big c5 pulls at once (each loads ~50k docs)

app = Flask(__name__)

# ============================ shared helpers ============================

class Busy(Exception):
    pass

@contextmanager
def slot(sem, wait=1.0):
    """Take one of a challenge's few 'heavy query' slots, or give up quickly with Busy (-> 503)."""
    if not sem.acquire(timeout=wait):
        raise Busy()
    try:
        yield
    finally:
        sem.release()

@app.errorhandler(Busy)
def busy(_e):
    return jsonify(error="This challenge is busy right now. Try again in a moment."), 503

@app.errorhandler(ExecutionTimeout)
def too_slow(_e):
    return jsonify(error="Query took too long and was stopped by the database."), 503

@app.errorhandler(ConnectionFailure)        # includes pool-wait timeouts and server-selection timeouts
def db_busy(_e):
    return jsonify(error="Database is busy or unreachable. Try again in a moment."), 503

def find_flag(flag):
    """The one safe flag check: hash the submission, look up the fingerprint. Plain flags are never stored."""
    return META.challenges.find_one({"sha256": hashlib.sha256(flag.encode()).hexdigest()})

def challenge_info(cid):
    info = META.challenges.find_one({"_id": cid}, {"sha256": 0})
    if not info:
        abort(404)
    return info

# ============================ game pages ============================

def render(msg=None, ok=False, solved=None):
    challenges = list(META.challenges.find({}, {"sha256": 0}).sort("order", 1))
    return render_template("index.html", challenges=challenges, msg=msg, ok=ok, solved=solved)

@app.get("/")
def index():
    return render()

@app.get("/c<int:n>")
def challenge_page(n):
    if not 1 <= n <= 5:
        abort(404)
    return render_template(f"c{n}.html", c=challenge_info(f"c{n}"))

# The checker itself is written safely: length check, hash the submission, compare to the stored
# fingerprint. The plaintext flags are never stored, so nothing here can leak them.
@app.post("/submit")
def submit():
    flag = (request.form.get("flag") or "").strip()
    if not (1 <= len(flag) <= 100):
        return render("Enter a flag like CTF{...}.", False), 400
    hit = find_flag(flag)
    if not hit:
        log.info("submit: wrong flag")
        return render("Not correct. Keep trying.", False)
    log.info("submit: correct flag for %s", hit["_id"])
    return render(f"Correct! You solved challenge {hit['order']}: {hit['title']}.", True, hit["_id"])

# Same check as /submit, as JSON, for the flag box on each challenge page.
@app.post("/c<int:n>/verify")
def verify(n):
    if not 1 <= n <= 5:
        abort(404)
    data = request.get_json(force=True, silent=True)
    flag = data.get("flag") if isinstance(data, dict) else None
    if not isinstance(flag, str) or not (1 <= len(flag.strip()) <= 100):
        return jsonify(error='Send JSON like {"flag": "CTF{...}"}.'), 400
    hit = find_flag(flag.strip())
    if not hit:
        return jsonify(result="wrong", message="Not correct. Keep trying.")
    if hit["_id"] != f"c{n}":
        return jsonify(result="other", challenge=hit["order"],
                       message=f"That is a real flag, but it belongs to challenge {hit['order']}.")
    return jsonify(result="correct", challenge=n, message=f"Correct! You solved challenge {n}: {hit['title']}.")

# ============================ challenges (DELIBERATELY VULNERABLE) ============================

# ---- Challenge 1: user text is concatenated into JavaScript the server runs via $where ----
@app.get("/c1/search")
def c1_search():
    q = request.args.get("q", "")
    js = f"this.status == 'public' && this.name.includes('{q}')"
    log.warning("c1 $where: %s", js)
    with slot(C1_SLOTS):
        try:
            cur = C1.products.find({"$where": js}, {"_id": 0}).limit(100).max_time_ms(C1_MAX_MS)
            results = list(cur)
        except ExecutionTimeout:        # must come first: ExecutionTimeout is a kind of OperationFailure
            return jsonify(error=f"Search ran longer than {C1_MAX_MS // 1000} s and was stopped."), 503
        except OperationFailure as e:
            return jsonify(error=(e.details or {}).get("errmsg", str(e))), 400
    return jsonify(count=len(results), results=results)

# ---- Challenge 2: the JSON login body is used directly as the query filter ----
@app.post("/c2/login")
def c2_login():
    data = request.get_json(force=True, silent=True) or {}
    if not isinstance(data, dict):
        return jsonify(error="Send a JSON object with username and password."), 400
    query = {"username": data.get("username"), "password": data.get("password")}
    log.warning("c2 login filter: %s", query)
    try:
        user = C2.users.find_one(query)
    except OperationFailure as e:
        return jsonify(error=(e.details or {}).get("errmsg", str(e))), 400
    if not user:
        return jsonify(error="Invalid username or password"), 401
    out = {"message": "Login successful", "user": user["username"], "role": user["role"]}
    if user["role"] == "admin":
        out["admin_note"] = user.get("admin_note")
    return jsonify(out)

# ---- Challenge 3: the caller picks any database + collection the over-privileged login can read ----
@app.get("/c3/export")
def c3_export():
    dbname = request.args.get("db", "ctf_c3")
    coll   = request.args.get("collection", "products")
    log.warning("c3 export: %s.%s", dbname, coll)
    try:
        docs = list(C3C[dbname][coll].find({}, {"_id": 0}).limit(50))
    except InvalidName as e:
        return jsonify(error=f"Invalid name: {e}"), 400
    except OperationFailure as e:
        return jsonify(error=(e.details or {}).get("errmsg", str(e))), 403
    return jsonify(source=f"{dbname}.{coll}", count=len(docs), results=docs)

# What can this app's login see? Lists databases (or one database's collections) using ONLY the
# challenge 3 connection, so it shows exactly the reach of that over-privileged login - no more.
@app.get("/c3/catalog")
def c3_catalog():
    dbname = request.args.get("db")
    try:
        if not dbname:
            res = C3C.admin.command("listDatabases", nameOnly=True, authorizedDatabases=True)
            return jsonify(databases=sorted(d["name"] for d in res["databases"]))
        return jsonify(database=dbname, collections=sorted(C3C[dbname].list_collection_names()))
    except InvalidName as e:
        return jsonify(error=f"Invalid name: {e}"), 400
    except OperationFailure as e:
        status = 403 if e.code == 13 else 400       # 13 = Unauthorized
        return jsonify(error=(e.details or {}).get("errmsg", str(e))), status

# ---- Challenge 4: profile leaks the whole record (incl. weak password hash); login returns the flag ----
@app.get("/c4/users")
def c4_users():
    users = list(C4.users.find({}, {"_id": 0, "username": 1, "name": 1}).sort("_id", 1))
    return jsonify(count=len(users), users=users)

@app.get("/c4/profile")
def c4_profile():
    user = C4.users.find_one({"username": request.args.get("username", "")}, {"_id": 0})
    return (jsonify(user) if user else (jsonify(error="Not found"), 404))

@app.post("/c4/login")
def c4_login():
    data = request.get_json(force=True, silent=True) or {}
    if not isinstance(data, dict):
        return jsonify(error="username and password must be strings"), 400
    username = data.get("username")
    password = data.get("password")
    if not isinstance(username, str) or not isinstance(password, str):
        return jsonify(error="username and password must be strings"), 400
    user = C4.users.find_one({"username": username})
    if not user or user.get("password_md5") != hashlib.md5(password.encode()).hexdigest():
        return jsonify(error="Invalid username or password"), 401
    out = {"message": "Login successful", "user": user["username"]}
    reward = C4.rewards.find_one({"_id": user["username"]})   # only the cracked account has one
    if reward:
        out["flag"] = reward["flag"]
    return jsonify(out)

# ---- Challenge 5: orders query with no enforced bound; the flag is buried deep in the collection ----
@app.get("/c5/orders")
def c5_orders():
    filt = {}
    if request.args.get("customer"):
        filt["customer"] = request.args["customer"]
    try:
        limit = int(request.args.get("limit", 20))  # 0 means "no limit" to pymongo - i.e. everything
    except ValueError:                              # non-numeric input: clean 400, not a crash
        return jsonify(error="limit must be a whole number"), 400
    if not 0 <= limit < 2**31:
        return jsonify(error="limit must be a whole number, 0 or more"), 400
    log.warning("c5 orders: filter=%s limit=%s", filt, limit)
    big = limit == 0 or limit > 1000                # only big pulls need one of the few slots
    with (slot(C5_SLOTS, wait=2.0) if big else nullcontext()):
        t = time.perf_counter()
        try:
            docs = list(C5.orders.find(filt, {"_id": 0}).limit(limit).max_time_ms(C5_MAX_MS))
        except ExecutionTimeout:
            return jsonify(error="query timed out"), 503
        ms = round((time.perf_counter() - t) * 1000, 1)
    memo = next((d["memo"] for d in docs if "memo" in d), None)   # surfaces the planted note if reached
    return jsonify(count=len(docs), took_ms=ms, note=memo, first=docs[:2])


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, threaded=True)
