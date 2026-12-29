#!/usr/bin/env python3
"""Run bounded small-window tests on a logged-in Mac. No input injection."""
import argparse
import re
import subprocess
import tempfile
import time

APP = ".build/debug/GentleNight"


def require(ok, reason):
    if not ok:
        raise RuntimeError(reason)


def run_case(flag="", cycles=1):
    args = [APP, "--smoke-test", "--smoke-cycles", str(cycles)]
    if flag:
        args.append(flag)
    print("Running", *args, flush=True)
    with tempfile.TemporaryFile(mode="w+t") as log:
        process = subprocess.Popen(args, stdout=log, stderr=subprocess.STDOUT)
        samples = []
        deadline = time.monotonic() + 15 + cycles * 6
        try:
            while process.poll() is None:
                require(time.monotonic() < deadline, "Window test timed out")
                if cycles > 1:
                    rss = subprocess.run(["ps", "-o", "rss=", "-p", str(process.pid)],
                                         capture_output=True, text=True, timeout=3)
                    if rss.stdout.strip().isdigit():
                        samples.append(int(rss.stdout))
                try:
                    process.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    pass
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
            log.seek(0)
            output = log.read()
            print(output, end="")
            if samples:
                print(f"RSS KiB first={samples[0]} last={samples[-1]} peak={max(samples)}")
    match = re.search(r"^WINDOW SCREENS ([1-9]\d*)$", output, re.M)
    require(match, "Missing display count")
    count = int(match.group(1))
    expected = count - int(flag == "--smoke-exclude-first")
    frozen = flag == "--smoke-freeze-second"
    require(process.returncode == (1 if frozen else 0), "Unexpected window test exit")
    injection = flag in ("--smoke-drop-black", "--smoke-unavailable", "--smoke-freeze-second")
    records = re.findall(r"^WINDOW (\d+) fade=(\d+) black=(true|false) recovery=(\d+) complete=(true|false)$",
                         output, re.M)
    require(len(records) == cycles * expected, "Missing or extra per-window records")
    for i in range(cycles):
        for index, record in enumerate(records[i*expected:(i+1)*expected], start=1):
            screen, fade, black, recovery, complete = record
            require(int(screen) == index, "Duplicate or missing window")
            if frozen and index == 2:
                require(int(fade) <= 1 and black == complete == "false" and int(recovery) == 0,
                        "The negative control did not freeze only the second window")
            else:
                require(int(fade) >= 3 and black == complete == "true" and int(recovery) >= 2,
                        "Incomplete presentation evidence")
        status = "FAIL" if frozen else "PASS"
        summary = f"WINDOW {status}: cycle={i+1} windows={expected} clean=true injected={str(injection).lower()}"
        require(summary in output.splitlines(), "Missing cleanup or fault confirmation")
    return count


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--soak", type=int, metavar="CYCLES")
    options = parser.parse_args()
    if options.soak is not None:
        if not 1 <= options.soak <= 1000:
            parser.error("Use 1 to 1000 cycles")
        run_case(cycles=options.soak)
    else:
        screens = run_case()
        for fault in ("--smoke-drop-black", "--smoke-unavailable"):
            require(run_case(fault) == screens, "Display count changed")
        if screens >= 2:
            for flag in ("--smoke-exclude-first", "--smoke-freeze-second"):
                require(run_case(flag) == screens, "Display count changed")
            print("NEGATIVE CONTROL PASS: freezing the second window caused the expected failure.")
        else:
            print("MULTI-DISPLAY SKIP: exclusion and freeze controls require extended displays.")
    print("Window checks complete.")
