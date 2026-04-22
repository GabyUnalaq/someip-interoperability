/**
 * opensomeip Subscriber
 *
 * Discovers service 0x0001 offered by a vsomeip publisher via SOME/IP-SD,
 * then periodically polls it with method requests and prints the float value.
 *
 * Environment variables:
 *   SD_UNICAST         Own IP — needed to join multicast on the right interface
 *   SD_MULTICAST       SD multicast group (default: 239.255.255.251)
 *   CLIENT_INTERVAL_MS Poll period in ms (default: 2000)
 */

#include <iostream>
#include <thread>
#include <chrono>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <string>
#include <atomic>
#include <iomanip>

#include <sd/sd_client.h>
#include <sd/sd_types.h>
#include <transport/udp_transport.h>
#include <transport/endpoint.h>
#include <someip/message.h>

using namespace someip;
using namespace someip::sd;
using namespace someip::transport;

static constexpr uint16_t SERVICE_ID = 0x0001;
static constexpr uint16_t METHOD_ID  = 0x0001;
static constexpr int      REDISCOVER_AFTER    = 3;
static constexpr int      DEFAULT_INTERVAL_MS = 2000;

static volatile std::sig_atomic_t g_running = 1;
static void signal_handler(int) { g_running = 0; }

static std::string env(const char* key, const char* fallback) {
    const char* v = std::getenv(key);
    return (v && *v) ? std::string(v) : std::string(fallback);
}

static bool run_discovery(const std::string& sd_multicast,
                           const std::string& sd_unicast,
                           std::string& out_addr, uint16_t& out_port) {
    std::atomic<bool> found{false};

    SdConfig cfg;
    cfg.multicast_address = sd_multicast;
    cfg.multicast_port    = 30490;
    cfg.unicast_address   = sd_unicast;

    SdClient sd(cfg);
    if (!sd.initialize())
        return false;

    sd.find_service(SERVICE_ID, [&](const std::vector<ServiceInstance>& svcs) {
        for (const auto& s : svcs) {
            if (s.service_id == SERVICE_ID && !s.ip_address.empty() && s.port != 0) {
                out_addr = s.ip_address;
                out_port = s.port;
                found    = true;
            }
        }
    }, std::chrono::milliseconds(10000));

    int waited = 0;
    while (!found && waited < 15000 && g_running) {
        std::this_thread::sleep_for(std::chrono::milliseconds(200));
        waited += 200;
    }

    sd.shutdown();
    return found.load();
}

int main() {
    std::signal(SIGINT,  signal_handler);
    std::signal(SIGTERM, signal_handler);

    std::string sd_unicast   = env("SD_UNICAST",         "127.0.0.1");
    std::string sd_multicast = env("SD_MULTICAST",       "239.255.255.251");
    int interval_ms = DEFAULT_INTERVAL_MS;
    try { interval_ms = std::stoi(env("CLIENT_INTERVAL_MS", "2000")); } catch (...) {}

    std::cout << "=== opensomeip Subscriber ===" << std::endl;
    std::cout << "[subscriber] SD unicast:    " << sd_unicast   << std::endl;
    std::cout << "[subscriber] SD multicast:  " << sd_multicast << std::endl;
    std::cout << "[subscriber] Poll interval: " << interval_ms  << " ms" << std::endl;

    UdpTransport tp(Endpoint("0.0.0.0", 0));
    if (tp.start() != Result::SUCCESS) {
        std::cerr << "[subscriber] Failed to start transport" << std::endl;
        return 1;
    }

    std::string disc_addr;
    uint16_t    disc_port = 0;
    uint16_t    session   = 1;
    int         fails     = 0;

    while (g_running) {
        if (disc_addr.empty() || fails >= REDISCOVER_AFTER) {
            if (fails >= REDISCOVER_AFTER)
                std::cout << "[subscriber] Re-discovering service 0x"
                          << std::hex << SERVICE_ID << std::dec << "..." << std::endl;
            else
                std::cout << "[subscriber] Discovering service 0x"
                          << std::hex << SERVICE_ID << std::dec << "..." << std::endl;

            fails = 0;
            disc_addr.clear();

            if (!run_discovery(sd_multicast, sd_unicast, disc_addr, disc_port)) {
                std::cerr << "[subscriber] Service not found, retrying in 5s..." << std::endl;
                for (int i = 0; i < 50 && g_running; ++i)
                    std::this_thread::sleep_for(std::chrono::milliseconds(100));
                continue;
            }
            std::cout << "[subscriber] Found service at "
                      << disc_addr << ":" << disc_port << std::endl;
        }

        // Send request
        Endpoint server(disc_addr, disc_port);
        Message req(MessageId(SERVICE_ID, METHOD_ID),
                    RequestId(0x0001, session),
                    MessageType::REQUEST, ReturnCode::E_OK);

        bool ok = false;
        if (tp.send_message(req, server) == Result::SUCCESS) {
            for (int i = 0; i < 50 && !ok; ++i) {
                auto resp = tp.receive_message();
                if (resp) {
                    const auto& payload = resp->get_payload();
                    if (payload.size() >= sizeof(float)) {
                        float val;
                        std::memcpy(&val, payload.data(), sizeof(float));
                        std::cout << std::fixed << std::setprecision(1)
                                  << "[subscriber] value = " << val << std::endl;
                        ok = true;
                    }
                } else {
                    std::this_thread::sleep_for(std::chrono::milliseconds(20));
                }
            }
            if (!ok)
                std::cerr << "[subscriber] Timeout from " << server.to_string() << std::endl;
        } else {
            std::cerr << "[subscriber] Send failed to " << server.to_string() << std::endl;
        }

        if (ok) fails = 0; else ++fails;
        ++session;

        for (int i = 0; i < interval_ms / 100 && g_running; ++i)
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
    }

    tp.stop();
    return 0;
}
