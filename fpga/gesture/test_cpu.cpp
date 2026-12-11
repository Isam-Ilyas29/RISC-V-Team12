#include "Vsuperscalar.h"
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <string>

int main(int argc, char** argv) {
    Vsuperscalar cpu;
    auto tick = [&] {
        cpu.clk = 0; cpu.eval();
        cpu.clk = 1; cpu.eval();
        cpu.clk = 0; cpu.eval();
    };
    cpu.rst = 1;
    cpu.host_pending = 0;
    cpu.trigger = 0;
    tick();
    cpu.rst = 0;

    // Hold the mailbox word steady while the firmware runs. A missing reply times out the test.
    auto send = [&](uint32_t word) {
        cpu.host_word = word;
        cpu.host_pending = 1;
        for (int cycle = 0; cycle < 10000; ++cycle) {
            cpu.eval();
            if (cpu.host_reply) {
                uint32_t result = cpu.reply_word;
                tick();
                cpu.host_pending = 0;
                tick();
                return result;
            }
            tick();
        }
        std::cerr << "CPU mailbox timeout\n";
        std::exit(1);
    };

    const std::string mode = argc == 2 ? argv[1] : "";
    if (mode == "--mailbox" || mode == "--filter") {
        if (mode == "--filter") send(0x46494c54);
        uint32_t word, expected;
        while (std::cin >> word >> expected) {
            uint32_t actual = send(word);
            if (actual != expected) {
                std::cerr << "Expected " << expected << ", got " << actual << '\n';
                return 1;
            }
        }
        return 0;
    }

    // The original coverage vectors contain 51 model words, then six frames with expected IDs.
    if (argc == 2) {
        uint32_t word, expected;
        for (int i = 0; i < 51; ++i) {
            if (!(std::cin >> word)) return 1;
            send(word);
        }
        for (int frame = 0; frame < 6; ++frame) {
            uint32_t label = 0;
            for (int i = 0; i < 16; ++i) {
                if (!(std::cin >> word)) return 1;
                label = send(word);
            }
            if (!(std::cin >> expected) || label != expected) return 1;
        }
        return 0;
    }

    // Each template uses a different byte lane. Sending the same pattern should return its class.
    for (int k = 0; k < 3; ++k) {
        send(-16 * (k + 1) * (k + 1));
        for (int i = 0; i < 16; ++i)
            send((k + 1u) << (8 * k));
    }
    for (unsigned k : {2u, 1u, 0u, 2u}) {
        uint32_t label = 0;
        for (int i = 0; i < 16; ++i)
            label = send((k + 1u) << (8 * k));
        if (label != k) return 1;
    }
    std::cout << "CPU classified four successive frames correctly\n";
}
