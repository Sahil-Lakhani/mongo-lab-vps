"""Experiment 4 fix: protect sensitive data already stored in MongoDB. Safe to re-run (skips done items).

Run as lab_admin (the app's own login is read-only):
    docker compose run --rm -e LAB_ADMIN_PASS -e EXP4_FERNET_KEY app python exp4_migrate.py
"""
import hashlib, os
from argon2 import PasswordHasher
from cryptography.fernet import Fernet
from pymongo import MongoClient

# Password comes from the environment, so it never appears on a command line.
client = MongoClient(f"mongodb://lab_admin:{os.environ['LAB_ADMIN_PASS']}@mongo:27017/?authSource=admin")
shop, hr = client["security_lab"], client["hr_payroll"]

ph = PasswordHasher()                              # argon2id, random salt per hash, deliberately slow
fernet = Fernet(os.environ["EXP4_FERNET_KEY"])     # AES encryption key, kept in .env, NOT in the database
sha256 = lambda s: hashlib.sha256(s.encode()).hexdigest()

# 1. Passwords: plaintext -> argon2id.  2. Reset tokens: plaintext -> SHA-256 fingerprint.
n = 0
for u in shop.users.find({"password": {"$not": {"$regex": r"^\$argon2"}}}):
    upd = {"$set": {"password": ph.hash(u["password"])}}
    if "reset_token" in u:
        upd["$set"]["reset_token_sha256"] = sha256(u["reset_token"])
        upd["$unset"] = {"reset_token": ""}
    shop.users.update_one({"_id": u["_id"]}, upd)
    n += 1
print(f"users:            {n} passwords -> argon2id, reset tokens -> sha256")

# 3. API tokens: keep only a SHA-256 fingerprint (enough to check a token) and the last 4 characters (to recognise it).
n = 0
for t in shop.api_tokens.find({"token": {"$exists": True}}):
    shop.api_tokens.update_one({"_id": t["_id"]},
        {"$set": {"token_sha256": sha256(t["token"]), "token_hint": "..." + t["token"][-4:]}, "$unset": {"token": ""}})
    n += 1
print(f"api_tokens:       {n} tokens -> sha256 fingerprint")

# 4. Legacy MD5: the plaintext is unknown, so wrap the MD5 inside argon2id. Users move to plain argon2id at next login.
n = 0
for a in shop.legacy_accounts.find({"scheme": "md5"}):
    shop.legacy_accounts.update_one({"_id": a["_id"]},
        {"$set": {"scheme": "argon2id(md5)", "password_hash": ph.hash(a["password_hash"])}})
    n += 1
print(f"legacy_accounts:  {n} md5 hashes -> argon2id(md5)")

# 5. Personal data: encrypt bank accounts. Without the key the stored value is useless.
n = 0
for e in hr.employees.find({"bank_account": {"$exists": True}}):
    hr.employees.update_one({"_id": e["_id"]},
        {"$set": {"bank_account_enc": fernet.encrypt(e["bank_account"].encode()).decode()}, "$unset": {"bank_account": ""}})
    n += 1
print(f"hr employees:     {n} bank accounts -> encrypted (Fernet / AES-128 + HMAC)")
