# MongoDB Security CTF — Reference

> **For other Claude sessions:** this file is a lookup so you do **not** need to open a terminal or
> an SSH connection to learn how the game and the VPS are set up. Read this first. Only connect to
> the VPS if the user asks you to actually operate, change, or verify the running game.
>
> Last verified: 2026-12-20. Things that change per reseed (flag values, `.env` passwords) are
> described by *where they live* and *how to get them*, never hard-coded here.

---

## 1. What this is

A private, localhost-only **capture-the-flag web game** on the lab VPS. Each of its five challenges
exercises one of the five MongoDB security experiments from `~/mongo-lab`. A player attacks an
endpoint, that exposes a hidden flag shaped `CTF{...}`, and submits it on the page; the app answers
**Correct** or **Not correct**. There is no scoring by design. Data is entirely fictional.

The game is a **separate stack** from the experiments lab (`~/mongo-lab`) and does not touch it.

---

## 2. VPS and SSH access

| Item | Value |
|------|-------|
| Host (IP) | `13.140.191.88` |
| User | `sahil` (has sudo; project leader manages the server as root) |
| OS | Debian 13, Contabo VPS, hostname `vmd213883` |
| Private key (on this Windows PC) | `C:\Users\Sahil\.ssh\id_ed25519` (passphrase-protected) |
| Key fingerprint | `SHA256:2egXrvYEktp4TbUXaGJruk7B5zRdo6PijgxOpoypHdc` (ed25519, comment `security-lab-vps`) |
| SSH host alias | `lab-vps` (defined in `C:\Users\Sahil\.ssh\config`) |

### SSH host config

A `Host lab-vps` block is set up in `C:\Users\Sahil\.ssh\config`, so you can connect with just:

```powershell
ssh lab-vps
```

instead of `ssh sahil@13.140.191.88`. The `-L` tunnel works the same way: `ssh -L 5001:127.0.0.1:5001 lab-vps -N`.

### Loading the key (once per Windows login)

The key is passphrase-protected and must be in the Windows SSH agent for non-interactive use:

```powershell
ssh-add $env:USERPROFILE\.ssh\id_ed25519
```

Check it is loaded: `ssh-add -l` should list the `security-lab-vps` key. If the agent is empty,
connections fail with `Permission denied (publickey)`. The user types the passphrase themselves —
Claude cannot and should not.

---

## 3. How to run / play the game

The **server runs continuously** on the VPS (containers `restart: unless-stopped`). "Starting the
web page" from a laptop is really: open an SSH tunnel, then open the browser.

1. **Open the tunnel** (leave this window open while playing):
   ```powershell
   ssh -L 5001:127.0.0.1:5001 lab-vps -N
   ```
2. **Open the game**: `http://127.0.0.1:5001`
3. Press **Ctrl-C** in the tunnel window when done — the page becomes unreachable again (this is what
   keeps it private / off the public internet).

If the server itself is down (after a VPS reboot, or someone stopped it):
```powershell
ssh lab-vps "cd ~/ctf-game && docker compose up -d"
```

---

## 4. Architecture

- **Containers** (defined in `~/ctf-game/docker-compose.yml`):
  - `ctf-app` — Flask app, published on `127.0.0.1:5001 -> 5000` (localhost of the VPS only).
  - `ctf-mongo` — MongoDB 8.0, **no published host port**; reachable only by `ctf-app` on the private
    Docker network. Players cannot connect to MongoDB directly.
- **Isolation (core safety property):** each challenge has its **own database** and its **own
  least-privilege login**, so an exploit in one challenge cannot read another challenge's data or
  flags. Challenge 3 is the only one whose login can reach a second database (`ctf_c3_secret`) — that
  over-privilege is the lesson of challenge 3 and is limited to that one DB.
- **Flag checking:** only the **SHA-256** of each flag is stored, in a separate `ctf_meta` database
  read by its own login (used by the submit form). No challenge login can read the flag hashes.
- **Resource caps** (because it is a shared VPS): `ctf-mongo` 1.5 CPU / 1 GB / 200 pids;
  `ctf-app` 1 CPU / 512 MB / 200 pids. MongoDB WiredTiger cache capped at 0.5 GB.

### Databases
`ctf_c1`, `ctf_c2`, `ctf_c3` (+ `ctf_c3_secret`), `ctf_c4`, `ctf_c5`, `ctf_meta`. Logins:
`ctf_c1_app` … `ctf_c5_app` (each scoped to its own DB; c3 also has `read` on `ctf_c3_secret`),
`ctf_meta_app` (read on `ctf_meta`). Passwords are random, generated into `~/ctf-game/.env` by
`setup.sh`, and are **not** stored here.

---

## 5. The five challenges

Flags are regenerated on every (re)seed, so the **values** below are not listed — only the method and
where the flag lives. All paths are under `http://127.0.0.1:5001`.

| # | Title | Experiment it tests | Endpoint | Exploit → where the flag is |
|---|-------|---------------------|----------|------------------------------|
| 1 | Hidden products | `$where` server-side JS injection | `GET /c1/search?q=...` | Inject into `q` to bypass the `status=='public'` filter; flag in the hidden product's `internal_note`. Payload: `q=') \|\| true \|\| ('` (URL-encoded). |
| 2 | Front door | NoSQL login bypass | `POST /c2/login` (JSON) | Send operator instead of a string: `{"username":{"$ne":null},"password":{"$ne":null}}` → logs in as admin; flag in `admin_note`. |
| 3 | The whole cabinet | Over-privileged connection | `GET /c3/export?db=...&collection=...` | `db=ctf_c3_secret&collection=employees` → reads a DB the app should not have; flag in an HR record's `hr_note`. |
| 4 | Stored in the clear | Weak / exposed credentials | `GET /c4/profile?username=...` then `POST /c4/login` | Profile leaks the account's unsalted MD5. Target account **`isabella7`**, password **`sunshine`**. Crack the MD5, then `POST /c4/login {"username":"isabella7","password":"sunshine"}` returns the flag. (Flag lives in `ctf_c4.rewards`, NOT in the user doc, so the profile alone does not give it away.) |
| 5 | No limits | Unindexed / unbounded query | `GET /c5/orders?customer=...&limit=...` | `limit=0` means "no limit" → returns the whole 50k-order collection; flag is in one buried order's `memo`. A bounded (`limit=20`) query never reaches it. |

> **c5 input fix (2026-12-20):** a non-integer `limit` (`abc`, `1.5`, empty) used to crash the request
> with a 500 and a traceback in the app log. `app.py` now returns **400 `limit must be a whole number`**
> instead. `limit=0` still returns everything, so the challenge works exactly as before. Deployed by
> rebuilding only the app container (flags unchanged); self-test 17/17 afterwards.

Challenges 2 and 4 take JSON, so use `curl`/an API client, e.g. (PowerShell — use **single quotes**
so `$ne` isn't read as a variable and dropped):
```powershell
curl.exe -s -X POST http://127.0.0.1:5001/c2/login -H "Content-Type: application/json" -d '{"username":{"$ne":null},"password":{"$ne":null}}'
```

---

## 6. Operating the game (run on the VPS, in `~/ctf-game`)

| Goal | Command |
|------|---------|
| Start the server | `docker compose up -d` |
| Stop the server | `docker compose stop` |
| Check status | `docker compose ps` (expect `ctf-app` + `ctf-mongo` **Up**) |
| App logs (see what players tried) | `docker compose logs app` |
| **Full reset** — rebuild, wipe data, **new flags** | `bash setup.sh` |
| **Reseed only** — fresh data + **new flags**, keep containers | `bash setup.sh --reseed` |
| End-to-end self-test (17 checks) | `bash scripts/ctf-test.sh` |
| Redeploy after editing `app.py` — **keeps flags** | copy `app/app.py` up with scp, then `docker compose up -d --build app` (use the service name `app`, not `ctf-app`) |

> **Do not reseed once players have started** — it changes every flag.
>
> Clearing `~/ctf-game/data` needs root (owned by the in-container mongo uid 999). Use a throwaway
> root container: `docker run --rm -v /home/sahil/ctf-game:/w alpine sh -c 'rm -rf /w/data /w/logs'`.
> `setup.sh` handles a clean build; only clear `data` manually when doing a from-scratch rebuild.

---

## 7. Files

Project files live on this PC at `G:\Projects\mongo-lab-vps\ctf-game\` and are deployed to the VPS at
`~/ctf-game/`. They are kept in sync by copying (scp); there is no git remote.

| Path | Purpose |
|------|---------|
| `docker-compose.yml` | Two services, ports, per-challenge connection strings, resource caps. |
| `config/mongod.conf` | MongoDB config: auth enabled, small cache, JS left on (challenge 1 needs it). |
| `app/app.py` | Flask app: 5 vulnerable challenge endpoints + the safe flag checker. |
| `app/Dockerfile`, `app/requirements.txt` | App image (python:3.12-slim, flask + pymongo). |
| `scripts/seed.js` | Builds the 5 challenge DBs + `ctf_meta`, plants flags, creates scoped logins. |
| `scripts/ctf-test.sh` | End-to-end test (each exploit, flag submit, wrong-flag reject, c3 isolation). |
| `setup.sh` | Generates `.env` (random passwords), builds, starts, seeds. `--reseed` to reseed only. |
| `.env` (VPS only, git-ignored) | Root + per-challenge + meta passwords. Random, not in this repo. |
| `~/ctf-game-backup-20261220-2127.tgz` (VPS) | Backup of the previous (2-challenge) game, taken before this build. |
| `~/ctf-game/app/app.py.bak-20261220` (VPS) | `app.py` as it was before the c5 input fix. |

---

## 8. Safety notes

- **Private / off-grid:** only on `127.0.0.1` of the VPS; reached via SSH tunnel; nothing public.
- **Fictional data:** made-up names, products, orders — no real personal data.
- **Deliberately vulnerable:** the challenge endpoints are intentionally insecure for teaching. This is
  acceptable **only** because it is localhost-only with fake data. Never expose it on a public port.
- **Treat the user's VPS as theirs:** don't sign out, change credentials, or act beyond the task.

---

## 9. Browser version (built and tested locally 2026-12-26; check the VPS before assuming it is live)

- **Pages:** `/c1` to `/c5`, from `app/templates/` and `app/static/`. Solved marks are kept in the player's browser.
- **New routes:** `POST /c<n>/verify`, `GET /c3/catalog` (what the c3 login can see), `GET /c4/users` (names only).
- **Limits so one challenge cannot stall the rest:** c1 searches stop after 2 s, 2 at a time; big c5 pulls stop
  after 10 s, 2 at a time; 4 database connections per challenge. Over the limit gives a 503.
- **Self-test:** `scripts/ctf-test.sh` now has 49 checks. Set `CTF_URL=http://127.0.0.1:5002` to test another copy.
- **Deploying:** copy `app/` and `scripts/ctf-test.sh` up, then `docker compose up -d --build app`. No reseed needed.
