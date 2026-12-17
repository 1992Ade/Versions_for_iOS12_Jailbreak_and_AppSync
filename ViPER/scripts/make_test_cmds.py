#!/usr/bin/env python3
"""Command files for the iOS 12 test build of the ViPER tweak (no app yet).

Same format as ViPER Player writes (ViperService.encodeCommands, read by
jailbreak/Tweak.mm): "VPC1", generation, then { i32 param, u32 size, payload }.
Payloads are ParamValue records (App/Viper/ViperParamPayload.swift):
u32 type, i32 index (-1), u32 count, value.

Usage: make_test_cmds.py <output dir>
"""
import os
import struct
import sys

MAGIC = 0x31435056  # "VPC1"

# Engine/ViperBridge.h, Shared/ViperLinkProtocol.h, App/Viper/ViperParams.swift
PARAM_PREGAIN_DB = 0x56500001
PARAM_ENABLE = 0x56500002
LINK_TARGET_MODE = 0x56500010
BASS_ENABLE = 0x10160
BASS_MODE = 0x10161
BASS_FREQUENCY = 0x10162
BASS_GAIN = 0x10163

TARGET_AUTO, TARGET_OUTPUT, TARGET_BOTH, TARGET_PROBE = 0, 1, 2, 3


def p_bool(v):
    return struct.pack("<IiIB", 1, -1, 1, 1 if v else 0)


def p_int(v):
    return struct.pack("<IiIi", 2, -1, 1, v)


def p_float(v):
    return struct.pack("<IiIf", 3, -1, 1, v)


def encode(cmds, generation):
    out = struct.pack("<II", MAGIC, generation)
    for param, payload in cmds:
        out += struct.pack("<iI", param, len(payload)) + payload
    return out


def bass(target):
    # ViPER Bass, Natural mode, 60 Hz, gain 6: clearly audible on music.
    return [
        (PARAM_ENABLE, p_bool(True)),
        (PARAM_PREGAIN_DB, p_float(0.0)),
        (LINK_TARGET_MODE, p_int(target)),
        (BASS_ENABLE, p_bool(True)),
        (BASS_MODE, p_int(0)),
        (BASS_FREQUENCY, p_int(60)),
        (BASS_GAIN, p_float(6.0)),
    ]


FILES = {
    # Generations must differ so the tweak notices each change.
    "0-probe-only.cmd": (101, [(PARAM_ENABLE, p_bool(True)), (LINK_TARGET_MODE, p_int(TARGET_PROBE))]),
    "1-bass-mixer.cmd": (102, bass(TARGET_AUTO)),
    "2-bass-output.cmd": (103, bass(TARGET_OUTPUT)),
    "3-bass-both.cmd": (104, bass(TARGET_BOTH)),
    "4-off.cmd": (105, [(PARAM_ENABLE, p_bool(False))]),
}


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, (gen, cmds) in FILES.items():
        with open(os.path.join(out, name), "wb") as f:
            f.write(encode(cmds, gen))
        print(name, os.path.getsize(os.path.join(out, name)), "bytes")


if __name__ == "__main__":
    main()
