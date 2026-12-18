ViPER Player System, iOS 12 test build (no ViPER app yet)
=========================================================

Folder: /var/mobile/Library/ViPERPlayer

diag.txt        Written every 2 s by SpringBoard: whether the tweak is loaded
                in SpringBoard and in mediaserverd, whether mediaserverd can
                write/read here (or in a fallback folder), how many audio
                units and render calls it saw, recent crash reports.
                If diag.txt is missing: the tweak is not loaded in SpringBoard
                (respring; check that your other tweaks work).
last-mediaserverd-crash.txt   Copy of the newest mediaserverd crash report.

disable         If this file exists, the tweak stays off in mediaserverd.
                Create it (any content) with Filza if the audio misbehaves.
                The tweak also creates it by itself if mediaserverd restarts
                3 times within 90 s (crash guard). Delete it and respring to
                turn the tweak back on.
survey          If this file exists (any content), mediaserverd also records
                the other audio functions it calls and wraps the render
                callbacks of its audio units, listed at the end of probe.txt.
                Off by default.

probe.txt       Audio report, rewritten every 5 s by mediaserverd: every audio
                unit the tweak sees, its format, calls, peak level, and whether
                ViPER processes it, then the survey (see "survey" below).

standalone/d_.cmd   The settings in use (all outputs). Installed as
                    "0-probe-only": observe only, the sound is not changed.

tests/          Settings to try. Copy one over standalone/d_.cmd (Filza:
                copy, then paste/replace, keep the name d_.cmd), then respring.
  0-probe-only.cmd   observe only, sound unchanged
  1-bass-mixer.cmd   ViPER Bass (strong) on the mixer units  (= "Auto")
  2-bass-output.cmd  ViPER Bass on the output units
  3-bass-both.cmd    ViPER Bass on both
  4-off.cmd          ViPER off

The package does not restart mediaserverd (killall can crash iOS on
Amethyst): after installing, reboot and re-jailbreak with Amethyst, tweaks on.

Test, with headphones and music playing:
  0. Create the file "survey" in this folder, then reboot + re-jailbreak.
  1. Play music ~20 s, open diag.txt and probe.txt.
  2. Try 1-bass-mixer: respring, listen (bass should be much stronger),
     then open probe.txt again ("proc yes", "viper ready").
  3. If nothing changes, try 2-bass-output, then 3-bass-both.
  4. Change the volume while it plays: if the bass boost stays the same
     strength at every volume, ViPER runs before the volume (as wanted).
Send back diag.txt and probe.txt (if present) from steps 1 and 2 (and 3),
and last-mediaserverd-crash.txt if there is one.
