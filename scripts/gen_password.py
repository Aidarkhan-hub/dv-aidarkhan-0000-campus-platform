#!/usr/bin/env python3
"""Print a random password that satisfies the variant's policy.

Always has upper, lower, digit and a symbol (symbols are a safe subset with no
quotes or backslashes, so the value can be used in SQL/shell without escaping).
Usage: gen_password.py [--min-length N] [--length N]
"""

import argparse
import secrets
import string

SYMBOLS = "!#%+-.:=?@^_~"


def generate(length: int) -> str:
    alphabet = string.ascii_letters + string.digits + SYMBOLS
    while True:
        pw = "".join(secrets.choice(alphabet) for _ in range(length))
        if (
            any(c.islower() for c in pw)
            and any(c.isupper() for c in pw)
            and any(c.isdigit() for c in pw)
            and any(c in SYMBOLS for c in pw)
        ):
            return pw


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--min-length", type=int, default=12)
    ap.add_argument("--length", type=int, default=24)
    a = ap.parse_args()
    print(generate(max(a.length, a.min_length)))
