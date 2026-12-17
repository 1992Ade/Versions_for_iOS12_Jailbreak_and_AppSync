// Host check of the iOS 12 test command files: each file is replayed into a
// ViPER bridge exactly as jailbreak/Tweak.mm does (Replay skips the
// tweak-only records), then a 60 Hz tone at -12 dBFS is processed.
// The bass files must boost it, probe-only and off must not change it.
//   cmd_test <dir with the .cmd files>

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>

#include "ViperBridge.h"

static const int32_t kTargetMode = 0x56500010, kKernel = 0x56500011;

static bool Apply(ViperBridge *b, const std::string &path, bool *enabled) {
    std::ifstream f(path, std::ios::binary);
    std::vector<uint8_t> d((std::istreambuf_iterator<char>(f)), {});
    if (d.size() < 8) return false;
    uint32_t magic;
    std::memcpy(&magic, d.data(), 4);
    if (magic != 0x31435056u) return false;
    size_t off = 8;
    *enabled = false;
    while (off + 8 <= d.size()) {
        int32_t param;
        uint32_t size;
        std::memcpy(&param, &d[off], 4);
        std::memcpy(&size, &d[off + 4], 4);
        off += 8;
        if (off + size > d.size()) return false;
        if (param == 0x56500002 && size >= 13) *enabled = d[off + 12] != 0;
        if (param != kTargetMode && param != kKernel &&
            viper_bridge_set_param(b, param, &d[off], size) != 0) {
            std::printf("  param 0x%x rejected\n", param);
            return false;
        }
        off += size;
    }
    return off == d.size();
}

static double RmsDb(ViperBridge *b, bool process) {
    const uint32_t sr = 48000, n = 512;
    std::vector<float> buf(n * 2);
    double e = 0;
    size_t count = 0;
    for (uint32_t blk = 0; blk < 400; blk++) {
        for (uint32_t i = 0; i < n; i++) {
            float x = 0.25f * std::sin(2 * M_PI * 60.0 * (blk * n + i) / sr);
            buf[2 * i] = buf[2 * i + 1] = x;
        }
        if (process) viper_bridge_process_f32_interleaved(b, buf.data(), n);
        if (blk >= 200) {
            for (float x : buf) e += double(x) * x;
            count += buf.size();
        }
    }
    return 10 * std::log10(e / count);
}

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    const std::string dir = argv[1];
    struct Case { const char *file; bool boost; };
    const Case cases[] = {{"0-probe-only.cmd", false}, {"1-bass-mixer.cmd", true}, {"2-bass-output.cmd", true},
                          {"3-bass-both.cmd", true}, {"4-off.cmd", false}};
    ViperBridge *ref = viper_bridge_create();
    const double dry = RmsDb(ref, false);
    viper_bridge_destroy(ref);
    int fail = 0;
    for (const auto &c : cases) {
        ViperBridge *b = viper_bridge_create();
        viper_bridge_configure(b, 48000, 2);
        bool enabled = false;
        if (!Apply(b, dir + "/" + c.file, &enabled)) {
            std::printf("%-18s PARSE/APPLY FAILED\n", c.file);
            fail = 1;
            viper_bridge_destroy(b);
            continue;
        }
        // The tweak only processes when enabled and the slot is targeted;
        // probe-only targets nothing, so it never reaches the bridge.
        const bool processes = enabled && std::strcmp(c.file, "0-probe-only.cmd") != 0;
        const double wet = RmsDb(b, processes);
        const double gain = wet - dry;
        const bool ok = c.boost ? gain > 3.0 : std::fabs(gain) < 0.1;
        std::printf("%-18s enabled %d  %+6.2f dB  %s\n", c.file, enabled, gain, ok ? "ok" : "FAIL");
        if (!ok) fail = 1;
        viper_bridge_destroy(b);
    }
    return fail;
}
