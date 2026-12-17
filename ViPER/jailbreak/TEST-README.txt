ViPER Player System, iOS 12 test build (no ViPER app yet)
=========================================================

Folder: /var/mobile/Library/ViPERPlayer

probe.txt       Audio report, rewritten every 5 s by mediaserverd: every audio
                unit the tweak sees, its format, calls, peak level, and whether
                ViPER processes it. If this file never appears, mediaserverd
                cannot write here (or the tweak is not loaded).

standalone/d_.cmd   The settings in use (all outputs). Installed as
                    "0-probe-only": observe only, the sound is not changed.

tests/          Settings to try. Copy one over standalone/d_.cmd (Filza:
                copy, then paste/replace, keep the name d_.cmd), then respring.
  0-probe-only.cmd   observe only, sound unchanged
  1-bass-mixer.cmd   ViPER Bass (strong) on the mixer units  (= "Auto")
  2-bass-output.cmd  ViPER Bass on the output units
  3-bass-both.cmd    ViPER Bass on both
  4-off.cmd          ViPER off

Test, with headphones and music playing:
  1. After installing: respring, play music ~10 s, open probe.txt.
  2. Try 1-bass-mixer: respring, listen (bass should be much stronger),
     then open probe.txt again ("proc yes", "viper ready").
  3. If nothing changes, try 2-bass-output, then 3-bass-both.
  4. Change the volume while it plays: if the bass boost stays the same
     strength at every volume, ViPER runs before the volume (as wanted).
Send back probe.txt from steps 1 and 2 (and 3 if used).
