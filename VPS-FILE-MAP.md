# VPS file map — `sahil@13.140.191.88` (`ssh lab-vps`)

Snapshot taken **2026-12-20** of everything in `/home/sahil` (255 entries).
Host `vmd213883`, Debian 13, shared with other users (`beibit`, `debian`, `rhitik`, `sadiq`).
You can only see your own home folder; the others are private (`drwx------`).

Legend: 📁 folder · ⚙️ config · 🐍 Python · 📜 script · 🗄️ database data · 📝 log/notes · 📦 archive · 🔒 secret

---

## At a glance

```
/home/sahil                         (drwx------ — only you can enter)
├── ctf-game/                84 K   The CTF game (uni project) — LIVE on 127.0.0.1:5001
├── mongo-lab/               37 M   The 5 MongoDB security experiments — LIVE on 127.0.0.1:5000 / 27017
├── ctf-game-backup-20261220-2127.tgz   Backup of the old 2-challenge CTF (incl. its old .env)
├── mongo-lab-src.tgz                   Early source bundle of mongo-lab (Exp 1–2 era, 2026-12-07)
├── deploy.sh                           One-off script used to unpack the new CTF build (see notes)
└── (dotfiles)                          Shell, SSH, Docker and git settings
```

---

## 1. `ctf-game/` — the CTF game

Runs as Docker compose services **`app`** (container `ctf-app`, `127.0.0.1:5001`) and
**`mongo`** (container `ctf-mongo`, no host port). Identical to the local copy in
`G:\Projects\mongo-lab-vps\ctf-game\` (checked by SHA-256 on 2026-12-20). Full guide:
`CTF-GAME-REFERENCE.md` in that local folder.

```
ctf-game/
├── 🔒 .env                      322 B   Random passwords: root + one per challenge + meta (600, server only)
├── ⚙️ .gitignore                 17 B   Keeps .env and data/ out of git
├── ⚙️ docker-compose.yml        1.8 K   The two services, ports, connection strings, resource caps
├── 📜 setup.sh                  2.0 K   Build + start + seed. `--reseed` = fresh data & new flags
├── 📁 app/
│   ├── ⚙️ Dockerfile            185 B   python:3.12-slim image, runs as `appuser`
│   ├── ⚙️ requirements.txt       30 B   flask, pymongo
│   ├── 🐍 app.py                8.3 K   The 5 vulnerable challenges + safe flag checker  (c5 fix included)
│   └── 🐍 app.py.bak-20261220   8.1 K   app.py before the c5 `limit=abc` fix
├── 📁 config/
│   └── ⚙️ mongod.conf           585 B   Auth on, small cache, server-side JS on (c1 needs it)
├── 📁 scripts/
│   ├── 📜 seed.js              11.1 K   Builds the 5 challenge DBs + ctf_meta, plants flags, scoped logins
│   └── 📜 ctf-test.sh           3.0 K   End-to-end self-test (17 checks)
└── 🗄️ data/                      —      MongoDB data files (owned by container uid 999, 700 — you can't read it)
```

---

## 2. `mongo-lab/` — the security experiments

Runs as containers **`mongo-lab`** (`127.0.0.1:27017`) and **`lab-app`** (`127.0.0.1:5000`), up since
~2026-12-08. A git repo with **one commit per experiment** (Exp 1–5 all committed as of 2026-12-20).

```
mongo-lab/
├── 🔒 .env                      305 B   Database user passwords (made by exp3-auth.sh)
├── ⚙️ .gitignore                 17 B
├── 📝 EXP3-RUNBOOK.md           4.7 K   Step-by-step guide for Experiment 3 (stages A/B/C)
├── ⚙️ docker-compose.yml        749 B   mongo-lab + lab-app services
├── ⚙️ docker-compose.yml.before-exp3    Compose file before auth was turned on
├── 📁 .git/                             History: Baseline → seed → Exp 1 → Exp 1 fix → Exp 2 → Exp 1–2 tidy-up → Exp 3 → Exp 4 → Exp 5
├── 📁 app/
│   ├── ⚙️ Dockerfile / requirements.txt
│   ├── 🐍 app.py                9.0 K   Current lab app (unsafe + safe routes for all experiments)
│   ├── 🐍 app.py.before-exp3    3.9 K   ┐
│   ├── 🐍 app.py.before-exp4    5.9 K   ├ Snapshots of app.py before each experiment
│   ├── 🐍 app.py.before-exp5    7.1 K   ┘
│   ├── 🐍 exp4_migrate.py       2.7 K   Exp 4 fix: plaintext passwords → argon2id, tokens → SHA-256
│   └── 🐍 exp4_tools.py         1.4 K   Exp 4 helpers
├── 📁 config/
│   └── ⚙️ mongod.conf           486 B
├── 📁 scripts/
│   ├── 📜 seed.js               2.1 K   Base fictional data: 20 users (2 admins), products, transactions
│   ├── 📜 seed-hr.js            1.1 K   Exp 3: second "HR" database the shop app should never reach
│   ├── 📜 create-users.js       1.5 K   Exp 3: DB users (lab_admin, over-privileged + least-privilege app users)
│   ├── 📜 exp3-auth.sh          2.0 K   Exp 3 fix pt 1: create users, auth ON, app on over-privileged user
│   ├── 📜 use-app-user.sh       1.0 K   Exp 3: switch which DB user the app logs in as
│   ├── 📜 exp3-demo.sh          2.6 K   Exp 3: runs stages A, B, C in one go
│   ├── 📜 exp3-reset.sh         634 B   Exp 3: back to auth OFF (deletes .env → new passwords next time)
│   ├── 📜 seed-exp4.js          2.4 K   Exp 4 stage A: sensitive data stored insecurely
│   ├── 📜 exp4-demo.sh          4.9 K   Exp 4: stage A → fix → stage B
│   ├── 📜 seed-exp5.js          1.8 K   Exp 5 stage A: big unindexed orders collection
│   └── 📜 exp5-demo.sh          5.0 K   Exp 5: unbounded/unindexed query DoS → fix → re-test
├── 📁 sessions/                         Terminal recordings (`script`) — the lab notebook
│   ├── 📝 2026-12-06_2324-exp1-build.log          340 K
│   ├── 📝 2026-12-07_0001-exp1-test.log             9 K
│   ├── 📝 2026-12-07_0040-exp2-login.log           60 K
│   ├── 📝 2026-12-08_2229-exp3-overpriv.log       119 K
│   ├── 📝 2026-12-08_2235-exp3-overpriv.log         9 K
│   ├── 📝 2026-12-09_1343-exp4-crypto-storage.log   9 K
│   ├── 📝 2026-12-09_1627-exp5-unindexed-dos.log    4 K
│   ├── 📝 2026-12-09_1657-exp5-mode-a.log           2 K
│   └── 📝 2026-12-09_1658-exp5-mode-b.log           3 K
├── 📁 logs/
│   └── 📝 mongod.log           11.8 M   MongoDB server log (still growing — biggest readable file)
└── 🗄️ data/                      —      MongoDB data files (owned by container uid, you can't read it)
```

---

## 3. Loose files in `~`

| File | Size | What it is |
|---|---|---|
| 📦 `ctf-game-backup-20261220-2127.tgz` | 6 K | Backup of the **old 2-challenge CTF**, taken before the 5-challenge rebuild. Contains that build's `.env` (file is 600, so private). |
| 📦 `mongo-lab-src.tgz` | 10.7 K | Early source bundle of mongo-lab (app, compose, seed, Exp 1–2 session logs) from 2026-12-07. Same file exists locally in `G:\Projects\mongo-lab-vps\`. |
| 📜 `deploy.sh` | 371 B | One-off helper used on 2026-12-20 to install the new CTF build: `compose down`, **deletes `.env` and `data/`**, unpacks `~/ctf-new.tgz`. That tgz is gone now, so the script has done its job. |

## 4. Dotfiles (system / tool settings)

| Path | What it is |
|---|---|
| `.bashrc`, `.profile`, `.bash_logout` | Default Debian shell setup |
| `.bash_history` | Your command history (19.6 K, last written 2026-12-11) |
| `.ssh/authorized_keys` | Your public key — what lets `ssh lab-vps` log in |
| `.gitconfig` | git name/email |
| `.docker/` | Docker CLI state (buildx build records) — 160 K, safe to ignore |
| `.local/share/nano/` | nano editor history |
| `.lesshst`, `.sudo_as_admin_successful` | Leftovers from `less` and first `sudo` use |

---

## 5. Docker on the box (not files, but related)

| Container | Owner | Status | Port |
|---|---|---|---|
| `ctf-app` | you — ctf-game | Up | 127.0.0.1:5001 |
| `ctf-mongo` | you — ctf-game | Up | none |
| `lab-app` | you — mongo-lab | Up 11 days | 127.0.0.1:5000 |
| `mongo-lab` | you — mongo-lab | Up 12 days | 127.0.0.1:27017 |
| `mysql-sadiq-db-1` | **sadiq** (not yours) | Up | none |
| `nostalgic_clarke` | unknown (auto-named) | Exited 3 weeks ago | — |

---

## 6. Things worth knowing

1. **`ctf-game/` permissions are `drwx---rwx` — kept open on purpose (your decision, 2026-12-20).**
   Do not change them. (Your home folder is `700`, so other users can't get into it anyway.)
2. **`deploy.sh` is destructive** if run again (wipes the CTF's `.env` and data). It does nothing
   useful now that `~/ctf-new.tgz` is gone — safe to delete or keep as a record.
3. **`mongo-lab` git is up to date (2026-12-20):** Experiments 3, 4 and 5 each have their own commit
   (`002b227`, `917dd9a`, `071b39b`), after a tidy-up commit for Exp 1–2 (`7e03e80`). Working tree clean,
   `.env` never committed. No remote: the history lives only on the VPS.
4. **`mongo-lab/logs/mongod.log` is 11.8 M and growing** — fine for now (disk is 2% used), but it
   never rotates.
