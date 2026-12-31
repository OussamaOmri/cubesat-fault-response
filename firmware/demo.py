"""Live demo in three terminals (start all three with: powershell -File firmware/demo.ps1).
  input  : press a key to break the sensor
  board  : streams a real magnetometer signal and, after every block, asks the STM32 to judge it
  screen : the scrolling signal, the verdict and the action
The blue button on the NUCLEO freezes the sensor too. The terminals talk over UDP on this PC. The FPGA rules and the action
are worked out on the PC with the same rules as the VHDL (there is no FPGA board yet). Run ml/check_c.py first.
Usage: python firmware/demo.py input|board|screen [COM16]"""
import json, os, socket, sys, time
import numpy as np
from board import ROOT, ask, open_board
from check_c import load_all
from data import load_dataset, split
from guard import guard, limits, segments

BOARD = ("127.0.0.1", 50501)
SCREEN = ("127.0.0.1", 50502)
ACTIONS = {0: ("NORMAL", "0111", "nothing to do, keep running"),
           1: ("WATCH", "0111", "keep everything on, watch"),
           2: ("ISOLATE", "0011", "switch off the auxiliary rail"),
           3: ("BACKUP", "1011", "switch off the auxiliary rail, switch on the backup"),
           4: ("SAFE", "0010", "keep only communication on")}
LSB = 5e-9          # one count of the FPGA telemetry for this sensor


def level(sev):
    return 0 if sev == 0 else 1 if sev <= 3 else 2 if sev <= 7 else 3 if sev <= 11 else 4


WHY = {0: "nothing", 5: "sensor stuck", 6: "value outside limits", 8: "jump too large"}
FAULTS = {"f": ("sensor frozen", 60), "j": ("jump", 14), "n": ("noise", 90)}     # name, how many samples it lasts
CHUNK = 8                                                                       # samples per screen update
SHOWN = 192                                                                     # samples visible on the screen


def send(to, message):
    socket.socket(socket.AF_INET, socket.SOCK_DGRAM).sendto(json.dumps(message).encode(), to)


def listener(address, wait):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(address)
    s.settimeout(wait)
    return s


def input_terminal():
    import msvcrt                                       # single key presses (Windows)
    print("INPUT: break the sensor with a key.\n")
    print("  f  sensor freezes at zero\n  j  sudden jump\n  n  noise\n  q  quit all three windows")
    print("\nOr press the blue button on the NUCLEO (freeze).")
    while True:
        key = msvcrt.getwch().lower()
        if key in FAULTS or key == "q":
            send(BOARD, key)
            print(f"  sent: {FAULTS[key][0] if key in FAULTS else 'quit'}")
        if key == "q":
            break


def healthy_blocks():
    """Real healthy magnetometer test segments that both the model and the rules accept, with their durations."""
    signals = {sid: (v, d) for sid, v, d in load_all()}
    score = dict(zip(signals, np.fromfile(ROOT / "ml" / "out" / "proba_c.bin", "<f4")))
    test = split(load_dataset())[1]
    lim = limits(segments())[0]
    good = [signals[s] for s, a, c in zip(test.segment, test.anomaly, test.channel)
            if c == "CADC0872" and not a and score[s] < 0.05 and max(guard(np.rint(signals[s][0] / LSB).astype(int), lim)) == 0]
    return good[:10]


def board_terminal(port_name):
    blocks = healthy_blocks()
    port = open_board(port_name)
    keys = listener(BOARD, 0.01)
    print("BOARD: streaming the sensor signal to the screen terminal.")
    fault, left, number = None, 0, 0
    while True:
        clean, duration = blocks[number % len(blocks)]
        span, block = np.ptp(clean), []
        number += 1
        print(f"\nblock {number}: collecting {len(clean)} samples...", flush=True)
        for start in range(0, len(clean), CHUNK):
            port.write(b"\xb6")                                   # was the blue button pressed?
            key = "f" if port.read(1) == b"\x01" else None
            try:
                key = json.loads(keys.recv(100))
            except (socket.timeout, ConnectionError):
                pass
            if key == "q":
                send(SCREEN, "quit")
                return
            if key in FAULTS:
                fault, left = key, FAULTS[key][1]
                print(f"  fault injected: {FAULTS[key][0]}")
            chunk = clean[start:start + CHUNK].copy()
            for i in range(len(chunk)):
                if left > 0:
                    left -= 1
                    if fault == "f":
                        chunk[i] = 0.0
                    elif fault == "j":
                        chunk[i] += 0.6 * span
                    else:
                        chunk[i] += 0.2 * span * np.random.standard_normal()
            block += list(chunk)
            send(SCREEN, dict(samples=list(chunk), new_block=start == 0))
            time.sleep(0.09)
        frame, _, score, c_feat, c_model, _ = ask(port, block, duration)
        ms = (c_feat + c_model) / 72e3
        print(f"  STM32 answer: score {score:.3f}, frame {frame.hex(' ').upper()}, {ms:.0f} ms", flush=True)
        send(SCREEN, dict(block=number, score=score, severity=frame[2], risk=frame[3], ms=ms))


def screen_terminal():
    lim = limits(segments())[0]
    threshold = json.load(open(ROOT / "ml" / "out" / "threshold.json"))["threshold"]
    os.system("")                                       # lets the Windows console understand the cursor codes
    signal, block, verdict, alarm = [], [], None, "none yet"
    inbox = listener(SCREEN, 0.5)
    print("SCREEN: waiting for the board terminal...")
    while True:
        try:
            r = json.loads(inbox.recv(65535))
        except socket.timeout:
            continue
        if r == "quit":
            return
        if "samples" in r:
            if r["new_block"]:
                block = []
            block += r["samples"]
            signal = (signal + r["samples"])[-SHOWN:]
        else:
            verdict = r
        rules = max(guard(np.rint(np.array(block) / LSB).astype(int), lim))        # acts while the block is still coming in
        severity = verdict["severity"] if verdict else 0
        state, rails, action = ACTIONS[max(level(severity), level(rules))]
        lines = ["magnetometer, microtesla (live)", *plot(signal), "",
                 f"FPGA rules, now:      {WHY[rules]}"]
        if verdict:
            lines += [f"model, block {verdict['block']:<4}     {'ABNORMAL' if severity else 'normal':<9} score {verdict['score']:.3f}"
                      f" (alarm at {threshold:.3f}), severity {severity}"]
        else:
            lines += ["model:                collecting the first block..."]
        if state != "NORMAL":                           # stays on screen after the signal is healthy again
            cause = ([WHY[rules]] if rules else []) + ([f"model, block {verdict['block']}"] if severity else [])
            alarm = f"{time.strftime('%H:%M:%S')}  {state}, rails {rails}  ({' + '.join(cause)})"
        lines += ["", f"ACTION:  {state}, rails {rails} -> {action}", "", f"last alarm:  {alarm}"]
        print("\x1b[H" + "".join(line + "\x1b[K\n" for line in lines) + "\x1b[J", end="", flush=True)


def plot(values, width=64, height=11, top=80, bottom=-60):
    rows = [[" "] * width for _ in range(height)]
    for x in range(min(width, len(values) * width // SHOWN)):
        v = min(max(values[x * SHOWN // width] * 1e6, bottom), top)
        rows[int(round((top - v) / (top - bottom) * (height - 1)))][x] = "*"
    return [f"{top - i * (top - bottom) / (height - 1):6.0f} |{''.join(row)}" for i, row in enumerate(rows)]


if __name__ == "__main__":
    role = sys.argv[1] if len(sys.argv) > 1 else ""
    if role == "input":
        input_terminal()
    elif role == "board":
        board_terminal(sys.argv[2] if len(sys.argv) > 2 else "COM16")
    elif role == "screen":
        screen_terminal()
    else:
        print(__doc__)
