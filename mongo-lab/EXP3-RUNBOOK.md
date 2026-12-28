# Experiment 3 – Over-privileged database connection

**Idea:** the app has one bug: `/export/unsafe` lets the caller choose any database and collection.
We keep the bug the same and change only **which MongoDB user the app logs in as**:

| Stage | App's database login | What the same request can reach |
|---|---|---|
| A | none (auth OFF – today's baseline) | everything on the server |
| B | `app_overpriv` (role `root`) | still everything – a password alone is not a fix |
| C | `app_least` (role `shopApp`: read-only, 3 shop collections) | only the shop data – everything else is refused |

Run everything on the VPS inside `~/mongo-lab`. All data is fictional.

---

## 0. Start recording
```bash
cd ~/mongo-lab && script -q sessions/$(date +%F_%H%M)-exp3-overpriv.log
```
`script` records everything you type and see into the log file (your evidence). Type `exit` at the very end to stop it.

## 1. Rebuild the app with the new routes
```bash
docker compose up -d --build app
```
Rebuilds the `lab-app` image from the new `app/app.py` (adds `/dbuser`, `/export/unsafe`, `/export/safe`) and restarts only the app.

## 2. Add the second database (fake HR payroll)
```bash
docker cp scripts/seed-hr.js mongo-lab:/tmp/ && docker exec mongo-lab mongosh --quiet /tmp/seed-hr.js
```
Copies the seed script into the Mongo container and runs it: creates `hr_payroll.employees` (15 fake staff with salaries). The shop app never needs this database.

---

## Stage A – no authentication (baseline)
```bash
curl -s http://127.0.0.1:5000/dbuser | jq
curl -s 'http://127.0.0.1:5000/export/unsafe?collection=products' | jq '{source, count}'
curl -s 'http://127.0.0.1:5000/export/unsafe?db=hr_payroll&collection=employees' | jq '{source, count, first: .results[0]}'
curl -s 'http://127.0.0.1:5000/export/safe?db=hr_payroll&collection=employees' | jq
```
Expect: `/dbuser` shows **no user** (nobody logged in, yet everything is allowed). The normal export works, **the HR export also works** (salaries leak through a shop app). The safe route refuses it (`Export not allowed`).

## 3. Turn authentication on and create the users
```bash
bash scripts/exp3-auth.sh
```
What it does: makes `.env` with 3 random passwords → creates `lab_admin`, `app_overpriv`, `app_least` and the `shopApp` role → adds `authorization: enabled` to `config/mongod.conf` → restarts MongoDB → shows that anonymous access is now refused → switches the app to `app_overpriv`.

---

## Stage B – authentication ON, but the app is `root`
```bash
curl -s http://127.0.0.1:5000/dbuser | jq
curl -s 'http://127.0.0.1:5000/export/unsafe?db=hr_payroll&collection=employees' | jq '{source, count, first: .results[0]}'
curl -s 'http://127.0.0.1:5000/export/unsafe?db=admin&collection=system.users' | jq '{source, count, users: [.results[].user]}'
```
Expect: `/dbuser` shows `app_overpriv` with role `root`. HR data **still leaks**, and now even the list of **database accounts** (`admin.system.users`) is readable. Auth is on, but the app's login can do anything, so the bug can too.

## 4. Switch the app to the least-privilege user
```bash
bash scripts/use-app-user.sh least
```
Rewrites `MONGO_URI` in `.env` to `app_least` and recreates the app container.

---

## Stage C – least privilege (the fix)
```bash
curl -s http://127.0.0.1:5000/dbuser | jq
curl -s 'http://127.0.0.1:5000/export/unsafe?collection=products' | jq '{source, count}'
curl -s 'http://127.0.0.1:5000/export/unsafe?db=hr_payroll&collection=employees' | jq
curl -s 'http://127.0.0.1:5000/export/unsafe?db=admin&collection=system.users' | jq
```
Expect: `/dbuser` shows `app_least` / `shopApp`. Products still export. HR and `system.users` are **refused by MongoDB** (`not authorized`), even though the app bug is still there.

## 5. Check Experiments 1 and 2 still work
```bash
curl -sG http://127.0.0.1:5000/search/safe --data-urlencode "q=model 11" | jq '{count, error}'
curl -s -X POST http://127.0.0.1:5000/login/safe -H 'Content-Type: application/json' -d '{"username":"amelia3","password":"test-pass-3"}' | jq
docker compose logs app --tail 15
```
The shop still works with only read access to its 3 collections. The logs show each export request and MongoDB's refusals.

## 6. Stop recording
```bash
exit
```

---

## Switching back and forth for a live demo
```bash
bash scripts/use-app-user.sh overpriv   # mistake: HR export leaks
bash scripts/use-app-user.sh least      # fix: HR export refused
```

## Admin access after auth is on
`mongosh` without a login is now refused. As admin:
```bash
set -a; . ./.env; set +a
docker exec -it mongo-lab mongosh -u lab_admin -p "$LAB_ADMIN_PASS" --authenticationDatabase admin security_lab
```
