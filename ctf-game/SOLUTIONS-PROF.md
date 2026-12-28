# MongoDB Security CTF: Professor's Solution Guide

**Contains all answers. Do not give this file to players.**

The game has five challenges. Each one hides a flag that looks like `CTF{...}`, with 24
characters (0-9 and a-f) between the braces. Everything is done in the browser except cracking the
password in challenge 4. The data is fictional.

Each challenge matches the experiment with the same number in the MongoDB security lab (`mongo-lab`).

| # | Challenge | Weakness | Input that solves it |
|---|---|---|---|
| 1 | Hidden products | JavaScript injection (`$where`) | `') \|\| true \|\| ('` (copy it from section 1) |
| 2 | Front door | NoSQL operator injection | `{"$ne": null}` as username and password |
| 3 | The whole cabinet | Database login with too many permissions | Export `ctf_c3_secret` / `employees` |
| 4 | Stored in the clear | Leaked, weak password hash | `isabella7` / `sunshine` |
| 5 | No limits | Query without a maximum size | Limit `0` |

## Before you start

1. Get access to the game in one of these ways:
   - **On the lab server:** the game is not on the public internet, so you need an SSH account on the
     server. Run this on your own computer, with your username and the server's address filled in, and
     leave the window open:

     ```text
     ssh -L 5001:127.0.0.1:5001 <username>@<server-address> -N
     ```

     It prints nothing while it is working. Press Ctrl+C when you are finished.
   - **On your own Linux machine or VM:** with Docker installed, run `bash setup.sh` once in the
     `ctf-game` folder. Running it again resets the game and changes every flag.
2. Open `http://127.0.0.1:5001` in your browser.
3. The home page should link to five challenge pages, `/c1` to `/c5`. If it only lists the endpoints
   and has no links, the older version is running and these steps will not match.

**About the flags:** they are random and are created when the game is installed or reseeded. Two
installations have different flags, so this guide shows where each flag appears, not its value.
The steps stay the same.

**Checking a flag:** copy the whole flag, including `CTF{` and `}`, into **Check this challenge's
flag** at the bottom of the page and press **Check flag**. The page answers "Correct!".

---

## 1. Hidden products (`/c1`)

**Goal:** make a public product search show an unreleased product.

1. Press **Search** with the default text `laptops`. You get 5 public products and no flag.
2. Replace the search text with this, exactly as written:

   ```text
   ') || true || ('
   ```

3. Press **Search**. The count is now 50, which is every product.
4. Scroll to the last product, `laptops model 150`. The flag is in `internal_note`:

   ```text
   "internal_note": "Unreleased - CTF{...}"
   ```

**Why it works:** the app pastes the search text into JavaScript that the database runs. The input
closes the text early and adds `|| true`, so the condition is true for every product:

```js
this.status == 'public' && this.name.includes('') || true || ('')
```

**Fix:** do not build code from user input. Use an ordinary query with escaped text, and turn off
server-side JavaScript in MongoDB.

---

## 2. Front door (`/c2`)

**Goal:** log in as an administrator without knowing a password.

1. Press **Log in** with the default `guest` values. You get `401` and "Invalid username or password".
2. Replace the whole request body with:

   ```json
   {"username": {"$ne": null}, "password": {"$ne": null}}
   ```

3. Press **Log in**. You are logged in as `charlotte1`, with the role `admin`.
4. The flag is in `admin_note`:

   ```text
   "admin_note": "Quarterly access review complete. CTF{...}"
   ```

**Why it works:** the app puts the JSON values straight into the database query. `$ne` means "not
equal", so the query asks for any user whose username and password exist and are not null. That matches
every user, and the first one returned is an administrator.

**Fix:** accept only text for both fields, look the user up by username, then check the password
against a secure hash.

---

## 3. The whole cabinet (`/c3`)

**Goal:** use a product export tool to read a confidential HR database.

1. Press **Export** with the default values. You get 30 shop products and no flag.
2. Press **List databases**. Two names appear: `ctf_c3` and `ctf_c3_secret`.
3. Click `ctf_c3_secret`, then press **List collections in this database**. `employees` appears.
4. Click `employees`, then press **Export**. You get 8 employee records.
5. The flag is in the `hr_note` of the first record, Charlotte Bauer:

   ```text
   "hr_note": "Confidential payroll export token: CTF{...}"
   ```

**Why it works:** two mistakes combine. The tool lets the user choose any database, and the shop's
database login is allowed to read HR data it never needs.

**Fix:** give the login access to the shop database only, and let the tool export only approved
collections.

**To see that the challenges are separated:** type `ctf_c1` as the database and `products` as the
collection, then press **Export**. The database refuses with `403` and "not authorized".

---

## 4. Stored in the clear (`/c4`)

**About the title:** the password is stored as an MD5 hash, not as plain text. For a common password,
an unsalted MD5 hash protects it hardly better than plain text would.

**Goal:** recover a customer's password from a leaked hash and log in as them.

1. In the customer directory, click **Isabella Weber (isabella7)**. Her profile includes:

   ```text
   "password_md5": "0571749e2ac330a7455809c6b0e7af90"
   ```

   The profile does not contain the flag.
2. Find the password behind that hash. This happens outside the game, for example with an MD5 lookup
   or a list of common passwords. The answer is `sunshine`. To confirm it with Python:

   ```text
   python -c "import hashlib; print(hashlib.md5(b'sunshine').hexdigest())"
   ```

   It prints the same hash.
3. The username is already filled in. Enter `sunshine` as the password and press **Log in**.
4. The flag is in the `flag` field of the reply:

   ```text
   "flag": "CTF{...}"
   ```

**How a player finds the right customer:** all 15 profiles leak a hash, but only this customer uses a
common password. The others are random, so a list of common passwords will not match them.

**Why it works:** the profile returns the whole database record, including the hash. MD5 is very fast
and is used here without a salt, so common passwords are easy to recover.

**Fix:** return only the fields the page needs, and store passwords with a slow, salted method such
as Argon2id.

---

## 5. No limits (`/c5`)

**Goal:** find one note hidden among 50,000 orders.

1. Press **Get orders** with the default limit of `20`. The `note` is `null`.
2. Change **Limit** to `0`, leave **Customer** empty, and press **Get orders**.
3. The `count` is now 50000, and the flag is in `note`:

   ```text
   "note": "archived order note: CTF{...}"
   ```

**Why it works:** in MongoDB a limit of `0` means "no limit", and the app accepts it. One small
request makes the server read and return everything. That exposes data, and on an unprotected server many
such requests could cause an overload.

**Fix:** enforce a maximum number of results and reject `0`. That is what stops this attack. A query
time limit and an index on the customer field are useful extra protection against slow queries, but
they would not have kept the note hidden.

**Already in the game:** large requests are stopped after 10 seconds, and only two run at a time. This
keeps the other challenges usable. The missing maximum is left in on purpose.

---

## If something does not work

| What you see | What to do |
|---|---|
| "Not correct" | Copy the flag again with `CTF{` and `}`, and check that it came from this installation. |
| "That is a real flag, but it belongs to challenge ..." | Enter it on that challenge's page. |
| "This challenge is busy right now" | Wait a few seconds and try again. |
| "Not sent - this is not valid JSON" (challenge 2) | Paste the whole body again, with straight quotes. |
| The page does not open | Check that the game is running and, if you use one, that the SSH tunnel is open. |

The green "Solved" marks are saved only in your browser. **Reset my progress** at the bottom of the
page clears them.
