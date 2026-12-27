#!/usr/bin/env python3
"""CFE-1 Python reference + fixture validator. Usage: python3 cfe1_reference.py fingerprint-v1.json"""
import sys, json, struct, hashlib, unicodedata, math, uuid

CT = {"research": 1, "showTaskStatus": 2, "continueResearch": 3, "importAttachment": 4}
ORDER = {"unordered": 0, "ordered": 1}
HEXCH = set("0123456789abcdefABCDEF")
KNOWN_ERRORS = {"nonFiniteDecimal", "dateOutOfRange", "duplicateKeyAfterNFC", "lengthOverflow",
                "invalidInteger", "invalidUUID", "invalidBoolean", "invalidValueType", "invalidHex"}

class CFEError(Exception):
    pass

def u32(n):
    if not 0 <= n <= 0xFFFFFFFF: raise CFEError("lengthOverflow")
    return struct.pack(">I", n)

def nfc(s): return unicodedata.normalize("NFC", s).encode("utf-8")
def s_(x): b = nfc(x); return u32(len(b)) + b

def parse_int64(text):
    # 0 | -?[1-9][0-9]{0,18}; ASCII digits only; range-checked
    if not isinstance(text, str): raise CFEError("invalidInteger")
    digits = text[1:] if text.startswith("-") else text
    if not digits or len(digits) > 19 or any(c < "0" or c > "9" for c in digits):
        raise CFEError("invalidInteger")
    if digits[0] == "0" and (len(digits) > 1 or text.startswith("-")):
        raise CFEError("invalidInteger")
    v = int(text, 10)
    if not -2**63 <= v < 2**63: raise CFEError("invalidInteger")
    return v

def parse_hex64(text):
    # exactly 16 ASCII hex characters, either case; nothing else
    if not isinstance(text, str) or len(text) != 16 or any(c not in HEXCH for c in text):
        raise CFEError("invalidHex")
    return bytes.fromhex(text)

def parse_uuid(text):
    if not isinstance(text, str) or len(text) != 36: raise CFEError("invalidUUID")
    for i, c in enumerate(text):
        if i in (8, 13, 18, 23):
            if c != "-": raise CFEError("invalidUUID")
        elif c not in HEXCH: raise CFEError("invalidUUID")
    return uuid.UUID(text).bytes

def parse_bool(v):
    if v == "true": return b"\x01"
    if v == "false": return b"\x00"
    raise CFEError("invalidBoolean")

def value(p):
    t, v = p["t"], p["v"]
    if t == "string": return b"\x01" + s_(v)
    if t == "integer": return b"\x02" + struct.pack(">q", parse_int64(v))
    if t == "decimal":
        x = struct.unpack(">d", parse_hex64(v))[0]
        if not math.isfinite(x): raise CFEError("nonFiniteDecimal")
        if x == 0: x = 0.0
        return b"\x03" + struct.pack(">d", x)
    if t == "boolean": return b"\x04" + parse_bool(v)
    if t == "date": return b"\x05" + struct.pack(">q", parse_int64(v))
    if t == "url": return b"\x06" + s_(v)
    if t == "strings": return b"\x07" + u32(len(v)) + b"".join(s_(i) for i in v)
    if t == "attachmentIDs": return b"\x08" + u32(len(v)) + b"".join(parse_uuid(i) for i in v)
    if t == "entityID": return b"\x09" + s_(v)
    raise CFEError("invalidValueType")

def encode(ctype, params, attachments, order):
    entries = sorted(((nfc(p["k"]), p) for p in params), key=lambda e: e[0])
    for a, b in zip(entries, entries[1:]):
        if a[0] == b[0]: raise CFEError("duplicateKeyAfterNFC")
    out = b"CFE" + struct.pack(">H", 1) + bytes([CT[ctype]]) + u32(len(entries))
    for k, p in entries: out += u32(len(k)) + k + value(p)
    ids = [parse_uuid(a) for a in attachments]
    if order == "unordered": ids.sort()
    return out + bytes([ORDER[order]]) + u32(len(ids)) + b"".join(ids)

def date_ms(x):
    if not math.isfinite(x): raise CFEError("dateOutOfRange")
    scaled = x * 1000
    if not math.isfinite(scaled): raise CFEError("dateOutOfRange")
    v = round(scaled)
    if not -2**63 <= v < 2**63: raise CFEError("dateOutOfRange")
    return v

def validate_fixture(d):
    errs = []
    def is_strs(x): return isinstance(x, list) and all(isinstance(i, str) for i in x)
    def check_params(where, ps):
        if not isinstance(ps, list): errs.append(f"{where}: params not a list"); return
        for i, p in enumerate(ps):
            if not (isinstance(p, dict) and set(p) == {"k", "t", "v"} and isinstance(p["k"], str)
                    and isinstance(p["t"], str) and (isinstance(p["v"], str) or is_strs(p["v"]))):
                errs.append(f"{where}: malformed param #{i}")
    for key in ("vectors", "invalid_inputs", "date_conversion_vectors", "equal_pairs", "distinct_pairs", "expected_counts"):
        if key not in d: errs.append(f"missing key {key}")
    if errs: return errs
    ids = [v.get("vector_id") for v in d["vectors"]]
    if len(set(ids)) != len(ids) or None in ids: errs.append("vector_id not unique/present")
    for v in d["vectors"]:
        w = v.get("vector_id", "?")
        if v.get("fingerprint_version") != 1: errs.append(f"{w}: fingerprint_version != 1")
        if v.get("command_type") not in CT: errs.append(f"{w}: bad command_type")
        if v.get("attachment_order") not in ORDER: errs.append(f"{w}: bad attachment_order")
        h = v.get("expected_sha256")
        if not (isinstance(h, str) and len(h) == 64 and all(c in "0123456789abcdef" for c in h)): errs.append(f"{w}: bad expected_sha256")
        c = v.get("canonical_bytes_hex")
        if not (isinstance(c, str) and len(c) % 2 == 0 and all(ch in "0123456789abcdef" for ch in c)): errs.append(f"{w}: bad canonical_bytes_hex")
        inp = v.get("input")
        if not (isinstance(inp, dict) and is_strs(inp.get("attachments"))): errs.append(f"{w}: bad input"); continue
        check_params(w, inp.get("params"))
    for name in ("equal_pairs", "distinct_pairs"):
        if not d[name]: errs.append(f"{name} is empty")
        for pr in d[name]:
            if not (isinstance(pr, list) and len(pr) == 2 and all(isinstance(i, str) for i in pr)):
                errs.append(f"{name}: malformed pair {pr!r}"); continue
            if pr[0] == pr[1]: errs.append(f"{name}: pair of identical ids {pr}")
            for i in pr:
                if i not in ids: errs.append(f"{name}: unknown vector id {i}")
    iids = [x.get("id") for x in d["invalid_inputs"]]
    if len(set(iids)) != len(iids) or None in iids: errs.append("invalid_inputs id not unique/present")
    for x in d["invalid_inputs"]:
        if x.get("expected") not in KNOWN_ERRORS: errs.append(f"{x.get('id')}: unknown expected code {x.get('expected')!r}")
        check_params(x.get("id", "?"), x.get("params"))
        if "attachments" in x and not is_strs(x["attachments"]): errs.append(f"{x.get('id')}: bad attachments")
    for x in d["date_conversion_vectors"]:
        if not (isinstance(x.get("input_bits_hex"), str) and isinstance(x.get("expected"), str)): errs.append(f"date vector malformed: {x!r}")
    for k, n in d["expected_counts"].items():
        if k not in d or len(d[k]) != n: errs.append(f"count mismatch for {k}")
    return errs

def main(path):
    d = json.load(open(path)); fails = 0
    errs = validate_fixture(d)
    for e in errs: print("FIXTURE", e)
    if errs: print("fixture invalid; aborting"); sys.exit(2)
    H = {}
    for v in d["vectors"]:
        c = encode(v["command_type"], v["input"]["params"], v["input"]["attachments"], v["attachment_order"])
        h = hashlib.sha256(c).hexdigest(); H[v["vector_id"]] = h
        if c.hex() != v["canonical_bytes_hex"] or h != v["expected_sha256"]:
            print("FAIL", v["vector_id"]); fails += 1
    for a, b in d["equal_pairs"]:
        if H[a] != H[b]: print("FAIL equal", a, b); fails += 1
    for a, b in d["distinct_pairs"]:
        if H[a] == H[b]: print("FAIL distinct", a, b); fails += 1
    for x in d["invalid_inputs"]:
        try:
            encode("research", x["params"], x.get("attachments", []), "unordered")
            print("FAIL accepted", x["id"]); fails += 1
        except CFEError as e:
            if str(e) != x["expected"]: print("FAIL error", x["id"], e); fails += 1
    for x in d["date_conversion_vectors"]:
        try:
            f = struct.unpack(">d", parse_hex64(x["input_bits_hex"]))[0]
            r = str(date_ms(f))
        except CFEError as e:
            r = "INVALID_HEX" if str(e) == "invalidHex" else "REJECT"
        if r != x["expected"]: print("FAIL date", x["input_repr"], r, x["expected"]); fails += 1
    print("vectors", len(d["vectors"]), "invalid", len(d["invalid_inputs"]), "dates", len(d["date_conversion_vectors"]), "failures", fails)
    sys.exit(1 if fails else 0)

if __name__ == "__main__": main(sys.argv[1])
