"""Experiment 4 helpers.
    python exp4_tools.py speed     how many password guesses per second each hash allows
    python exp4_tools.py decrypt   decrypt one bank account with the key, then try a wrong key
"""
import hashlib, os, sys, time


def speed():
    from argon2 import PasswordHasher
    ph = PasswordHasher()
    tests = [("MD5", lambda b: hashlib.md5(b).hexdigest()),
             ("SHA-256", lambda b: hashlib.sha256(b).hexdigest()),
             ("argon2id", lambda b: ph.hash(b))]
    for name, fn in tests:
        n, start = 0, time.perf_counter()
        while time.perf_counter() - start < 1.0:
            fn(b"guess-%d" % n)
            n += 1
        print(f"{name:9} {n:>10,} guesses per second (one CPU core)")


def decrypt():
    from cryptography.fernet import Fernet, InvalidToken
    from pymongo import MongoClient
    client = MongoClient(f"mongodb://lab_admin:{os.environ['LAB_ADMIN_PASS']}@mongo:27017/?authSource=admin")
    e = client["hr_payroll"].employees.find_one({"_id": 1})
    enc = e["bank_account_enc"]
    print("stored in MongoDB: ", enc[:40] + "...")
    print("with the right key:", Fernet(os.environ["EXP4_FERNET_KEY"]).decrypt(enc.encode()).decode())
    try:
        Fernet(Fernet.generate_key()).decrypt(enc.encode())
    except InvalidToken:
        print("with a wrong key:   InvalidToken (cannot be read)")


{"speed": speed, "decrypt": decrypt}[sys.argv[1]]()
