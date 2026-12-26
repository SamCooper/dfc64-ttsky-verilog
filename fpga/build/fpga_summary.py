#!/usr/bin/env python3
"""One-page summary of a Yosys + nextpnr (Gowin) build log.

  python3 fpga_summary.py report.txt                 summarise a build
  python3 fpga_summary.py synth.log pnr.log          same, with split logs
  python3 fpga_summary.py report.txt --save good.json      remember this build
  python3 fpga_summary.py report.txt --compare good.json   show what changed

Exit code: 0 = nothing failed, 1 = something failed, 2 = could not read the log.
Needs only Python 3.8+. It reads what the tools printed; it does not check
function, or whether your clock-domain crossings are safe.
"""
import argparse
import json
import re
import signal
import sys

# ---- Tune these to taste ---------------------------------------------------
BOARD_MHZ = 27.0       # Tang Nano 9K oscillator
FULL_PERCENT = 75      # flag any resource used more than this
CHANGE_PERCENT = 10    # with --compare, flag resource changes above this
# Warnings that come from the tools themselves, not from your design.
NOISE = [
    r"brams_map\.v",
    r"Feature 'write_xaiger2' is experimental",
    r"AIG with boxes has internal fanout",
    r"The network is combinational",
]
# ----------------------------------------------------------------------------


def short(name, width=58):
    """Shorten the very long auto-generated names, keeping both ends."""
    name = name.strip().replace("\\", "")
    if len(name) <= width:
        return name
    head = (width - 3) * 2 // 3
    return name[:head] + "..." + name[-(width - 3 - head):]


def parse(lines):
    r = dict(errors=[], holds=[], warnings={}, noise=0, latches=[], loops=0,
             const_regs=[], memories={}, util={}, clocks={}, routed={},
             crossings=[], paths={}, pnr=False, finished=False, globals=False)
    hold = path = None
    for raw in lines:
        s = raw.rstrip("\n")

        # Errors. Hold violations span several lines, so track the current one.
        if "Hold/min time violation for" in s:
            m = re.search(r"clock '(?:posedge |negedge )?(.+)'", s)
            hold = dict(clock=m.group(1) if m else "?", skew=None, slack=None, sink="?")
            r["holds"].append(hold)
            path = None
            continue
        if re.match(r"(.*: )?ERROR: ", s):
            r["errors"].append(s.split("ERROR: ", 1)[1])
            continue
        if s.startswith("Info: Critical path report"):
            hold = None
            m = re.search(r"cross-domain path '(.+)' -> '(.+)':", s)
            if m:
                pair = [re.sub(r"^(pos|neg)edge ", "", g) for g in m.groups()]
                if pair not in r["crossings"]:
                    r["crossings"].append(pair)
                path = None
            else:
                m = re.search(r"for clock '(.+)' \(", s)
                path = dict(start=None, end=None, logic=0.0, routing=0.0) if m else None
                if m:
                    r["paths"][m.group(1)] = path
            continue
        m = re.match(r"Info:\s+(clk-skew|clk-to-q|setup|hold)\s+(-?[\d.]+)\s+(-?[\d.]+) (?:Source|Net) (\S+)", s)
        if m:
            kind, cur, total, name = m.groups()
            if hold is not None:
                if kind == "clk-skew":
                    hold["skew"] = float(cur)
                elif kind == "hold":
                    hold["slack"], hold["sink"] = float(total), name
                    hold = None
            elif path is not None:
                if kind == "clk-to-q":
                    path["start"] = name
                elif kind == "setup":
                    path["end"] = name
            continue
        m = re.match(r"Info: (-?[\d.]+) ns logic, (-?[\d.]+) ns routing", s)
        if m:
            if path is not None:
                path["logic"], path["routing"] = map(float, m.groups())
            path = None
            continue

        # Latches come first: newer Yosys versions print them as warnings.
        m = re.search(r"(?<!No )[Ll]atch inferred for signal [`'](.+?)'", s)
        if m:
            r["latches"].append(m.group(1).replace("\\", ""))
            continue

        # Warnings (ignore the closing "Warnings: 18 unique messages" line).
        if re.search(r"\bWarning: ", s):
            if any(re.search(p, s) for p in NOISE):
                r["noise"] += 1
            else:
                # Drop line numbers so that editing a file is not a "new" warning.
                text = re.sub(r"^Warning: ", "", s)
                key = re.sub(r":\d+(\.\d+-\d+\.\d+)?", "", text)
                r["warnings"].setdefault(key, text)
            continue

        # Yosys structural checks.
        m = re.match(r"Found (\d+) SCCs\.", s)
        if m:
            r["loops"] = max(r["loops"], int(m.group(1)))
        m = re.search(r"\(D = (\d+)'([01x]+), Q = (.+?)(?:, rval.*)?\)\.$", s)
        if m and int(m.group(1)) > 1:   # 1-bit constants are normally reset flags
            r["const_regs"].append("%s (always %s'%s)" % (
                m.group(3).replace("\\", ""), m.group(1), m.group(2)))

        # Memories.
        m = re.match(r"mapping memory (\S+) via (\S+)", s)
        if m:
            r["memories"][m.group(1)] = "RAM block (%s)" % m.group(2).strip("$_")
        m = re.match(r"using FF mapping for memory (\S+)", s)
        if m:
            r["memories"][m.group(1)] = "flip-flops/logic"

        # Place and route.
        if s.startswith("Info: Device utilisation"):
            r["pnr"] = True
        m = re.match(r"Info:\s+(\S+):\s+(\d+)/\s*(\d+)\s+\d+%", s)
        if m:
            r["util"][m.group(1)] = [int(m.group(2)), int(m.group(3))]
        m = re.search(r"Max frequency for clock\s+'(.+?)':\s+([\d.]+) MHz \((\w+) at ([\d.]+) MHz\)", s)
        if m:  # printed before and after routing; the last one wins
            r["clocks"][m.group(1)] = dict(mhz=float(m.group(2)), ok=m.group(3) == "PASS",
                                           target=float(m.group(4)))
        if s.startswith("Info: Routing globals"):
            r["globals"] = True
        m = re.match(r"Info:\s+'(.+?)' (?:net )?(?:was|is) routed (?:using )?(.+?)\.?$", s)
        if m:
            r["routed"][m.group(1)] = m.group(2)
        m = re.match(r"Info:\s+'(.+?)' net was routed\.$", s)
        if m:  # nextpnr words it this way for a net that goes through a BUFG
            r["routed"][m.group(1)] = "a clock buffer (BUFG)"
        if "Program finished normally" in s:
            r["finished"] = True
    return r


class Page:
    def __init__(self):
        self.fails, self.checks = 0, 0

    def head(self, title):
        print("\n" + title)

    def line(self, status, text, *detail):
        self.fails += status == "FAIL"
        self.checks += status == "CHECK"
        print("  %-6s %s" % (status, text))
        for d in detail:
            print("         " + d)


def some(items, n=6):
    items = list(items)
    more = ["... and %d more" % (len(items) - n)] if len(items) > n else []
    return items[:n] + more


def show(r, board_mhz):
    p = Page()

    p.head("ERRORS")
    if r["holds"]:
        slacks = [h["slack"] for h in r["holds"] if h["slack"] is not None]
        skews = [h["skew"] for h in r["holds"] if h["skew"] is not None]
        det = ["Data changes before the receiving clock edge has safely passed.",
               "A slower clock will NOT fix this; look at how the clock is routed."]
        if skews:
            det.append("Largest clock skew on these paths: %.2f ns" % max(map(abs, skews)))
        det += ["Clock: " + short(c) for c in sorted({h["clock"] for h in r["holds"]})]
        det += some("%6.2f ns  into %s" % (h["slack"] if h["slack"] is not None else 0, short(h["sink"], 48))
                    for h in sorted(r["holds"], key=lambda h: h["slack"] or 0))
        worst = ", worst %.2f ns" % min(slacks) if slacks else ""
        p.line("FAIL", "%d hold-time violations%s" % (len(r["holds"]), worst), *det)
    for e in some(dict.fromkeys(r["errors"]), 10):
        p.line("FAIL", e[:150])
    if not r["holds"] and not r["errors"]:
        p.line("OK", "none")
    if r["pnr"] and not r["finished"]:
        p.line("FAIL", "nextpnr did not reach its normal end; the log is cut short or it stopped")

    p.head("CLOCKS")
    for name, c in r["clocks"].items():
        how = r["routed"].get(name)
        if how is None:
            route, bad = "NOT on global routing", r["globals"]
        else:
            route, bad = "routed using " + how, not ("global resources only" in how or "BUFG" in how)
        status = "FAIL" if not c["ok"] else "CHECK" if bad else "OK"
        det = ["%.1f MHz achieved, checked against %.1f MHz" % (c["mhz"], c["target"]), route]
        if bad:
            det.append("Expect skew. Is this an intended clock? If so, put it through a BUFG.")
        p.line(status, short(name), *det)
    if not r["clocks"]:
        p.line("CHECK", "no clock results found" + ("" if r["pnr"] else " (no nextpnr output in this log)"))
    targets = {c["target"] for c in r["clocks"].values()}
    if targets and any(abs(t - board_mhz) > 0.05 for t in targets):
        p.line("CHECK", "timing was not checked at the board's %.0f MHz; add --freq %.0f to nextpnr"
               % (board_mhz, board_mhz), "A divided clock can run slower than this, so judge it separately.")
    for a, b in r["crossings"]:
        p.line("CHECK", "signals cross between clocks; confirm they are synchronised",
               "from " + short(a), "to   " + short(b))

    p.head("DESIGN CHECKS")
    undriven, other = [], []
    for text in r["warnings"].values():
        m = re.match(r"Wire (\S+?)\.\\?(.+?) is used but has no driver", text)
        (undriven if m else other).append(m.group(2).replace(" ", "") if m else text)
    undriven = list(dict.fromkeys(undriven))
    p.line("CHECK" if undriven else "OK", "undriven signals: %s" % (len(undriven) or "none"),
           *([", ".join(some(undriven, 12))] if undriven else []))
    p.line("CHECK" if r["const_regs"] else "OK", "registers that never change: %s"
           % (len(r["const_regs"]) or "none"), *some(r["const_regs"]))
    p.line("CHECK" if r["latches"] else "OK", "accidental latches: %s"
           % (len(r["latches"]) or "none"), *some(r["latches"]))
    p.line("CHECK" if r["loops"] else "OK", "logic loops: %s" % (r["loops"] or "none"))
    p.line("CHECK" if other else "OK", "other warnings: %s" % (len(other) or "none"),
           *some((o[:120] for o in other), 10))
    if r["noise"]:
        print("         (%d routine tool warnings hidden)" % r["noise"])

    p.head("SIZE")
    for name, (used, total) in r["util"].items():
        if used and total > 1:
            pct = 100 * used / total
            print("  %-6s %-12s %5d of %5d  %3.0f%%" % (
                "CHECK" if pct > FULL_PERCENT else "", name, used, total, pct))
            p.checks += pct > FULL_PERCENT
    for name, where in r["memories"].items():
        print("         memory %s: %s" % (short(name.split(".", 1)[-1], 40), where))

    if r["paths"]:
        p.head("SLOWEST PATH PER CLOCK")
        for clk, t in r["paths"].items():
            print("         " + short(clk))
            print("           from %s" % short(t["start"] or "?"))
            print("           to   %s" % short(t["end"] or "?"))
            print("           %.1f ns logic + %.1f ns routing" % (t["logic"], t["routing"]))
    return p


def snapshot(r):
    return dict(warnings=r["warnings"], const_regs=r["const_regs"], latches=r["latches"],
                clocks={k: c["mhz"] for k, c in r["clocks"].items()}, util=r["util"],
                memories=r["memories"])


def compare(p, old, new):
    p.head("CHANGES SINCE SAVED BUILD")
    before = p.checks
    fresh = [t for k, t in new["warnings"].items() if k not in old["warnings"]]
    if fresh:
        p.line("CHECK", "%d new warnings" % len(fresh), *some((t[:120] for t in fresh), 10))
    gone = len(set(old["warnings"]) - set(new["warnings"]))
    if gone:
        p.line("OK", "%d earlier warnings are gone" % gone)
    for key, label in (("const_regs", "registers that never change"), ("latches", "latches")):
        extra = [x for x in new[key] if x not in old[key]]
        if extra:
            p.line("CHECK", "new %s" % label, *some(extra))
    for name in sorted(set(old["util"]) | set(new["util"])):
        a, b = old["util"].get(name, [0])[0], new["util"].get(name, [0])[0]
        if a != b:
            pct = 100 * (b - a) / a if a else 100
            p.line("CHECK" if abs(pct) > CHANGE_PERCENT else "", "%s: %d -> %d (%+.0f%%)" % (name, a, b, pct))
    # Clock names are auto-generated and may change, so report added/removed ones too.
    for name in sorted(set(old["clocks"]) | set(new["clocks"])):
        a, b = old["clocks"].get(name), new["clocks"].get(name)
        if a is None or b is None:
            p.line("CHECK", "clock %s: %s" % ("added" if a is None else "removed or renamed", short(name)))
        elif a != b:
            pct = 100 * (b - a) / a
            p.line("CHECK" if pct < -CHANGE_PERCENT else "", "%s: %.1f -> %.1f MHz" % (short(name, 40), a, b))
    for name, where in new["memories"].items():
        if old["memories"].get(name, where) != where:
            p.line("CHECK", "memory %s moved to %s" % (name, where))
    if p.checks == before:
        p.line("OK", "nothing that needs attention")


def main():
    if hasattr(signal, "SIGPIPE"):      # allow piping into head or less
        signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    ap = argparse.ArgumentParser(description="One-page summary of a Yosys + nextpnr build log.")
    ap.add_argument("logs", nargs="+", help="log file(s), Yosys first")
    ap.add_argument("--freq", type=float, default=BOARD_MHZ, help="board clock in MHz (default %(default)s)")
    ap.add_argument("--save", metavar="FILE", help="save this build for later comparison")
    ap.add_argument("--compare", metavar="FILE", help="compare with a saved build")
    a = ap.parse_args()
    lines = []
    try:
        for f in a.logs:
            with open(f, errors="replace") as h:
                lines += h.readlines()
        old = json.load(open(a.compare)) if a.compare else None
    except (OSError, ValueError) as e:
        print("Cannot read input: %s" % e, file=sys.stderr)
        return 2
    if not any("Yosys" in l or "nextpnr" in l or l.startswith("Info: ") for l in lines):
        print("This does not look like a Yosys or nextpnr log.", file=sys.stderr)
        return 2

    r = parse(lines)
    print("FPGA BUILD SUMMARY  %s" % ", ".join(a.logs))
    p = show(r, a.freq)
    if old:
        compare(p, old, snapshot(r))
    result = "FAIL" if p.fails else "PASS" if r["pnr"] else "INCOMPLETE - synthesis only, no nextpnr output"
    print("\nRESULT: %s  (%d failed, %d to check)" % (result, p.fails, p.checks))
    if a.save:
        with open(a.save, "w") as h:
            json.dump(snapshot(r), h, indent=1)
        print("Saved to %s%s" % (a.save, "  (note: this build has failures)" if p.fails else ""))
    return 1 if p.fails else 0


if __name__ == "__main__":
    sys.exit(main())
