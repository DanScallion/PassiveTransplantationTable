import argparse, ctypes, glob, os, re, struct, sys

DEFAULT_OODLE = r"E:\Downloaded\Public\Tools\Oodle\x64\final\oo2core_9_win64.dll"
SAVE_ROOT = os.path.expandvars(r"%LOCALAPPDATA%\Pal\Saved\SaveGames")

CHARACTER_ID = b"\x0c\x00\x00\x00CharacterID\x00"
INSTANCE_ID = b"\x0b\x00\x00\x00InstanceId\x00"
RAW_DATA = b"\x08\x00\x00\x00RawData\x00"
NICK_NAME = b"\x09\x00\x00\x00NickName\x00"
PASSIVES = b"\x11\x00\x00\x00PassiveSkillList\x00"
OWNER = b"\x0f\x00\x00\x00OwnerPlayerUId\x00"
SANITY = b"\x0c\x00\x00\x00SanityValue\x00"
WORKER_SICK = b"\x0b\x00\x00\x00WorkerSick\x00"


def decompressor(dll):
    oodle = ctypes.WinDLL(dll)
    dec = oodle.OodleLZ_Decompress
    dec.restype = ctypes.c_int64
    dec.argtypes = [ctypes.c_void_p, ctypes.c_int64, ctypes.c_void_p, ctypes.c_int64] + [ctypes.c_int] * 3 + [
        ctypes.c_void_p, ctypes.c_int64, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int64, ctypes.c_int]
    return dec


def load(path, dec):
    with open(path, "rb") as f:
        raw = f.read()
    ulen, clen = struct.unpack_from("<II", raw, 0)
    if raw[8:11] != b"PlM":
        raise ValueError(f"{path}: not a PlM save ({raw[8:12]!r})")
    src = raw[12:12 + clen]
    out = ctypes.create_string_buffer(ulen)
    n = dec(src, len(src), out, ulen, 1, 0, 0, None, 0, None, None, None, 0, 3)
    if n != ulen:
        raise RuntimeError(f"{path}: decompressed {n} bytes, expected {ulen}")
    return out.raw


def fstr(d, o):
    n = struct.unpack_from("<i", d, o)[0]
    if n < 0:
        return d[o + 4:o + 4 - 2 * n].decode("utf-16-le")[:-1], o + 4 - 2 * n
    return d[o + 4:o + 4 + n - 1].decode("utf-8", "replace"), o + 4 + n


def prop(d, key, start, end, kind):
    k = d.find(key, start, end)
    if k < 0:
        return None
    o = k + len(key)
    ptype, o = fstr(d, o)
    if ptype != kind:
        return None
    o += 8
    if kind in ("NameProperty", "StrProperty"):
        return fstr(d, o + 1)[0]
    if kind == "FloatProperty":
        return round(struct.unpack_from("<f", d, o + 1)[0], 2)
    if kind == "EnumProperty":
        _, o = fstr(d, o)
        return fstr(d, o + 1)[0].split("::")[-1]
    inner, o = fstr(d, o)
    o += 1
    count = struct.unpack_from("<i", d, o)[0]
    o += 4
    values = []
    for _ in range(count):
        v, o = fstr(d, o)
        values.append(v)
    return values


def pals(level_path, dec):
    d = load(level_path, dec)
    starts = [m.start() for m in re.finditer(re.escape(CHARACTER_ID), d)]
    result = []
    for i, s in enumerate(starts):
        end = starts[i + 1] if i + 1 < len(starts) else len(d)
        nxt = d.find(RAW_DATA, s)
        if nxt >= 0:
            end = min(end, nxt)
        k = d.rfind(INSTANCE_ID, 0, s)
        g = d.find(b"Guid\x00", k, k + 200) if k >= 0 else -1
        species = prop(d, CHARACTER_ID, s, end, "NameProperty")
        if not species or d.find(OWNER, s, end) < 0:
            continue
        result.append({
            "id": d[g + 22:g + 38].hex() if g >= 0 else "?",
            "species": species,
            "nick": prop(d, NICK_NAME, s, end, "StrProperty") or "",
            "passives": prop(d, PASSIVES, s, end, "ArrayProperty") or [],
            "sanity": prop(d, SANITY, s, end, "FloatProperty"),
            "sick": prop(d, WORKER_SICK, s, end, "EnumProperty") or "None",
        })
    return result


def resolve_world(arg):
    if os.path.isfile(arg):
        return arg
    if os.path.isfile(os.path.join(arg, "Level.sav")):
        return os.path.join(arg, "Level.sav")
    hits = glob.glob(os.path.join(SAVE_ROOT, "*", arg + "*", "Level.sav"))
    if len(hits) == 1:
        return hits[0]
    raise SystemExit(f"cannot resolve save '{arg}' ({len(hits)} matches)")


def line(p):
    return (f'{p["id"][:8]}  {p["species"]:<24} {p["nick"]!r:<18} sanity={("default" if p["sanity"] is None else p["sanity"])!s:<7} '
            f'sick={p["sick"]:<16} {p["passives"]}')


def main():
    ap = argparse.ArgumentParser(description="Read Pal traits from Palworld Level.sav files.")
    ap.add_argument("--oodle", default=DEFAULT_OODLE)
    sub = ap.add_subparsers(dest="mode", required=True)
    a = sub.add_parser("list", help="list owned Pals")
    a.add_argument("save")
    a.add_argument("filter", nargs="?")
    b = sub.add_parser("diff", help="Pals whose traits changed between two saves")
    b.add_argument("before")
    b.add_argument("after")
    c = sub.add_parser("swapcheck", help="check that two Pals swapped their trait lists")
    c.add_argument("before")
    c.add_argument("after")
    c.add_argument("recipient", help="instance id prefix")
    c.add_argument("donor", help="instance id prefix")
    args = ap.parse_args()
    dec = decompressor(args.oodle)

    if args.mode == "list":
        flt = (args.filter or "").lower()
        for p in pals(resolve_world(args.save), dec):
            if flt in p["species"].lower() or flt in p["nick"].lower() or p["id"].startswith(flt):
                print(line(p))
        return 0

    before = {p["id"]: p for p in pals(resolve_world(args.before), dec)}
    after = {p["id"]: p for p in pals(resolve_world(args.after), dec)}

    if args.mode == "diff":
        changed = 0
        for k in sorted(set(before) & set(after)):
            if sorted(before[k]["passives"]) != sorted(after[k]["passives"]) or before[k]["species"].lower() != after[k]["species"].lower():
                changed += 1
                print(f'{k[:8]}  {after[k]["species"]} {after[k]["nick"]!r}: {before[k]["passives"]} -> {after[k]["passives"]}')
        print(f"owned Pals {len(before)} -> {len(after)}, only before {len(set(before) - set(after))}, "
              f"only after {len(set(after) - set(before))}, traits changed {changed}")
        return 0

    def pick(table, prefix):
        hits = [k for k in table if k.startswith(prefix.lower())]
        if len(hits) != 1:
            raise SystemExit(f"instance id prefix '{prefix}' matches {len(hits)} Pals")
        return table[hits[0]]

    rb, db = pick(before, args.recipient), pick(before, args.donor)
    ra, da = pick(after, args.recipient), pick(after, args.donor)
    print("before  recipient", line(rb))
    print("before  donor    ", line(db))
    print("after   recipient", line(ra))
    print("after   donor    ", line(da))
    ok = sorted(ra["passives"]) == sorted(db["passives"]) and sorted(da["passives"]) == sorted(rb["passives"])
    others = [k for k in set(before) & set(after) if k not in (rb["id"], db["id"])
              and sorted(before[k]["passives"]) != sorted(after[k]["passives"])]
    print("swap", "OK" if ok else "FAILED", f"| other Pals with changed traits: {len(others)}")
    for k in others:
        print("   ", line(after[k]), "was", before[k]["passives"])
    return 0 if ok and not others else 1


if __name__ == "__main__":
    sys.exit(main())
