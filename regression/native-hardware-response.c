// Compile with clang -framework CoreFoundation -framework IOKit.
#include <assert.h>
#include <stdio.h>
#include "../Sources/Gestures/Components/GlideMultitouchBridge.c"

static bool hardware_enabled = true;
static bool actuator_enabled = true;

static bool fake_supports(MTDeviceRef dev) {
    (void)dev;
    return true;
}

static void fake_set(MTDeviceRef dev, bool enabled) {
    (void)dev;
    hardware_enabled = enabled;
}

static void fake_actuation(void *actuator, bool enabled) {
    (void)actuator;
    actuator_enabled = enabled;
}

static void simulate(int count, int button) {
    int32_t states[5] = {3, 3, 3, 3, 3};
    GLDTSimulateTouchStatesForTest(states, count, button);
}

static void expect_response(bool enabled) {
    assert(hardware_enabled == enabled);
    assert(actuator_enabled == enabled);
}

int main(void) {
    tracked_device_count = 1;
    tracked_devices[0] = (MTDeviceRef)1;
    tracked_actuators[0] = (void *)1;
    supports_force_fn = fake_supports;
    set_force_response_fn = fake_set;
    set_actuations_enabled_fn = fake_actuation;

    for (int count = 0; count <= 5; count++) {
        simulate(count, 0);
        expect_response(true);
    }

    GLDTSetHardwareClickFingerMask(UINT64_C(1) << 3);
    simulate(2, 0);
    expect_response(true);
    int32_t early_states[] = {3, 3, 2};
    GLDTSimulateTouchStatesForTest(early_states, 3, 0);
    expect_response(false);
    simulate(4, 0);
    expect_response(true);

    simulate(3, 1);
    expect_response(false);
    simulate(4, 1);
    expect_response(false);
    internal_button_state_callback(NULL, 0, 0);
    expect_response(true);

    simulate(3, 0);
    expect_response(false);
    GLDTSetHardwareClickFingerMask(0);
    simulate(3, 0);
    expect_response(true);

    puts("PASS: native 0–5 contacts, early custom click, button release, disabling rules");
}
