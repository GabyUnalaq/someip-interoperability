/**
 * vsomeip Publisher
 *
 * Offers service 0x0001 via vsomeip SD and responds to method 0x0001 requests
 * with the current simulated sensor value (float).
 *
 * Environment variables:
 *   SD_SERVICE_HOST     Own unicast IP (injected into vsomeip config by entrypoint)
 *   PUBLISH_INTERVAL_MS Value update period in ms (default: 1000)
 */

#include <vsomeip/vsomeip.hpp>
#include <iostream>
#include <thread>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <atomic>

static constexpr vsomeip::service_t       SERVICE_ID  = 0x0001;
static constexpr vsomeip::instance_t      INSTANCE_ID = 0x0001;
static constexpr vsomeip::method_t        METHOD_ID   = 0x0001;
static constexpr vsomeip::major_version_t MAJOR       = 0x01;

static constexpr float VALUE_MIN   =   0.0f;
static constexpr float VALUE_MAX   = 120.0f;
static constexpr float VALUE_DELTA =   5.0f;

static std::shared_ptr<vsomeip::application> app;
static float      g_value = VALUE_MIN;
static std::mutex g_mutex;
static std::atomic<bool> running{true};

static void oscillation_thread(int interval_ms) {
    float val = VALUE_MIN, delta = VALUE_DELTA;
    while (running) {
        { std::lock_guard<std::mutex> lk(g_mutex); g_value = val; }
        val += delta;
        if (val >= VALUE_MAX || val <= VALUE_MIN) delta = -delta;
        std::this_thread::sleep_for(std::chrono::milliseconds(interval_ms));
    }
}

int main() {
    int interval_ms = 1000;
    const char* v = std::getenv("PUBLISH_INTERVAL_MS");
    if (v && *v) { try { interval_ms = std::stoi(v); } catch (...) {} }

    std::cout << "=== vsomeip Publisher ===" << std::endl;
    std::cout << "[publisher] Service 0x" << std::hex << SERVICE_ID
              << " instance 0x" << INSTANCE_ID
              << " method 0x" << METHOD_ID << std::dec << std::endl;
    std::cout << "[publisher] Value range: " << VALUE_MIN << " - " << VALUE_MAX << std::endl;

    app = vsomeip::runtime::get()->create_application("vsomeip-publisher");
    if (!app->init()) {
        std::cerr << "[publisher] Failed to init vsomeip application" << std::endl;
        return 1;
    }

    app->register_state_handler([](vsomeip::state_type_e state) {
        if (state == vsomeip::state_type_e::ST_REGISTERED) {
            std::cout << "[publisher] Registered — offering service 0x"
                      << std::hex << SERVICE_ID << "/0x" << INSTANCE_ID
                      << std::dec << std::endl;
            app->offer_service(SERVICE_ID, INSTANCE_ID, MAJOR);
        }
    });

    app->register_message_handler(
        SERVICE_ID, INSTANCE_ID, METHOD_ID,
        [](const std::shared_ptr<vsomeip::message>& request) {
            float val;
            { std::lock_guard<std::mutex> lk(g_mutex); val = g_value; }

            std::cout << "[publisher] Request from client 0x"
                      << std::hex << request->get_client() << std::dec
                      << " — replying " << val << std::endl;

            auto response = vsomeip::runtime::get()->create_response(request);
            auto payload  = vsomeip::runtime::get()->create_payload();
            std::vector<vsomeip::byte_t> data(sizeof(float));
            std::memcpy(data.data(), &val, sizeof(float));
            payload->set_data(data);
            response->set_payload(payload);
            app->send(response);
        }
    );

    std::thread osc(oscillation_thread, interval_ms);
    app->start();
    running = false;
    osc.join();
    return 0;
}
