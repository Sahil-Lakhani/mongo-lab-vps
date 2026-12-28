# MongoDB Security Lab — Guide

A walk-through of the whole lab: how it is built and run with Docker, then each of the five
experiments with the files involved, the important code, how to run it and what to expect.

- **Where it runs:** the shared VPS, in `~/mongo-lab` (`ssh lab-vps`). Everything listens on
  `127.0.0.1` only. All data is fictional.
- **Source of truth:** the git repo on the VPS (`master`, one commit per experiment, listed at
  the bottom). Your local copy in `G:\Projects\mongo-lab-vps\mongo-lab\` is older than the VPS.
- **Current state of the lab:** all five experiments have been run and fixed: authentication is
  ON, server-side JavaScript is OFF, and the app logs in as the least-privilege user `app_least`.

---

## Contents

**[Start here: setup from zero](#start-here-setup-from-zero)** (install, Docker images and containers, SSH tunnel)

1. [How the lab is built (Docker)](#1-how-the-lab-is-built-docker)
2. [Running the lab](#2-running-the-lab)
3. [The MongoDB database](#3-the-mongodb-database)
4. [Experiment 1 — `$where` JavaScript injection](#experiment-1--where-javascript-injection)
5. [Experiment 2 — NoSQL login bypass](#experiment-2--nosql-login-bypass)
6. [Experiment 3 — Over-privileged database connection](#experiment-3--over-privileged-database-connection)
7. [Experiment 4 — Insecure cryptographic storage](#experiment-4--insecure-cryptographic-storage)
8. [Experiment 5 — Unindexed, unbounded queries (DoS)](#experiment-5--unindexed-unbounded-queries-dos)
9. [File index](#file-index)
10. [Git history](#git-history)

---

## Start here: setup from zero

For anyone who has never seen the project, for example the professor. Pick one route:

| Route | Who it's for | What you need |
|---|---|---|
| **A. Run it on your own computer** (recommended for the professor) | Anyone with the project files | Docker. No VPS account and no SSH |
| **B. Open the live version on the VPS** | Sahil, or someone given SSH access | An SSH key that the VPS accepts |

There are two separate projects. Each has its own folder, containers and database:

| Project | Folder | Containers | Web address |
|---|---|---|---|
| Security lab (5 experiments) | `mongo-lab` | `lab-app`, `mongo-lab` | http://127.0.0.1:5000/ |
| CTF game (5 challenges) | `ctf-game` | `ctf-app`, `ctf-mongo` | http://127.0.0.1:5001/ |

> **Safety:** both apps are vulnerable on purpose. They listen on `127.0.0.1` only. Never change
> that to `0.0.0.0`, and never put them on a public address. All data is fictional.

### Docker in one minute

| Word | Meaning | In this project |
|---|---|---|
| **Dockerfile** | The recipe for building an image | `mongo-lab/app/Dockerfile`, `ctf-game/app/Dockerfile` |
| **Image** | The finished, read-only package built from the recipe, or downloaded | Built: `mongo-lab-app`, `ctf-game-app`. Downloaded: `mongo:8.0` |
| **Container** | A running copy of an image | `lab-app`, `mongo-lab`, `ctf-app`, `ctf-mongo` |
| **Docker Compose** | Starts several containers together from one file | `docker-compose.yml` in each folder |

```
Dockerfile ──docker compose build──▶ image ──docker compose up──▶ running container
```

You never run the Dockerfile directly. `docker compose up -d --build` does everything: it
downloads `mongo:8.0`, builds the app image from the Dockerfile, and starts both containers.
[Section 1](#1-how-the-lab-is-built-docker) explains the files line by line.

### Route A: run it on your own computer

#### A1. Install the tools

Use **Linux**, or **Windows with WSL2** (Ubuntu). The experiment scripts use Linux versions of
`sed` and `date`, so they don't work directly on macOS; use a Linux virtual machine there.

- **Windows:** install [Docker Desktop](https://docs.docker.com/desktop/setup/install/windows-install/),
  run `wsl --install -d Ubuntu` in PowerShell, then turn on Ubuntu in Docker Desktop under
  *Settings → Resources → WSL integration*. Run all the commands below in the Ubuntu window, and
  keep the project in the Ubuntu home folder (`~`), not under `/mnt/c`.
- **Linux:** install [Docker Engine](https://docs.docker.com/engine/install/), which includes
  Compose. To use Docker without `sudo`, run `sudo usermod -aG docker $USER`, then log out and in.

Then install the small helper tools the scripts use:

```bash
sudo apt update && sudo apt install -y curl jq openssl
```

Check that everything works:

```bash
docker --version
docker compose version
docker run --rm hello-world      # should print "Hello from Docker!"
```

MongoDB 8.0 needs a processor with AVX, which almost every PC has. Some virtual machines hide
it, and then the database container keeps restarting.

#### A2. Unpack the project

Put `mongodb-vuln-labs.tar.gz` in your home folder:

```bash
cd ~
tar xzf mongodb-vuln-labs.tar.gz
cd mongodb-vuln-labs             # contains README.md, ctf-game/ and mongo-lab/
```

It contains no passwords and no database. Both are created on your computer in the next steps.

#### A3. Start the CTF game (one command)

```bash
cd ~/mongodb-vuln-labs/ctf-game
bash setup.sh
```

`setup.sh` does the whole setup:

1. Creates `.env` with random passwords.
2. Builds the app image and starts `ctf-mongo` and `ctf-app` (`docker compose up -d --build`).
3. Waits until the database accepts a login.
4. Fills the database and creates five random flags (`scripts/seed.js`).
5. Restarts the app so it connects with the new logins.

Check it, then open http://127.0.0.1:5001/:

```bash
bash scripts/ctf-test.sh         # expect: RESULT: 17 passed, 0 failed
```

> Run `setup.sh` once only. Running it again wipes the game data and makes new flags. To start
> the game another day, use `docker compose up -d`.

#### A4. Start the security lab (one command)

```bash
cd ~/mongodb-vuln-labs/mongo-lab
bash setup.sh
```

This starts the lab in its **vulnerable** state, so every attack can be shown. The script:

1. Makes the `data` and `logs` folders. `logs` gets `chmod 777`, because MongoDB runs as another
   user and stops with `Failed to open /var/log/mongodb/mongod.log` if it can't write there.
2. Builds the app image and starts `mongo-lab` and `lab-app` (`docker compose up -d --build`).
3. Waits until MongoDB answers.
4. Loads the data with `seed.js` and `seed-hr.js`.

Then open http://127.0.0.1:5000/. The experiments apply their fixes as they run. To wipe
everything and get the vulnerable lab back:

```bash
bash setup.sh --reset
```

`setup.sh` exists only in the shared package, not in `~/mongo-lab` on the VPS.

#### A5. Run the experiments, in this order

| Step | What to do | Details |
|---|---|---|
| 1 | Show the `$where` attack, then apply the fix (commands below) | [Experiment 1](#experiment-1--where-javascript-injection) |
| 2 | Show the login bypass on `/login/unsafe`, then `/login/safe` | [Experiment 2](#experiment-2--nosql-login-bypass) |
| 3 | `bash scripts/exp3-demo.sh` | [Experiment 3](#experiment-3--over-privileged-database-connection) |
| 4 | `bash scripts/exp4-demo.sh` | [Experiment 4](#experiment-4--insecure-cryptographic-storage) |
| 5 | `bash scripts/exp5-demo.sh` | [Experiment 5](#experiment-5--unindexed-unbounded-queries-dos) |

The fix for Experiment 1:

```bash
sed -i 's/javascriptEnabled: true/javascriptEnabled: false/' config/mongod.conf
docker compose restart mongo
```

The order matters: Experiment 3 creates the passwords that 4 and 5 need. Scripts 3 to 5 print each
command before running it, load their own data, and show the problem first and the fix after.

### Route B: open the live version through an SSH tunnel

The containers already run on the VPS, but only on the VPS's own `127.0.0.1`, so a browser
elsewhere can't reach them. An SSH tunnel connects a port on your PC to a port on the VPS:

```
browser on your PC ─▶ 127.0.0.1:5001 on your PC ══ encrypted SSH ══▶ 127.0.0.1:5001 on the VPS ─▶ ctf-app
```

#### B1. Set up SSH (once, on your PC, in PowerShell)

Create a key if you don't have one, and choose a passphrase:

```powershell
ssh-keygen -t ed25519
```

This makes two files in `C:\Users\<you>\.ssh\`. `id_ed25519` is **private**: never send it to
anyone. `id_ed25519.pub` is public, and its contents must be added as one line to
`~/.ssh/authorized_keys` on the VPS by someone who already has access.

Then add the nickname `lab-vps` to the file `C:\Users\<you>\.ssh\config`:

```
Host lab-vps
    HostName <your-server-ip>
    User sahil
    IdentityFile ~/.ssh/id_ed25519
    IdentitiesOnly yes
```

#### B2. Open the tunnel (on your PC, not on the VPS)

```powershell
ssh -N -L 5000:127.0.0.1:5000 -L 5001:127.0.0.1:5001 lab-vps
```

| Part | Meaning |
|---|---|
| `-N` | Only open the tunnel, don't start a shell |
| `-L 5000:127.0.0.1:5000` | Port 5000 on your PC → port 5000 on the VPS (the lab) |
| `-L 5001:127.0.0.1:5001` | Port 5001 on your PC → port 5001 on the VPS (the game) |
| `lab-vps` | The nickname from the config file. Without it: `sahil@<your-server-ip>` |

After the passphrase it prints nothing and seems to hang. That means it works. **Leave the window
open**, and open http://127.0.0.1:5000/ and http://127.0.0.1:5001/. Ctrl+C closes the tunnel.

#### B3. Start the containers if they're stopped

From a second PowerShell window:

```powershell
ssh lab-vps "docker ps"
ssh lab-vps "cd ~/mongo-lab && docker compose up -d"
ssh lab-vps "cd ~/ctf-game && docker compose up -d"
```

> **Giving someone else access:** adding a key to `authorized_keys` normally gives full control of
> the `sahil` account, on a server shared with others. Route A avoids this. If a visitor really
> needs the live version, ask the server's owner first, and put these limits in front of their
> key, all on one line, so it can only open the two tunnels (not tested yet):
> `restrict,port-forwarding,permitopen="127.0.0.1:5000",permitopen="127.0.0.1:5001",command="/bin/false" ssh-ed25519 AAAA...`

### Working with the images and containers

Run these inside `mongo-lab` or `ctf-game`. They work the same for both routes.

| Goal | Command |
|---|---|
| Build the app image from the Dockerfile, without starting it | `docker compose build app` |
| Start everything | `docker compose up -d` |
| Rebuild and restart the app after a code change | `docker compose up -d --build app` |
| List images | `docker images` |
| List running containers (`-a` also shows stopped ones) | `docker ps` |
| Read the app's log | `docker compose logs app --tail 30` |
| Open a shell inside the app container | `docker compose exec app bash` |
| Stop, keep everything | `docker compose stop` |
| Remove the containers, keep the data | `docker compose down` |
| Remove the containers **and** the images, keep the data | `docker compose down --rmi all` |

The data survives because it's in the `data/` folder, not in the container.

### If something goes wrong

| Message or problem | Cause | Fix |
|---|---|---|
| `Could not resolve hostname lab-vps` | You ran the tunnel on the VPS, or the config file is missing | Run it on your PC (prompt `PS C:\...>`), and check B1 |
| `Permission denied (publickey)` | The VPS doesn't have your public key, or the wrong key is used | Check B1 |
| `Address already in use` or `port is already allocated` | Something already uses 5000, 5001 or 27017. Often it's the tunnel **and** local containers together, because both routes use the same ports | Use one route at a time: close the tunnel or run `docker compose stop` |
| Browser: "refused to connect" | The tunnel is closed or the containers are stopped | Reopen the tunnel, then check `docker ps` |
| `Cannot connect to the Docker daemon` | Docker isn't running | Start Docker Desktop, or `sudo systemctl start docker` |
| `mongo-lab` keeps restarting | It can't write to `logs/` | `chmod 777 logs`, then `docker compose up -d` |
| `No such service: ctf-app` | Compose uses the service name, not the container name | Use `app` or `mongo` |
| `jq: command not found` | The helper tool is missing | `sudo apt install jq` |
| "Auth is already ON" from `exp3-demo.sh` | Experiment 3 has already run | Shared package: `bash setup.sh --reset`. On the VPS: see [3.8](#38-rebuilding-the-whole-database-from-scratch) |

### For Sahil: the file to hand in

Share this one file: `mongo-lab/share/mongodb-vuln-labs.tar.gz`. It has both projects, start
scripts and a `README.md` for a test VM. It has no passwords, database, VPS address, session logs
or `SOLUTIONS.md`. The code itself still shows how each challenge works.

### What was tested

On 2026-12-21, on a Windows PC with Docker Desktop, from a freshly unpacked package:

- **CTF game:** `setup.sh` worked and the self-test passed 17/17 (on a spare port, 5002).
- **Lab:** `setup.sh` and `setup.sh --reset` worked, and the unsafe export and profile pages leaked
  data as intended.
- **`logs/` permissions:** MongoDB fails with a root-owned folder and starts with `777`.

**Not tested:** a fresh Linux VM, and Experiments 1 to 5 one after another from an empty start
(each has been run on the VPS).

---

## 1. How the lab is built (Docker)

Two containers, defined in `docker-compose.yml`:

| Container | Image | What it is | Port on the VPS |
|---|---|---|---|
| `mongo-lab` | `mongo:8.0` (official) | The MongoDB database | `127.0.0.1:27017` |
| `lab-app` | built from `app/Dockerfile` | A small Flask web app with an **unsafe** and a **safe** route for every experiment | `127.0.0.1:5000` |

```
 your PC ──ssh tunnel──▶ VPS 127.0.0.1:5000 ──▶ lab-app (Flask) ──▶ mongo-lab (MongoDB)
                                                    │                    │
                                     app/app.py baked into image   ./data  ./logs  config/mongod.conf
```

### `docker-compose.yml`

```yaml
services:
  mongo:
    image: mongo:8.0
    container_name: mongo-lab
    restart: unless-stopped
    command: ["mongod", "--config", "/etc/mongo/mongod.conf"]
    ports:
      - "127.0.0.1:27017:27017"     # ONLY reachable from the VPS itself
    volumes:
      - ./config/mongod.conf:/etc/mongo/mongod.conf:ro
      - ./data:/data/db
      - ./logs:/var/log/mongodb

  app:
    build: ./app
    container_name: lab-app
    restart: unless-stopped
    environment:
      MONGO_URI: "${MONGO_URI:-mongodb://mongo:27017/}"
    ports:
      - "127.0.0.1:5000:5000"
    depends_on:
      - mongo
```

Part by part:

- **`image: mongo:8.0`**: uses the official MongoDB 8.0 image, so there's no MongoDB install on
  the server itself (there's no MongoDB package for Debian 13 anyway).
- **`command: ... --config /etc/mongo/mongod.conf`**: starts MongoDB with *our* config file, so
  every security setting lives in one file in git.
- **`ports: "127.0.0.1:27017:27017"`**: publishes the port **only on localhost**. Without the
  `127.0.0.1:` part, Docker would open it to the whole internet.
- **`volumes`**:
  - `mongod.conf` is mounted **read-only** (`:ro`).
  - `./data` holds the database files, so data survives container restarts.
  - `./logs` holds `mongod.log`.
  - `data/` and `logs/` are in `.gitignore`.
- **`build: ./app`**: the app image is built from `app/Dockerfile`.
- **`MONGO_URI: "${MONGO_URI:-mongodb://mongo:27017/}"`**: the app's database login. If `.env`
  sets `MONGO_URI`, that is used (Experiment 3). Otherwise it falls back to no login. `mongo` is
  the service name; Docker's internal DNS resolves it to the database container.
- **`restart: unless-stopped`**: both containers come back after a VPS reboot.

### `app/Dockerfile`

```dockerfile
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
# app.py plus the helper scripts (exp4_migrate.py, exp4_tools.py)
COPY *.py .
RUN useradd -m appuser
USER appuser
CMD ["python", "app.py"]
```

Line by line:

- **`FROM python:3.12-slim`**: a small official Python base image.
- **`WORKDIR /app`**: all following commands run in `/app` inside the image.
- **`COPY requirements.txt` → `RUN pip install`**: installs the libraries first. Docker caches
  this layer, so rebuilding after a code change doesn't reinstall everything.
- **`COPY *.py .`**: copies `app.py` and the Experiment 4 helper scripts into the image. The
  code is **baked in**, not mounted, so **after editing `app.py` you must rebuild** (see below).
- **`useradd` + `USER appuser`**: the app runs as a normal user, not root. If the app were ever
  taken over, the attacker wouldn't be root inside the container.
- **`CMD`**: starts the Flask app (it listens on port 5000).

### `app/requirements.txt`

```
flask>=3.0,<4
pymongo>=4.6,<5
argon2-cffi>=23.1,<26   # Exp 4: password hashing
cryptography>=42,<47     # Exp 4: field encryption
```

Version ranges allow security patches but block surprise major upgrades.

### `config/mongod.conf` (current, after all fixes)

```yaml
storage:
  dbPath: /data/db
systemLog:
  destination: file
  path: /var/log/mongodb/mongod.log
  logAppend: true
net:
  port: 27017
  bindIp: 0.0.0.0        # inside the container only; host exposure is controlled in docker-compose.yml
security:
  authorization: enabled     # Exp 3 fix: every connection must log in
  javascriptEnabled: false   # Exp 1 fix: block $where, $function, $accumulator (server-side JS)
```

`bindIp: 0.0.0.0` looks open, but it only means "all interfaces **inside the container**". The
Docker port mapping (`127.0.0.1:27017`) is what decides who can reach it from outside.

### How the app is laid out (`app/app.py`)

```python
client = MongoClient(os.environ.get("MONGO_URI", "mongodb://mongo:27017/"), serverSelectionTimeoutMS=3000)
db = client["security_lab"]
```

- One connection, using the `MONGO_URI` from Docker Compose.
- Every experiment has a pair of routes: **`/…/unsafe`** shows the bug, and **`/…/safe`** shows
  the fix.
- Every query is logged with `log.warning(...)` / `log.info(...)`, so `docker compose logs app`
  is evidence for the report.

---

## 2. Running the lab

Setting up for the first time? Follow [Start here](#start-here-setup-from-zero). This section is for daily use:
all commands run **on the VPS** in `~/mongo-lab` unless stated otherwise.

### Connect

```powershell
# on your PC (PowerShell). Run ssh-add first if your key isn't loaded yet
ssh -L 5000:127.0.0.1:5000 lab-vps
```

`-L 5000:127.0.0.1:5000` forwards your PC's port 5000 to the lab app, so
`http://127.0.0.1:5000/` works in your browser. Then on the VPS:

```bash
cd ~/mongo-lab
```

### Everyday Docker commands

| Goal | Command | Notes |
|---|---|---|
| Start everything | `docker compose up -d` | `-d` = run in the background |
| **Rebuild after editing `app.py` / `Dockerfile` / `requirements.txt`** | `docker compose up -d --build app` | Rebuilds only the app image and restarts only the app; the database keeps running |
| See status | `docker compose ps` | Expect `mongo-lab` and `lab-app` **Up** |
| App logs (every query) | `docker compose logs app --tail 30` | Add `-f` to follow live |
| Database log | `tail -f logs/mongod.log` | Big file (about 12 MB); it isn't rotated |
| Restart MongoDB after editing `mongod.conf` | `docker compose restart mongo` | Config is only read at startup |
| Stop (keep data) | `docker compose stop` | `docker compose start` to resume |
| Stop and remove containers (keep data) | `docker compose down` | Data in `./data` is kept |
| Is the app answering? | `curl -s http://127.0.0.1:5000/dbuser` | Shows which DB user the app logs in as |

### Open a MongoDB shell as admin

Authentication is on, so a shell **without** a login is refused. Load the passwords from `.env`
first. They travel as environment variables, not command-line arguments, because other users on
the shared VPS can see command lines with `ps`:

```bash
set -a; . ./.env; set +a
docker exec -it -e LAB_ADMIN_PASS mongo-lab mongosh --quiet --eval \
  "db.getSiblingDB('admin').auth('lab_admin', process.env.LAB_ADMIN_PASS)" --shell
```

`.env` (mode 600, git-ignored) holds `LAB_ADMIN_PASS`, `OVERPRIV_PASS`, `LEAST_PASS`,
`EXP4_FERNET_KEY` and the app's current `MONGO_URI`. It's created by `scripts/exp3-auth.sh` and
`scripts/exp4-demo.sh`.

### Recording a session (evidence)

Every experiment run was recorded into `sessions/` with `script`:

```bash
script -q sessions/$(date +%F_%H%M)-expN-name.log   # start recording
# ... run the experiment ...
exit                                                 # stop recording
```

### The base data: `scripts/seed.js`

Creates the `security_lab` database (it wipes and rebuilds it, so it's safe to re-run):

```javascript
// 20 fake users (2 admins). Passwords are fake and stored in plaintext ON PURPOSE (a later experiment).
users.push({ _id: i, username: `${f.toLowerCase()}${i}`, name: `${f} ${l}`,
             email: `${f.toLowerCase()}${i}@example.com`, password: `test-pass-${i}`,
             role: i <= 2 ? "admin" : "customer", createdAt: new Date(2026, 0, i) });

// 50 products. Every 10th one is "internal" and must never appear in public search.
status: internal ? "internal" : "public",
...(internal ? { internal_note: "Unreleased product - supplier cost price attached" } : {})
```

Plus 200 transactions. Run it (auth off, as at the start of the lab):

```bash
docker cp scripts/seed.js mongo-lab:/tmp/ && docker exec mongo-lab mongosh --quiet /tmp/seed.js
```

> With authentication on (the current state), the same command needs the admin login. Use the
> admin shell above and `load('/tmp/seed.js')`. **Careful:** re-seeding puts the plaintext
> passwords back, which undoes the Experiment 4 fix.

All the other data scripts, and how they run, are in the next section.

---

## 3. The MongoDB database

### 3.1 What runs where

| Thing | Where | Notes |
|---|---|---|
| MongoDB server | container `mongo-lab`, image `mongo:8.0` (currently **8.0.38**) | Started with `mongod --config /etc/mongo/mongod.conf` |
| Config | `config/mongod.conf` on the VPS → `/etc/mongo/mongod.conf` in the container (read-only) | Edit on the VPS, then `docker compose restart mongo` |
| Database files | `data/` on the VPS → `/data/db` in the container | About **371 MB** (mostly the 300k orders). Owned by the container's `mongodb` user (uid 999) |
| Server log | `logs/mongod.log` on the VPS → `/var/log/mongodb/mongod.log` | About 12 MB, appended to forever (`logAppend: true`) |
| Port | `127.0.0.1:27017` on the VPS | Not reachable from the internet |
| Shell | `mongosh`, **inside** the container | Run it with `docker exec`; nothing is installed on the VPS itself |

Because `data/` lives on the VPS disk, **removing or recreating the container doesn't lose data**.
Only deleting `data/` does.

### 3.2 Databases and collections (current state)

| Database | Collection | Documents | Indexes | Created by | Used in |
|---|---|---|---|---|---|
| `security_lab` | `users` | 20 (2 admins) | `_id` | `seed.js` | 2, 3, 4 |
| `security_lab` | `products` | 50 (5 internal) | `_id` | `seed.js` | 1, 3 |
| `security_lab` | `transactions` | 200 | `_id` | `seed.js` | (shop data) |
| `security_lab` | `api_tokens` | 3 | `_id` | `seed-exp4.js` | 4 |
| `security_lab` | `legacy_accounts` | 5 | `_id` | `seed-exp4.js` | 4 |
| `security_lab` | `orders` | 300,000 | `_id`, **`customer_1_created_at_-1`** | `seed-exp5.js` (+ index from the Experiment 5 fix) | 5 |
| `hr_payroll` | `employees` | 15 | `_id` | `seed-hr.js` | 3, 4 |
| `admin` | (users and roles) | 3 users, 1 custom role | — | `create-users.js` | 3, 5 |
| `config`, `local` | (MongoDB's own) | — | — | MongoDB | — |

**What the documents look like now** (after every fix; all fictional):

```javascript
// security_lab.users (password left out here; it is an $argon2id$ hash since Experiment 4)
{ _id: 1, username: 'charlotte1', name: 'Charlotte Fischer', email: 'charlotte1@example.com',
  role: 'admin', createdAt: ISODate('2026-01-01') }

// security_lab.products: one of the hidden "internal" products (Experiment 1's target)
{ _id: 10, name: 'laptops model 110', category: 'laptops', price: 1870, stock: 30,
  status: 'internal', internal_note: 'Unreleased product - supplier cost price attached' }

// security_lab.orders (Experiment 5)
{ _id: 1, order_no: 'ORD-0000001', customer: 'cust00000', created_at: ISODate('2025-01-01'),
  status: 'paid', total_eur: 0.99, ship_to: 'Teststrasse 0, 10000 Musterstadt' }

// security_lab.api_tokens: only a fingerprint and a hint remain (Experiment 4 fix)
{ service: 'payment-service', scope: 'charge', token_hint: '...c363', token_sha256: 'fbe5567a…' }

// security_lab.legacy_accounts: old MD5 wrapped in argon2id (Experiment 4 fix)
{ username: 'k.weber', scheme: 'argon2id(md5)', password_hash: '$argon2id$v=19$m=65536,t=3,p=4$…' }

// hr_payroll.employees: bank account encrypted (Experiment 4 fix)
{ _id: 1, name: 'Mia Becker', department: 'Engineering', salary_eur: 42000,
  performance_note: 'Under review - confidential', bank_account_enc: 'gAAAAABrGU0O…' }
```

### 3.3 Users and roles

| User | Role | Can do | Used by |
|---|---|---|---|
| `lab_admin` | `root` | Everything | **You**, for setup, seeding and migrations. Never the app |
| `app_overpriv` | `root` | Everything | The app in Experiment 3, stage B (**the mistake**, kept for the demo) |
| `app_least` | `shopApp` (custom) | `find` only, on 4 collections | **The app now** (the fix) |

`shopApp` privileges right now:

```
security_lab.products:     find
security_lab.users:        find
security_lab.transactions: find
security_lab.orders:       find     <- added by seed-exp5.js
```

So the app **can't** read `api_tokens`, `legacy_accounts`, `hr_payroll` or `admin`, and can't
write anything at all. The passwords for all three users are random and live only in `.env`.

### 3.4 How the data is created automatically

All data comes from **mongosh JavaScript files** in `scripts/`. Nothing is typed in by hand,
and every script is **safe to re-run**: it drops what it built last time and builds it again,
so you always get the same starting point.

| Script | Builds | Runs as | Started by |
|---|---|---|---|
| `scripts/seed.js` | `security_lab`: 20 users, 50 products, 200 transactions | no login (auth off) | You, once at the start |
| `scripts/seed-hr.js` | `hr_payroll.employees`: 15 staff | no login (auth off) | `exp3-demo.sh` |
| `scripts/create-users.js` | `lab_admin`, `app_overpriv`, `app_least`, role `shopApp` | none at first, then `lab_admin` | `exp3-auth.sh` |
| `scripts/seed-exp4.js` | Plaintext passwords and tokens, `api_tokens`, `legacy_accounts` (MD5), plaintext bank accounts | `lab_admin` | `exp4-demo.sh` |
| `app/exp4_migrate.py` | *Changes* the Experiment 4 data into hashed/encrypted form (Python, not mongosh) | `lab_admin` | `exp4-demo.sh` |
| `scripts/seed-exp5.js` | `orders`: 300,000 documents, no extra index; adds `orders` to `shopApp` | `lab_admin` | `exp5-demo.sh` |

**The techniques they use**

1. **Wipe, then rebuild:** this is what makes the scripts re-runnable.
   ```javascript
   db = db.getSiblingDB("security_lab");
   db.dropDatabase();                       // seed.js: start from nothing every time
   shop.orders.drop();                      // seed-exp5.js: only its own collection
   ```

2. **Generated, not hand-written:** loops plus simple arithmetic make realistic-looking, varied
   data that's **the same every run** (no randomness, so results can be repeated):
   ```javascript
   const first = ["Oliver", "Charlotte", "Lucas", ...], last = ["Miller", "Schneider", ...];
   for (let i = 1; i <= 20; i++) {
     const f = first[i % 10], l = last[(i * 3) % 10];          // mix names with modulo
     users.push({ _id: i, username: `${f.toLowerCase()}${i}`, password: `test-pass-${i}`,
                  role: i <= 2 ? "admin" : "customer" });       // first two are admins
   }
   const internal = i % 10 === 0;                               // every 10th product is hidden
   customer: `cust${pad((i * 7919) % CUSTOMERS)}`,              // 7919 is prime: spreads each
                                                                // customer across the whole collection
   ```
   Spreading customers out is on purpose: without an index, finding one customer's orders really
   does mean reading all 300,000.

3. **Random only where it should be:** secrets that must be unguessable use Node's `crypto`
   module inside mongosh:
   ```javascript
   const crypto = require("crypto");
   const hex = (n) => crypto.randomBytes(n).toString("hex");
   shop.users.updateOne({ _id: 3 }, { $set: { reset_token: hex(16) } });      // seed-exp4.js
   const md5 = (s) => crypto.createHash("md5").update(s).digest("hex");      // the weak legacy hash
   ```

4. **Batched inserts for big data:** 300,000 documents go in 5,000 at a time, so mongosh never
   holds them all in memory at once:
   ```javascript
   const N = 300000, BATCH = 5000;
   for (let b = 0; b < N; b += BATCH) {
     const docs = [];
     for (let i = b; i < b + BATCH; i++) docs.push({ _id: i + 1, ... });
     shop.orders.insertMany(docs, { ordered: false });   // ordered:false = faster bulk insert
   }
   ```

5. **Log in from inside the script, password from the environment:** once auth is on,
   scripts authenticate themselves. The password is never written in the file:
   ```javascript
   db.getSiblingDB("admin").auth("lab_admin", process.env.LAB_ADMIN_PASS);
   ```

6. **Print a summary at the end:** each script finishes with counts, which end up in the
   session log as evidence:
   ```javascript
   printjson({ users: db.users.countDocuments(), products: db.products.countDocuments(),
               internal_products: db.products.countDocuments({ status: "internal" }) });
   ```

### 3.5 How the scripts run through Docker

MongoDB lives in the container, and `scripts/` is **not** mounted into it. So every script is
**copied in** with `docker cp` and then run with the container's `mongosh`:

```bash
# auth OFF (the start of the lab): no login needed
docker cp scripts/seed.js mongo-lab:/tmp/ && docker exec mongo-lab mongosh --quiet /tmp/seed.js

# auth ON: pass the admin password into the container as an environment variable;
# the script itself calls db.auth(... process.env.LAB_ADMIN_PASS)
set -a; . ./.env; set +a
docker cp scripts/seed-exp5.js mongo-lab:/tmp/ && \
  docker exec -e LAB_ADMIN_PASS mongo-lab mongosh --quiet /tmp/seed-exp5.js
```

Part by part:

- **`docker cp <file> mongo-lab:/tmp/`**: copies the file from the VPS into the container's
  `/tmp`.
- **`docker exec mongo-lab mongosh ...`**: runs `mongosh` inside the running container. It
  connects to `localhost:27017` *inside* the container by default.
- **`--quiet`**: hides the startup banner, so only the script's own output is shown.
- **`-e LAB_ADMIN_PASS`** (no `=value`): passes the variable from your shell into the
  container. The password never appears on the command line, so other VPS users can't see it
  with `ps`.
- **`set -a; . ./.env; set +a`**: loads `.env` and exports every variable in it.

The Python migration runs differently. It needs the app's libraries (argon2, cryptography), so
it runs in a **one-off copy of the app container**:

```bash
docker compose run --rm -e LAB_ADMIN_PASS -e EXP4_FERNET_KEY app python exp4_migrate.py
```

- **`docker compose run app ...`**: starts a new temporary container from the app image, on
  the same network, so `mongo` resolves to the database.
- **`--rm`**: deletes the temporary container when it finishes.
- **`python exp4_migrate.py`**: replaces the normal `python app.py` command for this one run.

### 3.6 Useful database commands

Start an admin shell first (same as in section 2):

```bash
cd ~/mongo-lab && set -a; . ./.env; set +a
docker exec -it -e LAB_ADMIN_PASS mongo-lab mongosh --quiet --eval \
  "db.getSiblingDB('admin').auth('lab_admin', process.env.LAB_ADMIN_PASS)" --shell
```

Then, inside `mongosh`:

```javascript
show dbs                                         // list databases
use security_lab                                 // switch database
show collections                                 // list collections
db.users.countDocuments()                        // count documents
db.products.find({ status: "internal" }, { _id: 0, name: 1 })   // query with a projection
db.orders.getIndexes()                           // list indexes
db.orders.find({ customer: "cust00042" }).sort({ created_at: -1 }).limit(20)
  .explain("executionStats").executionStats.totalDocsExamined   // how much work a query does
db.getSiblingDB("admin").getUsers()              // database users
db.getSiblingDB("admin").getRole("shopApp", { showPrivileges: true })   // what the app may do
exit
```

Run one command without opening a shell:

```bash
docker exec -e LAB_ADMIN_PASS mongo-lab mongosh --quiet --eval \
  "db.getSiblingDB('admin').auth('lab_admin', process.env.LAB_ADMIN_PASS);
   db.getSiblingDB('security_lab').orders.countDocuments()"
```

### 3.7 Backup and restore

Take a full backup as **one compressed file** on the VPS. The password goes into a temporary
config file *inside the container*, never on a command line, and is deleted straight after:

```bash
cd ~/mongo-lab && set -a; . ./.env; set +a
umask 077                                        # backup file readable only by you
docker exec -e LAB_ADMIN_PASS mongo-lab sh -c \
  'printf "password: %s\n" "$LAB_ADMIN_PASS" > /tmp/d.yml &&
   mongodump --config /tmp/d.yml -u lab_admin --authenticationDatabase admin --archive --gzip;
   rm -f /tmp/d.yml' > ~/mongo-lab-backup-$(date +%F).archive.gz
ls -lh ~/mongo-lab-backup-*.archive.gz          # about 8 MB (the 371 MB of data compresses well)
```

To check a backup can be read **without** changing anything, add `--dryRun` to the restore
command below.

Restore from it. **This overwrites the current data** (`--drop` replaces collections):

```bash
docker exec -i -e LAB_ADMIN_PASS mongo-lab sh -c \
  'printf "password: %s\n" "$LAB_ADMIN_PASS" > /tmp/d.yml &&
   mongorestore --config /tmp/d.yml -u lab_admin --authenticationDatabase admin --archive --gzip --drop;
   rm -f /tmp/d.yml' < ~/mongo-lab-backup-YYYY-MM-DD.archive.gz
```

After Experiment 4, a backup contains only hashes and encrypted values. The bank accounts
can't be read without `EXP4_FERNET_KEY` from `.env`, so **back up `.env` separately and keep
it safe**. Without it, the encrypted fields are lost for good.

### 3.8 Rebuilding the whole database from scratch

This is the full order, from an empty database to the current state. **It deletes all lab data
and creates new passwords.** Take a backup first (3.7).

> These steps are put together from the lab's scripts. Each script was run during the
> experiments, but this exact full sequence hasn't been run end to end from an empty
> database.

```bash
cd ~/mongo-lab

# 0. Stop, and turn authentication OFF (the experiments start without it)
docker compose down
sed -i '/authorization: enabled/d' config/mongod.conf     # javascriptEnabled: false can stay

# 1. Delete the old data and passwords. data/ is owned by the container user, so use a throwaway root container
docker run --rm -v ~/mongo-lab:/w alpine rm -rf /w/data
rm -f .env

# 2. Start fresh and load the base data
docker compose up -d --build
sleep 5
docker cp scripts/seed.js mongo-lab:/tmp/ && docker exec mongo-lab mongosh --quiet /tmp/seed.js

# 3-5. Each demo builds its own data and applies its fix, in this order
bash scripts/exp3-demo.sh      # hr_payroll + users + auth ON + app_least
bash scripts/exp4-demo.sh      # insecure data -> argon2id / SHA-256 / encryption
bash scripts/exp5-demo.sh      # 300k orders -> index
```

Notes:

- `javascriptEnabled: false` doesn't stop the seed scripts. They run in `mongosh` (on the
  client side). The setting only blocks JavaScript **inside queries** on the server, such as
  `$where`.
- Experiments 1 and 2 need no extra data. They use what `seed.js` creates.
- `exp4-demo.sh` and `exp5-demo.sh` refuse to run until Experiment 3 has created `.env`.

### 3.9 MongoDB-related files

| File | What it does for the database |
|---|---|
| `docker-compose.yml` (service `mongo`) | Image, config file, data and log folders, localhost-only port |
| `config/mongod.conf` | Storage path, log file, port, **authorization**, **javascriptEnabled** |
| `scripts/seed.js` | Base data: `security_lab` users, products, transactions |
| `scripts/seed-hr.js` | `hr_payroll` database |
| `scripts/create-users.js` | Database users and the `shopApp` role |
| `scripts/exp3-auth.sh` | Generates passwords, runs `create-users.js`, turns auth on, restarts MongoDB |
| `scripts/exp3-reset.sh` | Turns auth off again and deletes `.env` |
| `scripts/use-app-user.sh` | Sets which database user the app connects as (`MONGO_URI` in `.env`) |
| `scripts/seed-exp4.js` | Insecure secrets for Experiment 4 |
| `app/exp4_migrate.py` | Hashes and encrypts the stored secrets (runs as `lab_admin`) |
| `app/exp4_tools.py` | Hash-speed test; decrypts one bank account to prove the key is needed |
| `scripts/seed-exp5.js` | 300,000 orders and the `orders` permission for `shopApp` |
| `scripts/exp5-demo.sh` | Creates the `{customer: 1, created_at: -1}` index (the fix) and shows `explain()` |
| `.env` *(not in git)* | `LAB_ADMIN_PASS`, `OVERPRIV_PASS`, `LEAST_PASS`, `EXP4_FERNET_KEY`, `MONGO_URI` |
| `data/` *(not in git)* | The database files |
| `logs/mongod.log` *(not in git)* | MongoDB's own log: connections, slow queries, auth failures |

---

## Experiment 1 — `$where` JavaScript injection

**Bug:** the product search pastes the user's text into JavaScript that MongoDB runs for every
document. A quote ends the string, and the rest becomes code that can cancel the
`status == 'public'` filter and show internal products.

**Files**

| File | Role |
|---|---|
| `app/app.py` → `/search/unsafe`, `/search/safe` | The vulnerable and the fixed search |
| `config/mongod.conf` → `javascriptEnabled: false` | Server-level fix |
| `scripts/seed.js` | The products, including the hidden "internal" ones |
| `sessions/2026-12-06_2324-exp1-build.log`, `sessions/2026-12-07_0001-exp1-test.log` | Recordings |

**The vulnerable code**

```python
@app.get("/search/unsafe")
def search_unsafe():
    q = request.args.get("q", "")
    js = f"this.status == 'public' && this.name.includes('{q}')"   # user text inside code
    log.warning("UNSAFE $where query: %s", js)
    try:
        results = list(db.products.find({"$where": js}, {"_id": 0}).limit(100))
    except OperationFailure as e:
        msg = (e.details or {}).get("errmsg", str(e))
        log.error("MongoDB rejected query: %s", msg)
        return jsonify(error=msg), 400
    return jsonify(query=js, count=len(results), results=results)
```

- `f"...('{q}')"`: the input is placed inside a JavaScript string. This is the bug.
- `{"$where": js}`: MongoDB runs that JavaScript once per product.
- `except OperationFailure`: once JavaScript is disabled, MongoDB refuses the query. The app
  returns that error as a 400 instead of crashing.

**The fix (code)**

```python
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
```

1. **Validate:** only letters, digits, spaces and `-`, at most 50 characters.
2. **Structured query:** `status: "public"` is a fixed condition, and `re.escape(q)` makes the
   input match as plain text. No JavaScript is involved.
3. **Projection:** `"internal_note": 0` never returns the internal note.
4. **`.limit(100)`**: a ceiling on result size.

**The fix (database)**, in `config/mongod.conf`:

```yaml
security:
  javascriptEnabled: false   # blocks $where, $function, $accumulator
```

**How to run it**

```bash
# after editing app.py
docker compose up -d --build app
# after editing mongod.conf
docker compose restart mongo

curl -sG http://127.0.0.1:5000/search/safe   --data-urlencode "q=model 11"     # normal search
curl -sG http://127.0.0.1:5000/search/unsafe --data-urlencode "q=model 11"     # now: JS disabled error
```

The home page `http://127.0.0.1:5000/` has a form for both searches.

**Expected now:** the safe search returns public products only. The unsafe search returns
`400 "no globalScriptEngine in $where parsing"`, because MongoDB refuses to run any JavaScript.

---

## Experiment 2 — NoSQL login bypass

**Bug:** the login puts the JSON values straight into the query. Sending an **object** like
`{"$ne": null}` instead of a string turns the password check into "password is not empty",
which is true for everyone.

**Files**

| File | Role |
|---|---|
| `app/app.py` → `/login/unsafe`, `/login/safe`, `password_ok()` | Vulnerable and fixed login |
| `sessions/2026-12-07_0040-exp2-login.log` | Recording |

**The vulnerable code**

```python
@app.post("/login/unsafe")
def login_unsafe():
    data = request.get_json(force=True, silent=True) or {}
    query = {"username": data.get("username"), "password": data.get("password")}   # objects allowed
    log.warning("UNSAFE login query: %s", query)
    user = db.users.find_one(query)
    if user:
        return jsonify(message="Login successful", user=user["username"], role=user["role"])
    return jsonify(error="Invalid username or password"), 401
```

**The fix**

```python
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
        log.warning("SAFE login rejected input types: username=%s password=%s",
                    type(username).__name__, type(password).__name__)
        return jsonify(error="Invalid username or password"), 400
    user = db.users.find_one({"username": username}, {"password": 1, "role": 1, "username": 1})
    if not user or not password_ok(user["password"], password):
        log.warning("SAFE login failed for username=%r", username)
        return jsonify(error="Invalid username or password"), 401
    log.info("SAFE login success for %s", username)
    return jsonify(message="Login successful", user=user["username"], role=user["role"])
```

1. **Type check:** both values must be strings, with sensible lengths. `{"$ne": null}` is
   rejected before the database sees it.
2. **Look up by username only:** the password never goes into the query.
3. **Compare in Python:** `ph.verify` for argon2id hashes (after Experiment 4), and
   `hmac.compare_digest` for plaintext (a constant-time comparison, so response timing doesn't
   leak how many characters matched).
4. **Same error for every failure:** an attacker can't tell which part was wrong.
5. **Log types, not values:** rejected attempts log `dict`/`str`, never the password typed.

**How to run it**

```bash
B=http://127.0.0.1:5000; J='Content-Type: application/json'
curl -s -X POST $B/login/safe   -H "$J" -d '{"username":"amelia3","password":"test-pass-3"}'   # real login
curl -s -X POST $B/login/unsafe -H "$J" -d '{"username":{"$ne":null},"password":{"$ne":null}}'
curl -s -X POST $B/login/safe   -H "$J" -d '{"username":{"$ne":null},"password":{"$ne":null}}'
```

**Expected:** the real login succeeds. The unsafe route logs in as an **admin** with no
password. The safe route answers `400 Invalid username or password`.

---

## Experiment 3 — Over-privileged database connection

**Bug:** `/export/unsafe` lets the caller pick **any** database and collection. How much leaks
depends only on **which MongoDB user the app logs in as**. The experiment keeps the bug and
changes the login in three stages:

| Stage | App's database login | What the same request reaches |
|---|---|---|
| A | none (auth OFF) | everything on the server |
| B | `app_overpriv` (role `root`) | still everything, including the database's user list |
| C | `app_least` (role `shopApp`, read-only on 3 shop collections) | only shop data; everything else refused |

**Files**

| File | Role |
|---|---|
| `app/app.py` → `/dbuser`, `/export/unsafe`, `/export/safe` | Shows the login; vulnerable and fixed export |
| `scripts/seed-hr.js` | Second database `hr_payroll` (15 fake employees) the shop never needs |
| `scripts/create-users.js` | Creates `lab_admin`, `app_overpriv`, `app_least` and the `shopApp` role |
| `scripts/exp3-auth.sh` | Makes `.env` passwords, creates users, turns auth ON, switches the app to `app_overpriv` |
| `scripts/use-app-user.sh` | Switches the app between `overpriv` and `least` |
| `scripts/exp3-demo.sh` | Runs stages A → B → C in one go |
| `scripts/exp3-reset.sh` | Back to auth OFF so it can be re-run |
| `EXP3-RUNBOOK.md` | Step-by-step manual version |
| `docker-compose.yml` (`MONGO_URI` from `.env`), `config/mongod.conf` (`authorization: enabled`), `.gitignore` (`.env`) | Config changes |
| `sessions/2026-12-08_2229-exp3-overpriv.log`, `..._2235-...` | Recordings |

**The vulnerable code and the fix**

```python
@app.get("/export/unsafe")
def export_unsafe():
    dbname = request.args.get("db", "security_lab")
    coll = request.args.get("collection", "products")
    try:
        docs = list(client[dbname][coll].find({}, {"_id": 0}).limit(20))   # any db, any collection
    except OperationFailure as e:
        return jsonify(error=(e.details or {}).get("errmsg", str(e))), 403  # MongoDB said no
    ...

EXPORTABLE = {"products": {"_id": 0, "name": 1, "category": 1, "price": 1}}

@app.get("/export/safe")
def export_safe():
    dbname = request.args.get("db", "security_lab")
    coll = request.args.get("collection", "products")
    if dbname != "security_lab" or coll not in EXPORTABLE:      # fixed db, allow-listed collection
        return jsonify(error="Export not allowed"), 400
    docs = list(db[coll].find({"status": "public"}, EXPORTABLE[coll]).limit(20))   # allow-listed fields
    return jsonify(source=f"security_lab.{coll}", count=len(docs), results=docs)
```

**The users and the least-privilege role** (`scripts/create-users.js`)

```javascript
admin.createRole({
  role: "shopApp",
  privileges: [
    { resource: { db: "security_lab", collection: "products" },     actions: ["find"] },
    { resource: { db: "security_lab", collection: "users" },        actions: ["find"] },
    { resource: { db: "security_lab", collection: "transactions" }, actions: ["find"] },
  ],
  roles: [],
});
recreateUser("lab_admin",    process.env.LAB_ADMIN_PASS, ["root"]);   // for YOU: setup and seeding only
recreateUser("app_overpriv", process.env.OVERPRIV_PASS,  ["root"]);   // THE MISTAKE
recreateUser("app_least",    process.env.LEAST_PASS,     [{ role: "shopApp", db: "admin" }]);   // THE FIX
```

- `find` only, so the app can't write, delete or drop anything.
- Listed collections only, so `hr_payroll` and `admin` are out of reach.
- Passwords come from environment variables (from `.env`) and never appear in the file.
- (Experiment 5 later adds `find` on `security_lab.orders` to the same role.)

**How `exp3-auth.sh` works** (shortened)

```bash
# 1. Random passwords in .env (only readable by you; .env is in .gitignore)
umask 077
printf 'LAB_ADMIN_PASS=%s\nOVERPRIV_PASS=%s\nLEAST_PASS=%s\n' \
  "$(openssl rand -hex 16)" "$(openssl rand -hex 16)" "$(openssl rand -hex 16)" > .env
# 2. Create the users inside the container (passwords passed as environment variables)
docker exec -e LAB_ADMIN_PASS -e OVERPRIV_PASS -e LEAST_PASS mongo-lab mongosh --quiet /tmp/create-users.js
# 3. Turn authentication on and restart MongoDB
sed -i 's/^security:$/security:\n  authorization: enabled   # Exp 3 fix: every connection must log in/' config/mongod.conf
docker compose restart mongo
# 5. App logs in as the over-privileged user for stage B
bash scripts/use-app-user.sh overpriv
```

**How `use-app-user.sh` switches the login**

```bash
URI="mongodb://$U:$P@mongo:27017/security_lab?authSource=admin"
sed -i '/^MONGO_URI=/d' .env
echo "MONGO_URI=$URI" >> .env
export MONGO_URI="$URI"        # Compose prefers a shell variable over .env
docker compose up -d app       # recreate the app container with the new login
```

The `export` line fixed a real bug from the first run: the shell still held the *old*
`MONGO_URI`, so the app stayed on `app_overpriv`.

**How to run it**

```bash
bash scripts/exp3-reset.sh     # only if auth is already on: back to stage A (makes NEW passwords later)
bash scripts/exp3-demo.sh      # stages A, B, C in one go
# or step by step: follow EXP3-RUNBOOK.md
# live demo, switching back and forth:
bash scripts/use-app-user.sh overpriv   # mistake: HR export leaks
bash scripts/use-app-user.sh least      # fix: HR export refused
```

> `exp3-demo.sh` stops if auth is already on, because stage A needs auth off. Running
> `exp3-reset.sh` deletes `.env` and with it `EXP4_FERNET_KEY`, so Experiment 4's encrypted bank
> accounts could no longer be decrypted. Only reset if you plan to redo Experiment 4 as well.

**Expected (stage C, the current state):**

```bash
curl -s http://127.0.0.1:5000/dbuser
# {"logged_in_as":[{"db":"admin","user":"app_least"}],"roles":[{"db":"admin","role":"shopApp"}]}
curl -s 'http://127.0.0.1:5000/export/unsafe?db=hr_payroll&collection=employees'   # 403 not authorized
curl -s 'http://127.0.0.1:5000/export/safe?db=hr_payroll&collection=employees'     # 400 Export not allowed
```

---

## Experiment 4 — Insecure cryptographic storage

**Bug:** secrets are stored in a readable form, and the profile route returns the whole user
document:

- user passwords and password-reset tokens in **plaintext**
- internal API tokens in **plaintext**
- legacy accounts with **unsalted MD5** (two accounts share a password, so they share a hash)
- employee bank accounts in **plaintext**

Anyone who gets the database, a backup or that API response gets everything.

**Files**

| File | Role |
|---|---|
| `app/app.py` → `/profile/unsafe`, `/profile/safe`, `password_ok()` | Field exposure and the fix; argon2id login |
| `scripts/seed-exp4.js` | Loads the insecure data (stage A); also undoes a previous fix |
| `app/exp4_migrate.py` | **The fix:** hashes and encrypts what's already stored |
| `app/exp4_tools.py` | `speed`: guesses per second per hash; `decrypt`: shows the key is needed |
| `scripts/exp4-demo.sh` | Runs stage A → fix → stage B, including a backup check |
| `app/requirements.txt` (`argon2-cffi`, `cryptography`), `app/Dockerfile` (`COPY *.py`) | Libraries and helper scripts in the image |
| `sessions/2026-12-09_1343-exp4-crypto-storage.log` | Recording |

**Field exposure and the fix**

```python
@app.get("/profile/unsafe")
def profile_unsafe():
    user = db.users.find_one({"username": request.args.get("username", "")}, {"_id": 0})   # ALL fields
    return jsonify(user) if user else (jsonify(error="Not found"), 404)

PUBLIC_PROFILE = {"_id": 0, "username": 1, "name": 1, "role": 1}                         # allow-list

@app.get("/profile/safe")
def profile_safe():
    user = db.users.find_one({"username": request.args.get("username", "")}, PUBLIC_PROFILE)
    return jsonify(user) if user else (jsonify(error="Not found"), 404)
```

An allow-list ("only these fields") keeps any future sensitive field hidden by default.

**The insecure starting data** (`scripts/seed-exp4.js`, shortened)

```javascript
const md5 = (s) => crypto.createHash("md5").update(s).digest("hex");
// passwords in plaintext
shop.users.updateOne({ _id: u._id }, { $set: { password: `test-pass-${u._id}` } });
// reset tokens in plaintext
[3, 7, 12].forEach(id => shop.users.updateOne({ _id: id }, { $set: { reset_token: hex(16) } }));
// legacy accounts: UNSALTED MD5, two share "Summer2026!" so they get the SAME hash
["j.fischer", "Summer2026!"], ["m.bauer", "Summer2026!"],
```

**The fix** (`app/exp4_migrate.py`, shortened)

```python
ph = PasswordHasher()                              # argon2id, random salt per hash, deliberately slow
fernet = Fernet(os.environ["EXP4_FERNET_KEY"])     # AES encryption key, kept in .env, NOT in the database
sha256 = lambda s: hashlib.sha256(s.encode()).hexdigest()

# 1. passwords -> argon2id   2. reset tokens -> SHA-256 fingerprint
{"$set": {"password": ph.hash(u["password"]), "reset_token_sha256": sha256(u["reset_token"])},
 "$unset": {"reset_token": ""}}
# 3. API tokens -> SHA-256 fingerprint + last 4 characters (to recognise it)
{"$set": {"token_sha256": sha256(t["token"]), "token_hint": "..." + t["token"][-4:]}, "$unset": {"token": ""}}
# 4. legacy MD5 (plaintext unknown) -> wrapped inside argon2id: argon2id(md5)
{"$set": {"scheme": "argon2id(md5)", "password_hash": ph.hash(a["password_hash"])}}
# 5. bank accounts -> encrypted with Fernet (AES-128 + HMAC)
{"$set": {"bank_account_enc": fernet.encrypt(e["bank_account"].encode()).decode()}, "$unset": {"bank_account": ""}}
```

| Data | Before | After | Why this method |
|---|---|---|---|
| User passwords | plaintext | **argon2id** | Slow and salted, so guessing is expensive and lookup tables don't work |
| Reset / API tokens | plaintext | **SHA-256 fingerprint** | Tokens are long and random, so a fast hash is enough to check them |
| Legacy MD5 accounts | unsalted MD5 | **argon2id(md5)** | The plaintext is unknown, so the old hash is wrapped; they upgrade at next login |
| Bank accounts | plaintext | **Fernet encryption** | Needs to be read back later, so it's encrypted (reversible with the key) rather than hashed |

The script runs as `lab_admin`, because the app's own login is read-only. It's safe to re-run:
it skips items that are already done.

**How to run it**

```bash
bash scripts/exp4-demo.sh
```

This needs Experiment 3 done first (`LAB_ADMIN_PASS` in `.env`). The demo:

1. adds `EXP4_FERNET_KEY` to `.env` if it's missing, and rebuilds the app
2. loads the insecure data (`seed-exp4.js`)
3. **stage A:** shows the stored secrets, the profile leak, a **full `mongodump` backup check**
   (it counts secrets readable as plain text in the backup), and the guesses per second for MD5,
   SHA-256 and argon2id
4. **the fix:** `docker compose run --rm -e LAB_ADMIN_PASS -e EXP4_FERNET_KEY app python exp4_migrate.py`
5. **stage B:** the same checks again, then shows login still works and decryption needs the key

Helper commands on their own:

```bash
docker exec lab-app python exp4_tools.py speed                                            # hash speed
docker compose run --rm -e LAB_ADMIN_PASS -e EXP4_FERNET_KEY app python exp4_tools.py decrypt
```

**Expected (current state):** `/profile/safe` shows only `username`, `name`, `role`. Stored
passwords start with `$argon2id$`. The backup check finds 0 plaintext passwords, API tokens and
bank accounts. Real logins still work.

---

## Experiment 5 — Unindexed, unbounded queries (DoS)

**Bug:** `/orders/unsafe` accepts any filter and any `limit` (0 means everything), with no time
limit. On top of that, the 300,000-order collection has **no index** on the searched fields. So
every request scans the whole collection, and a few at once slow the app down for everyone.

**Files**

| File | Role |
|---|---|
| `app/app.py` → `/orders/unsafe`, `/orders/safe` | Vulnerable and fixed orders query |
| `scripts/seed-exp5.js` | 300,000 orders from 5,000 customers, **no index**; grants `shopApp` read on `orders` |
| `scripts/exp5-demo.sh` | Stage A → fix (index) → stage B, with `explain()` and a load test |
| `sessions/2026-12-09_1627-exp5-unindexed-dos.log`, `..._1657-exp5-mode-a.log`, `..._1658-exp5-mode-b.log` | Recordings |

**The vulnerable code**

```python
@app.get("/orders/unsafe")
def orders_unsafe():
    filt = {}
    if request.args.get("customer"):
        filt["customer"] = request.args["customer"]
    limit = int(request.args.get("limit", 0))                     # default 0 = EVERYTHING
    docs, ms = timed(db.orders.find(filt, {"_id": 0}).sort("created_at", -1).limit(limit))
    return jsonify(count=len(docs), took_ms=ms, first=docs[:2])
```

**The fix (code)**

```python
@app.get("/orders/safe")
def orders_safe():
    customer = request.args.get("customer", "")
    limit = request.args.get("limit", "20")
    if not re.fullmatch(r"cust\d{5}", customer) or not limit.isdigit() or not 1 <= int(limit) <= 50:
        return jsonify(error="customer must look like cust00042 and limit must be 1-50"), 400
    try:
        docs, ms = timed(db.orders.find({"customer": customer}, {"_id": 0})
                         .sort("created_at", -1).limit(int(limit)).max_time_ms(500))
    except ExecutionTimeout:
        return jsonify(error="Query took too long"), 503
    return jsonify(count=len(docs), took_ms=ms, first=docs[:2])
```

1. **A customer is required** and must look like `cust00042`, so "give me everything" is
   impossible.
2. **`limit` must be 1–50.**
3. **`.max_time_ms(500)`**: MongoDB stops the query after 500 ms. The app answers 503 instead of
   hanging.

**The fix (database): a compound index that matches the query**

```javascript
db.getSiblingDB('security_lab').orders.createIndex({ customer: 1, created_at: -1 })
```

The index is ordered exactly like the query: filter by `customer`, sort by `created_at` newest
first. MongoDB jumps straight to one customer's orders, already sorted.

**The starting data** (`scripts/seed-exp5.js`, shortened)

```javascript
admin.grantPrivilegesToRole("shopApp", [
  { resource: { db: "security_lab", collection: "orders" }, actions: ["find"] },   // still read-only
]);
const N = 300000, CUSTOMERS = 5000, BATCH = 5000;     // inserted in batches of 5,000
customer: `cust${pad((i * 7919) % CUSTOMERS)}`,       // spread each customer over the whole collection
```

**How to run it**

```bash
bash scripts/exp5-demo.sh       # whole experiment
bash scripts/exp5-demo.sh a     # stage A only: reseed (drops the index) and show the problem
bash scripts/exp5-demo.sh b     # the fix (index) and stage B only
```

The demo measures:

- **`explain_q`:** how MongoDB runs "orders of `cust00042`, newest first, 20 rows". It shows
  the plan (`COLLSCAN` vs `IXSCAN`), documents read, and time.
- **`load`:** 30 requests, 10 at a time. It times a normal page before and during the load,
  showing the effect on other users.
- **`timeout_demo`:** a heavy full-collection sort with `maxTimeMS(50)`, which MongoDB cuts off.

**Expected (current state):**

| Check | Before (stage A) | After (stage B) |
|---|---|---|
| `explain` plan | `SORT > COLLSCAN`, **300,000** documents read | `LIMIT > FETCH > IXSCAN`, **20** documents read |
| `/orders/safe?customer=cust00042&limit=20` | slow (reads the whole collection) | a few ms (about 2–20 ms measured) |
| `/orders/safe?limit=50000` | — | `400` |
| `/orders/safe?customer=…&limit=50000` | — | `400` |

---

## File index

| Path | Experiment | What it is |
|---|---|---|
| `docker-compose.yml` | base, 3 | The two services; `MONGO_URI` from `.env` since Experiment 3 |
| `docker-compose.yml.before-exp3` | 3 | Snapshot before Experiment 3 |
| `config/mongod.conf` | base, 1, 3 | MongoDB config: JavaScript off (1), auth on (3) |
| `app/Dockerfile` | base, 4 | App image; copies all `*.py` since Experiment 4 |
| `app/requirements.txt` | base, 4 | flask, pymongo, plus argon2-cffi and cryptography (4) |
| `app/app.py` | 1–5 | The web app: unsafe and safe route for every experiment |
| `app/app.py.before-exp3/4/5` | 3, 4, 5 | Snapshots of `app.py` before each experiment |
| `app/exp4_migrate.py` | 4 | The hashing/encryption migration |
| `app/exp4_tools.py` | 4 | Hash speed test and decryption demo |
| `scripts/seed.js` | base | Users, products, transactions |
| `scripts/seed-hr.js` | 3 | `hr_payroll` database |
| `scripts/create-users.js` | 3 | DB users and the `shopApp` role |
| `scripts/exp3-auth.sh` | 3 | Passwords, users, auth on |
| `scripts/use-app-user.sh` | 3 | Switch app login (`overpriv` / `least`) |
| `scripts/exp3-demo.sh` / `exp3-reset.sh` | 3 | Run / reset Experiment 3 |
| `EXP3-RUNBOOK.md` | 3 | Manual steps for Experiment 3 |
| `scripts/seed-exp4.js` / `exp4-demo.sh` | 4 | Insecure data / run Experiment 4 |
| `scripts/seed-exp5.js` / `exp5-demo.sh` | 5 | 300k orders / run Experiment 5 |
| `sessions/*.log` | 1–5 | `script` recordings of every run |
| `.gitignore` | base, 3 | Ignores `data/`, `logs/`, `.env` |
| `.env` *(not in git)* | 3, 4 | Passwords, `MONGO_URI`, `EXP4_FERNET_KEY` |
| `data/`, `logs/` *(not in git)* | — | Database files and `mongod.log` |

---

## Git history

```
071b39b  Exp 5: unindexed, unbounded queries (DoS); index, limits and time limit
917dd9a  Exp 4: insecure cryptographic storage; argon2id passwords and safe profile
002b227  Exp 3: over-privileged database connection; auth ON and least-privilege app user
7e03e80  Exp 1-2: complete session recordings; log only input types on rejected safe login
eadab14  Exp 2: NoSQL injection login bypass (unsafe) and type-checked safe login
b770269  Exp 1 fix: disable server-side JavaScript (security.javascriptEnabled: false)
e31a0df  Exp 1: Flask app with unsafe $where search and safe search (localhost only)
2ea5ffd  Seed security_lab with fictional users, products, transactions
c8e28b9  Baseline: MongoDB 8.0 in Docker, localhost-only, auth OFF
```

See one experiment's full change with `git show <id>`, or the code at that point with
`git show <id>:app/app.py`.
