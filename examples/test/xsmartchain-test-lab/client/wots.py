"""BNB PQ-Bridge reference signer. Educational only; never protect real assets with it."""
from hashlib import sha256
import secrets

W, CHAINS, HEIGHT = 16, 67, 16

def H(*p): return sha256(b"".join(p)).digest()

def digits(d):
    m = [x for b in d for x in (b >> 4, b & 15)]
    c = sum(W - 1 - x for x in m)
    return m + [(c >> 8) & 15, (c >> 4) & 15, c & 15]

def chain(x, i, start, end):
    for s in range(start, end):
        x = H(b"\x00", bytes([i, s]), x)
    return x

def sk(seed, index, i):
    return H(b"\x03", seed, index.to_bytes(4, "little"), bytes([i]))

def leaf(seed, index):
    return H(b"\x01", *[chain(sk(seed, index, i), i, 0, W - 1) for i in range(CHAINS)])

def sign(seed, index, digest):
    return [chain(sk(seed, index, i), i, 0, d) for i, d in enumerate(digits(digest))]

def recover(sig, digest):
    return H(b"\x01", *[chain(s, i, d, W - 1)
                        for i, (s, d) in enumerate(zip(sig, digits(digest)))])

def tree(leaves):
    levels = [leaves]
    while len(levels[-1]) > 1:
        l = levels[-1]
        levels.append([H(b"\x02", l[i], l[i + 1]) for i in range(0, len(l), 2)])
    return levels  # full key set: pass 2**HEIGHT leaves (slow, cache it)

def path(levels, index):
    return [lv[(index >> h) ^ 1] for h, lv in enumerate(levels[:-1])]

if __name__ == "__main__":
    seed, d = secrets.token_bytes(32), H(b"hello")
    s = sign(seed, 5, d)
    assert recover(s, d) == leaf(seed, 5)
    assert recover(s, H(b"other")) != leaf(seed, 5)
    print("self-test ok")
