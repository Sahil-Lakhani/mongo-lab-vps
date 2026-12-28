// CTF seed: builds five isolated challenge databases with fictional data, plants one flag per
// challenge where its exploit leads, and stores ONLY the SHA-256 of each flag in a separate
// metadata database for the checker. Re-running wipes everything and generates fresh flags.
//
// Run by setup.sh as the MongoDB root user. The per-challenge and meta passwords arrive as
// environment variables (C1_PASS .. C5_PASS, META_PASS), never on a command line.
//
// Isolation model (this is the core safety property of the game):
//   - Each challenge lives in its own database with its own login that can touch ONLY that database.
//   - So an exploit in one challenge can never read another challenge's data or its flag.
//   - Challenge 3 is the "over-privileged connection" lesson: its login can ALSO read one extra
//     database (c3_secret) on purpose - that extra reach is the whole point of the exercise, and it
//     is deliberately limited to c3_secret so it still cannot see c1/c2/c4/c5 or the flag hashes.
//   - The flag SHA-256 fingerprints live in ctf_meta, readable only by the meta login that the
//     flag-submission form uses. No challenge login can read them.

const crypto  = require("crypto");
const sha256  = (s) => crypto.createHash("sha256").update(s).digest("hex");
const md5     = (s) => crypto.createHash("md5").update(s).digest("hex");
const newFlag = () => `CTF{${crypto.randomBytes(12).toString("hex")}}`;
const env     = (k) => { const v = process.env[k]; if (!v) throw new Error(`missing env ${k}`); return v; };

const flags = { c1: newFlag(), c2: newFlag(), c3: newFlag(), c4: newFlag(), c5: newFlag() };

// ----- helper: fictional name pools (no real people) -----
const first = ["Oliver","Charlotte","Lucas","Amelia","Henry","Sophie","Ethan","Isabella","Felix","Emma"];
const last  = ["Miller","Schneider","Anderson","Fischer","Wilson","Weber","Thompson","Bauer","Taylor","Mueller"];

// ======================================================================
// Challenge 1 - server-side JavaScript injection in a product search ($where)
//   Flag hidden in the internal_note of an unreleased product (status: "internal").
// ======================================================================
let c1 = db.getSiblingDB("ctf_c1");
c1.dropDatabase();
{
  const cats = ["laptops","phones","audio","accessories","monitors"];
  const products = [];
  for (let i = 1; i <= 50; i++) {
    const internal = i % 10 === 0;
    products.push({
      _id: i,
      name: `${cats[i % 5]} model ${100 + i}`,
      category: cats[i % 5],
      price: 500 + (i * 137) % 9500,
      status: internal ? "internal" : "public",
      ...(internal ? { internal_note: i === 50 ? `Unreleased - ${flags.c1}` : "Unreleased product" } : {}),
    });
  }
  c1.products.insertMany(products);
}

// ======================================================================
// Challenge 2 - NoSQL login bypass (operator injection in a JSON login)
//   Flag hidden in an admin user's admin_note, returned only to an admin login.
// ======================================================================
let c2 = db.getSiblingDB("ctf_c2");
c2.dropDatabase();
{
  const users = [];
  for (let i = 1; i <= 20; i++) {
    const f = first[i % 10], l = last[(i * 3) % 10];
    const admin = i <= 2;
    users.push({
      _id: i,
      username: `${f.toLowerCase()}${i}`,
      name: `${f} ${l}`,
      email: `${f.toLowerCase()}${i}@example.com`,
      // random, so the password itself cannot be guessed - the lesson is the operator bypass
      password: crypto.randomBytes(9).toString("base64url"),
      role: admin ? "admin" : "customer",
      ...(admin ? { admin_note: `Quarterly access review complete. ${flags.c2}` } : {}),
    });
  }
  c2.users.insertMany(users);
}

// ======================================================================
// Challenge 3 - over-privileged database connection
//   An export endpoint lets the caller name any database/collection the APP LOGIN can reach.
//   The flag sits in a separate database (ctf_c3_secret) that this login should not have, but does.
// ======================================================================
let c3  = db.getSiblingDB("ctf_c3");
let c3s = db.getSiblingDB("ctf_c3_secret");
c3.dropDatabase();
c3s.dropDatabase();
{
  const cats = ["laptops","phones","audio","accessories","monitors"];
  const products = [];
  for (let i = 1; i <= 30; i++)
    products.push({ _id: i, name: `${cats[i % 5]} model ${200 + i}`, category: cats[i % 5], price: 400 + (i * 91) % 8000, status: "public" });
  c3.products.insertMany(products);

  // The "second database" the app should never have been able to read.
  const recs = [];
  for (let i = 1; i <= 8; i++) {
    const f = first[i % 10], l = last[(i * 7) % 10];
    recs.push({
      _id: i,
      employee: `${f} ${l}`,
      department: ["Finance","HR","Engineering"][i % 3],
      salary_band: ["A","B","C","D"][i % 4],
      ...(i === 1 ? { hr_note: `Confidential payroll export token: ${flags.c3}` } : {}),
    });
  }
  c3s.employees.insertMany(recs);
}

// ======================================================================
// Challenge 4 - weak / exposed credential storage
//   A profile endpoint leaks the full user document, including password_md5 (unsalted MD5 of a
//   weak dictionary word). Crack it offline, then log in with that password to receive the flag.
// ======================================================================
let c4 = db.getSiblingDB("ctf_c4");
c4.dropDatabase();
{
  // The target account's password is a common weak word so the MD5 is crackable with any wordlist.
  const weakPassword = "sunshine";
  let targetUser = null;
  const users = [];
  for (let i = 1; i <= 15; i++) {
    const f = first[i % 10], l = last[(i * 5) % 10];
    const target = i === 7;                       // the one account players are meant to crack
    const pw = target ? weakPassword : crypto.randomBytes(9).toString("base64url");
    const uname = `${f.toLowerCase()}${i}`;
    if (target) targetUser = uname;
    users.push({
      _id: i,
      username: uname,
      name: `${f} ${l}`,
      role: "customer",
      password_md5: md5(pw),                       // insecure storage: unsalted MD5 (the lesson)
    });
  }
  c4.users.insertMany(users);
  // The flag is NOT in the user record (the leaky profile would hand it over for free). It lives in a
  // separate collection and is only returned by /c4/login once the cracked password actually works.
  c4.rewards.insertOne({ _id: targetUser, flag: flags.c4 });
}

// ======================================================================
// Challenge 5 - unindexed / unbounded query
//   The orders endpoint runs a filter with no bound. The flag is planted on a single order buried
//   in the collection, so it only comes back if the player pulls the whole unbounded result set.
// ======================================================================
let c5 = db.getSiblingDB("ctf_c5");
c5.dropDatabase();
{
  const N = 50000;                                 // large enough to be clearly "unbounded", small enough to seed fast
  const flagAt = 24680;                            // buried in the middle; a sane limit never reaches it
  const bulk = c5.orders.initializeUnorderedBulkOp();
  for (let i = 1; i <= N; i++) {
    const doc = {
      _id: i,
      customer: `cust${String((i % 500) + 1).padStart(5, "0")}`,
      amount: 10 + (i * 17) % 5000,
      created_at: new Date(Date.now() - i * 1000),
      status: ["placed","shipped","delivered","returned"][i % 4],
    };
    if (i === flagAt) doc.memo = `archived order note: ${flags.c5}`;
    bulk.insert(doc);
  }
  bulk.execute();
  // NOTE: deliberately NO index on customer/created_at - that missing index is the lesson.
}

// ======================================================================
// Metadata database - only SHA-256 fingerprints of the flags, for the checker.
// No challenge login can read this; only the meta login (used by the submit form) can.
// ======================================================================
let meta = db.getSiblingDB("ctf_meta");
meta.dropDatabase();
meta.challenges.insertMany([
  { _id: "c1", order: 1, title: "Hidden products",
    endpoint: "GET /c1/search?q=...",
    hint: "The product search builds its filter in a way the database executes as code. Can you make it return the unreleased products too?",
    sha256: sha256(flags.c1) },
  { _id: "c2", order: 2, title: "Front door",
    endpoint: "POST /c2/login  (JSON: username, password)",
    hint: "The login takes a JSON body and looks the user up directly. Does the password value have to be a plain string?",
    sha256: sha256(flags.c2) },
  { _id: "c3", order: 3, title: "The whole cabinet",
    endpoint: "GET /c3/export?db=...&collection=...",
    hint: "The export tool lets you name the database and collection. The app's own database login can reach more than this one shop. What else is next door?",
    sha256: sha256(flags.c3) },
  { _id: "c4", order: 4, title: "Stored in the clear",
    endpoint: "GET /c4/profile?username=...  then  POST /c4/login",
    hint: "The profile view returns more of the account record than it should, including how the password is stored. That storage is weak.",
    sha256: sha256(flags.c4) },
  { _id: "c5", order: 5, title: "No limits",
    endpoint: "GET /c5/orders?customer=...&limit=...",
    hint: "The orders list puts no ceiling on how much it will return. One archived order carries a note. You may have to ask for everything.",
    sha256: sha256(flags.c5) },
]);

// ----- create the scoped logins (least privilege, one per challenge) -----
// Each challenge login can touch ONLY its own database. Challenge 3's login additionally gets
// read on ctf_c3_secret - the intentional over-privilege the challenge is about.
function makeUser(dbname, user, pass, roles) {
  const d = db.getSiblingDB(dbname);
  try { d.dropUser(user); } catch (e) {}
  d.createUser({ user, pwd: pass, roles });
}
makeUser("ctf_c1",   "ctf_c1_app", env("C1_PASS"), [{ role: "read",      db: "ctf_c1" }]);
makeUser("ctf_c2",   "ctf_c2_app", env("C2_PASS"), [{ role: "read",      db: "ctf_c2" }]);
// c3: readWrite on its own shop + read on the secret DB it should never have had.
makeUser("ctf_c3",   "ctf_c3_app", env("C3_PASS"), [{ role: "readWrite", db: "ctf_c3" },
                                                     { role: "read",      db: "ctf_c3_secret" }]);
makeUser("ctf_c4",   "ctf_c4_app", env("C4_PASS"), [{ role: "read",      db: "ctf_c4" }]);
makeUser("ctf_c5",   "ctf_c5_app", env("C5_PASS"), [{ role: "read",      db: "ctf_c5" }]);
makeUser("ctf_meta", "ctf_meta_app", env("META_PASS"), [{ role: "read",  db: "ctf_meta" }]);

printjson({
  seeded: {
    c1_products: c1.products.countDocuments(),
    c2_users:    c2.users.countDocuments(),
    c3_products: c3.products.countDocuments(),
    c3_secret:   c3s.employees.countDocuments(),
    c4_users:    c4.users.countDocuments(),
    c5_orders:   c5.orders.countDocuments(),
    challenges:  meta.challenges.countDocuments(),
  }
});
