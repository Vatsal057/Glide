#include "GlideMultitouchBridge.h"

#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stddef.h>
#include <string.h>

typedef void *MTDeviceRef;

typedef struct {
    float x;
    float y;
} MTPoint;

typedef struct {
    MTPoint position;
    MTPoint velocity;
} MTVector;

// This compatibility layout is deliberately contained in this bridge. The
// Swift runtime sees only GLDTouchPoint and can disable this provider if the
// framework or ABI is unavailable on a future macOS release.
typedef struct {
    int32_t frame;
    int32_t padding;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t finger_id;
    int32_t hand_id;
    MTVector normalized;
    float size;
    int32_t zero1;
    float angle;
    float major_axis;
    float minor_axis;
    MTVector millimeters;
    int32_t zero2[2];
    float unknown;
} MTTouch;

typedef int (*MTContactCallback)(MTDeviceRef, MTTouch *, int32_t, double, int32_t);
typedef MTDeviceRef (*MTDeviceCreateDefaultFunction)(void);
typedef void (*MTRegisterContactFrameCallbackFunction)(MTDeviceRef, MTContactCallback);
typedef void (*MTUnregisterContactFrameCallbackFunction)(MTDeviceRef, MTContactCallback);
typedef void (*MTDeviceStartFunction)(MTDeviceRef, int32_t);
typedef void (*MTDeviceStopFunction)(MTDeviceRef);
typedef void (*MTDeviceReleaseFunction)(MTDeviceRef);
typedef bool (*MTDeviceIsRunningFunction)(MTDeviceRef);
/// `int MTDeviceGetSensorSurfaceDimensions(MTDeviceRef, int32_t *w, int32_t *h)`.
/// Reports hundredths of a millimetre; a built-in trackpad answers e.g. 15780 x 9780.
typedef int32_t (*MTDeviceGetSurfaceDimensionsFunction)(MTDeviceRef, int32_t *, int32_t *);

static const char *framework_path =
    "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport";

static pthread_mutex_t state_lock = PTHREAD_MUTEX_INITIALIZER;
static void *framework_handle = NULL;
static MTDeviceRef device = NULL;
static GLDTFrameCallback client_callback = NULL;
static void *client_context = NULL;
static MTUnregisterContactFrameCallbackFunction unregister_callback = NULL;
static MTDeviceStopFunction stop_device = NULL;
static MTDeviceReleaseFunction release_device = NULL;
static MTDeviceIsRunningFunction device_is_running = NULL;
static MTDeviceGetSurfaceDimensionsFunction get_surface_dimensions = NULL;

typedef void (*MTButtonCallback)(MTDeviceRef, int32_t, double);
typedef void (*MTRegisterButtonStateCallbackFunction)(MTDeviceRef, MTButtonCallback);
typedef void (*MTUnregisterButtonStateCallbackFunction)(MTDeviceRef, MTButtonCallback);

static MTRegisterButtonStateCallbackFunction register_button_callback = NULL;
static MTUnregisterButtonStateCallbackFunction unregister_button_callback = NULL;
static GLDTButtonStateCallback client_button_callback = NULL;
static void *client_button_context = NULL;
static volatile int32_t last_button_state = 0;

typedef bool (*MTDeviceSupportsForceFunction)(MTDeviceRef);
typedef bool (*MTDeviceGetSystemForceResponseEnabledFunction)(MTDeviceRef);
typedef void (*MTDeviceSetSystemForceResponseEnabledFunction)(MTDeviceRef, bool);
typedef void *(*MTDeviceGetMTActuatorFunction)(MTDeviceRef);
typedef bool (*MTActuatorGetSystemActuationsEnabledFunction)(void *);
typedef void (*MTActuatorSetSystemActuationsEnabledFunction)(void *, bool);

typedef CFMutableArrayRef (*MTDeviceCreateListFunction)(void);
static MTDeviceCreateListFunction create_device_list_fn = NULL;

#define MAX_TRACKPAD_DEVICES 8
static MTDeviceRef tracked_devices[MAX_TRACKPAD_DEVICES];
static void *tracked_actuators[MAX_TRACKPAD_DEVICES];
static int tracked_device_count = 0;

static MTDeviceSupportsForceFunction supports_force_fn = NULL;
static MTDeviceGetSystemForceResponseEnabledFunction get_force_response_fn = NULL;
static MTDeviceSetSystemForceResponseEnabledFunction set_force_response_fn = NULL;
static MTDeviceGetMTActuatorFunction get_actuator_fn = NULL;
static MTActuatorGetSystemActuationsEnabledFunction get_actuations_enabled_fn = NULL;
static MTActuatorSetSystemActuationsEnabledFunction set_actuations_enabled_fn = NULL;
static bool desired_system_response_enabled = true;
static uint64_t hardware_click_finger_mask = 0;

void GLDTSetHardwareClickFingerMask(uint64_t mask) {
    pthread_mutex_lock(&state_lock);
    hardware_click_finger_mask = mask;
    pthread_mutex_unlock(&state_lock);
}

bool GLDTIsHardwareClickConfigured(int32_t count) {
    if (count < 3 || count > 32) return false;
    pthread_mutex_lock(&state_lock);
    bool configured = (hardware_click_finger_mask & (UINT64_C(1) << count)) != 0;
    pthread_mutex_unlock(&state_lock);
    return configured;
}

static volatile bool hardware_silenced_for_gesture = false;
static volatile int32_t current_active_contacts = 0;

static void apply_hardware_system_response(bool enabled) {
    pthread_mutex_lock(&state_lock);
    int count = tracked_device_count;
    MTDeviceRef devs[MAX_TRACKPAD_DEVICES];
    void *acts[MAX_TRACKPAD_DEVICES];
    for (int i = 0; i < count; i++) {
        devs[i] = tracked_devices[i];
        acts[i] = tracked_actuators[i];
    }
    pthread_mutex_unlock(&state_lock);

    for (int i = 0; i < count; i++) {
        MTDeviceRef dev = devs[i];
        if (dev != NULL && supports_force_fn && set_force_response_fn && supports_force_fn(dev)) {
            set_force_response_fn(dev, enabled);
        }
        void *actuator = acts[i];
        if (actuator != NULL && set_actuations_enabled_fn) {
            set_actuations_enabled_fn(actuator, enabled);
        }
    }
}

static void internal_button_state_callback(MTDeviceRef cb_device, int32_t buttonState, double timestamp) {
    (void)cb_device;
    pthread_mutex_lock(&state_lock);
    last_button_state = buttonState;
    GLDTButtonStateCallback cb = client_button_callback;
    void *ctx = client_button_context;
    bool custom_click = (hardware_click_finger_mask & (UINT64_C(1) << current_active_contacts)) != 0;
    pthread_mutex_unlock(&state_lock);

    if (buttonState == 0 && !custom_click) {
        if (hardware_silenced_for_gesture && desired_system_response_enabled) {
            hardware_silenced_for_gesture = false;
            apply_hardware_system_response(true);
        }
    }

    if (cb != NULL) {
        cb(buttonState, timestamp, ctx);
    }
}

static bool forwarding_gesture = false;
static double last_forwarded_timestamp = 0;
static int32_t last_forwarded_active_count = 0;
static int32_t last_forwarded_identifiers[32];
static float last_forwarded_x[32];
static float last_forwarded_y[32];
static GLDTStatus last_start_status = GLDTStatusStartFailed;

// Gesture rules all need 3+ contacts, so that is the default floor and sparser
// frames never reach Swift. GLDTSetMinimumContactCount lowers it for features
// that read fewer fingers (the corner TrackPoint).
static int32_t minimum_contact_count = 3;


// MultitouchSupport can deliver substantially faster than the app can display or act on.
// A 60 Hz ceiling preserves one update per display frame and prevents raw input from
// flooding Swift's main actor. Contact-count changes and the final release always pass.
static const double gesture_frame_interval = 1.0 / 60.0;
// Stationary contacts fluctuate slightly even when the fingers are resting. Compare
// against the last delivered positions so genuine slow movement still accumulates.
static const float gesture_position_delta = 0.0015f;

// Sparse frames — fewer contacts than any gesture rule needs — exist only for the
// TrackPoint, which integrates a direction continuously rather than matching a
// discrete gesture, and so wants every sample the hardware produces.
//
// The ceiling matters more than it looks: capping at 60 Hz against a trackpad that
// reports at ~82 Hz beats down to 41 Hz, because every second frame lands inside the
// interval and is dropped. That is fine for gesture matching and visibly steppy for
// a pointing stick. Well under the hardware period, so no frame is ever skipped, and
// the gesture path keeps its own ceiling untouched.
static const double sparse_frame_interval = 1.0 / 240.0;
static const float sparse_position_delta = 0.0004f;

static bool contacts_moved_meaningfully(
    const int32_t *identifiers,
    const float *x,
    const float *y,
    int32_t active_count,
    float minimum_position_delta
) {
    if (active_count != last_forwarded_active_count) {
        return true;
    }
    for (int32_t current_index = 0; current_index < active_count; current_index++) {
        int32_t previous_index = -1;
        for (int32_t candidate = 0; candidate < last_forwarded_active_count; candidate++) {
            if (last_forwarded_identifiers[candidate] == identifiers[current_index]) {
                previous_index = candidate;
                break;
            }
        }
        if (previous_index < 0 ||
            fabsf(x[current_index] - last_forwarded_x[previous_index]) >= minimum_position_delta ||
            fabsf(y[current_index] - last_forwarded_y[previous_index]) >= minimum_position_delta) {
            return true;
        }
    }
    return false;
}

static void remember_forwarded_contacts(
    const int32_t *identifiers,
    const float *x,
    const float *y,
    int32_t active_count
) {
    last_forwarded_active_count = active_count;
    for (int32_t index = 0; index < active_count; index++) {
        last_forwarded_identifiers[index] = identifiers[index];
        last_forwarded_x[index] = x[index];
        last_forwarded_y[index] = y[index];
    }
}

static bool resolve_symbol(void *handle, const char *name, void **result) {
    *result = dlsym(handle, name);
    return *result != NULL;
}

static int contact_frame_callback(
    MTDeviceRef callback_device,
    MTTouch *touches,
    int32_t count,
    double timestamp,
    int32_t frame
) {
    (void)callback_device;
    (void)frame;

    if (count < 0 || count > 32 || (count > 0 && touches == NULL)) {
        return 0;
    }

    int32_t active_count = 0;
    int32_t touch_contact_count = 0;
    int32_t active_identifiers[32];
    float active_x[32];
    float active_y[32];
    for (int32_t index = 0; index < count; index++) {
        int32_t st = touches[index].state;
        if (st >= 1 && st <= 4) {
            touch_contact_count++;
        }
        if (st == 3 || st == 4) {
            active_identifiers[active_count] = touches[index].identifier;
            active_x[active_count] = touches[index].normalized.position.x;
            active_y[active_count] = touches[index].normalized.position.y;
            active_count++;
        }
    }

    current_active_contacts = touch_contact_count;
    if (GLDTIsHardwareClickConfigured(touch_contact_count)) {
        if (!hardware_silenced_for_gesture) {
            hardware_silenced_for_gesture = true;
            apply_hardware_system_response(false);
        }
    } else if (last_button_state == 0) {
        if (hardware_silenced_for_gesture && desired_system_response_enabled) {
            hardware_silenced_for_gesture = false;
            apply_hardware_system_response(true);
        } else if (hardware_silenced_for_gesture) {
            hardware_silenced_for_gesture = false;
        }
    }

    pthread_mutex_lock(&state_lock);
    GLDTFrameCallback callback = client_callback;
    void *context = client_context;
    bool should_forward = false;
    int32_t minimum_contacts = minimum_contact_count;
    if (active_count >= minimum_contacts) {
        // Below the gesture floor nothing is being matched, so the sparse limits
        // apply; at three or more contacts the gesture pipeline's own gating is
        // preserved exactly, keeping frame-counted rules (candidate_frames) intact.
        bool sparse = active_count < 3;
        double minimum_frame_interval = sparse ? sparse_frame_interval : gesture_frame_interval;
        float minimum_position_delta = sparse ? sparse_position_delta : gesture_position_delta;

        bool started = !forwarding_gesture;
        bool contact_count_changed = active_count != last_forwarded_active_count;
        bool interval_elapsed =
            timestamp <= last_forwarded_timestamp ||
            timestamp - last_forwarded_timestamp >= minimum_frame_interval;
        bool moved = contacts_moved_meaningfully(
            active_identifiers,
            active_x,
            active_y,
            active_count,
            minimum_position_delta
        );
        forwarding_gesture = true;
        should_forward = started || contact_count_changed || (interval_elapsed && moved);
        if (should_forward) {
            last_forwarded_timestamp = timestamp;
            remember_forwarded_contacts(
                active_identifiers,
                active_x,
                active_y,
                active_count
            );
        }
    } else if (forwarding_gesture) {
        forwarding_gesture = false;
        should_forward = true;
        last_forwarded_timestamp = 0;
        last_forwarded_active_count = 0;
    }
    pthread_mutex_unlock(&state_lock);

    if (callback != NULL && should_forward) {
        GLDTouchPoint points[32];
        int32_t output_index = 0;
        for (int32_t index = 0; index < count; index++) {
            if (touches[index].state != 3 && touches[index].state != 4) {
                continue;
            }
            points[output_index].identifier = touches[index].identifier;
            points[output_index].state = touches[index].state;
            points[output_index].x = touches[index].normalized.position.x;
            points[output_index].y = touches[index].normalized.position.y;
            points[output_index].vx = touches[index].normalized.velocity.x;
            points[output_index].vy = touches[index].normalized.velocity.y;
            points[output_index].size = touches[index].size;
            output_index++;
        }
        callback(points, output_index, timestamp, context);
    }
    return 0;
}

GLDTStatus GLDTGetAvailabilityStatus(void) {
    void *handle = dlopen(framework_path, RTLD_LAZY | RTLD_LOCAL);
    if (handle == NULL) {
        return GLDTStatusFrameworkUnavailable;
    }
    bool available =
        dlsym(handle, "MTDeviceCreateDefault") != NULL &&
        dlsym(handle, "MTRegisterContactFrameCallback") != NULL &&
        dlsym(handle, "MTDeviceStart") != NULL &&
        dlsym(handle, "MTDeviceStop") != NULL;
    dlclose(handle);
    return available ? GLDTStatusAvailable : GLDTStatusRequiredSymbolsUnavailable;
}

GLDTStatus GLDTGetLastStartStatus(void) {
    pthread_mutex_lock(&state_lock);
    GLDTStatus status = last_start_status;
    pthread_mutex_unlock(&state_lock);
    return status;
}

bool GLDTIsAvailable(void) {
    return GLDTGetAvailabilityStatus() == GLDTStatusAvailable;
}

bool GLDTIsDeviceRunning(void) {
    pthread_mutex_lock(&state_lock);
    MTDeviceRef current_device = device;
    MTDeviceIsRunningFunction current_is_running = device_is_running;
    pthread_mutex_unlock(&state_lock);

    if (current_device == NULL) {
        return false;
    }
    // No predicate to ask means no grounds to tear a working device down, so the
    // caller is told everything is fine. MTDeviceIsAlive is deliberately not
    // consulted as a second opinion: measured on macOS 27, it reports false even
    // for a device that is delivering frames, so it says nothing about health.
    if (current_is_running == NULL) {
        return true;
    }
    return current_is_running(current_device);
}

void GLDTSetMinimumContactCount(int32_t count) {
    if (count < 1) {
        count = 1;
    } else if (count > 32) {
        count = 32;
    }
    pthread_mutex_lock(&state_lock);
    if (minimum_contact_count != count) {
        minimum_contact_count = count;
        // The forwarding window is keyed to the old threshold. Reset it so the
        // next frame is treated as a fresh start rather than diffed against
        // contacts that were captured under different gating.
        forwarding_gesture = false;
        last_forwarded_timestamp = 0;
        last_forwarded_active_count = 0;
    }
    pthread_mutex_unlock(&state_lock);
}

bool GLDTStart(GLDTFrameCallback callback, void *context) {
    if (callback == NULL) {
        pthread_mutex_lock(&state_lock);
        last_start_status = GLDTStatusInvalidCallback;
        pthread_mutex_unlock(&state_lock);
        return false;
    }

    pthread_mutex_lock(&state_lock);
    if (device != NULL) {
        client_callback = callback;
        client_context = context;
        forwarding_gesture = false;
        last_forwarded_timestamp = 0;
        last_forwarded_active_count = 0;
        last_start_status = GLDTStatusAvailable;
        pthread_mutex_unlock(&state_lock);
        return true;
    }
    pthread_mutex_unlock(&state_lock);

    // GLDTStop keeps the handle open on purpose (see the note there), so reuse
    // it rather than stacking a dlopen refcount on every sleep/wake cycle.
    pthread_mutex_lock(&state_lock);
    void *handle = framework_handle;
    pthread_mutex_unlock(&state_lock);

    // Only a handle opened by *this* call may be closed on the failure paths
    // below; a reused one is still referenced by framework_handle.
    bool opened_here = false;
    if (handle == NULL) {
        handle = dlopen(framework_path, RTLD_LAZY | RTLD_LOCAL);
        opened_here = handle != NULL;
    }
    if (handle == NULL) {
        pthread_mutex_lock(&state_lock);
        last_start_status = GLDTStatusFrameworkUnavailable;
        pthread_mutex_unlock(&state_lock);
        return false;
    }

    MTDeviceCreateDefaultFunction create_device = NULL;
    MTRegisterContactFrameCallbackFunction register_callback = NULL;
    MTDeviceStartFunction start_device = NULL;
    MTUnregisterContactFrameCallbackFunction resolved_unregister = NULL;
    MTDeviceStopFunction resolved_stop = NULL;
    MTDeviceReleaseFunction resolved_release = NULL;

    bool resolved =
        resolve_symbol(handle, "MTDeviceCreateDefault", (void **)&create_device) &&
        resolve_symbol(handle, "MTRegisterContactFrameCallback", (void **)&register_callback) &&
        resolve_symbol(handle, "MTDeviceStart", (void **)&start_device) &&
        resolve_symbol(handle, "MTDeviceStop", (void **)&resolved_stop);
    resolve_symbol(handle, "MTUnregisterContactFrameCallback", (void **)&resolved_unregister);
    resolve_symbol(handle, "MTDeviceRelease", (void **)&resolved_release);
    MTDeviceIsRunningFunction resolved_is_running = NULL;
    resolve_symbol(handle, "MTDeviceIsRunning", (void **)&resolved_is_running);
    // Optional: without it, callers fall back to a nominal trackpad size.
    MTDeviceGetSurfaceDimensionsFunction resolved_dimensions = NULL;
    resolve_symbol(handle, "MTDeviceGetSensorSurfaceDimensions", (void **)&resolved_dimensions);

    // Optional force response & actuator symbols
    resolve_symbol(handle, "MTDeviceCreateList", (void **)&create_device_list_fn);
    resolve_symbol(handle, "MTDeviceSupportsForce", (void **)&supports_force_fn);
    resolve_symbol(handle, "MTDeviceGetSystemForceResponseEnabled", (void **)&get_force_response_fn);
    resolve_symbol(handle, "MTDeviceSetSystemForceResponseEnabled", (void **)&set_force_response_fn);
    resolve_symbol(handle, "MTDeviceGetMTActuator", (void **)&get_actuator_fn);
    resolve_symbol(handle, "MTActuatorGetSystemActuationsEnabled", (void **)&get_actuations_enabled_fn);
    resolve_symbol(handle, "MTActuatorSetSystemActuationsEnabled", (void **)&set_actuations_enabled_fn);

    // Optional hardware button state callback symbols
    resolve_symbol(handle, "MTRegisterButtonStateCallback", (void **)&register_button_callback);
    resolve_symbol(handle, "MTUnregisterButtonStateCallback", (void **)&unregister_button_callback);

    if (!resolved) {
        if (opened_here) dlclose(handle);
        pthread_mutex_lock(&state_lock);
        last_start_status = GLDTStatusRequiredSymbolsUnavailable;
        pthread_mutex_unlock(&state_lock);
        return false;
    }

    MTDeviceRef created_device = create_device();
    if (created_device == NULL) {
        if (opened_here) dlclose(handle);
        pthread_mutex_lock(&state_lock);
        last_start_status = GLDTStatusDefaultDeviceUnavailable;
        pthread_mutex_unlock(&state_lock);
        return false;
    }

    pthread_mutex_lock(&state_lock);
    framework_handle = handle;
    device = created_device;
    client_callback = callback;
    client_context = context;
    forwarding_gesture = false;
    last_forwarded_timestamp = 0;
    last_forwarded_active_count = 0;
    unregister_callback = resolved_unregister;
    stop_device = resolved_stop;
    release_device = resolved_release;
    device_is_running = resolved_is_running;
    get_surface_dimensions = resolved_dimensions;
    last_start_status = GLDTStatusAvailable;
    bool target_response = desired_system_response_enabled;

    // Track default device and any devices in MTDeviceCreateList()
    for (int i = 0; i < tracked_device_count; i++) {
        if (tracked_devices[i] != NULL && tracked_devices[i] != device) {
            CFRelease(tracked_devices[i]);
        }
        tracked_devices[i] = NULL;
        tracked_actuators[i] = NULL;
    }
    tracked_device_count = 0;

    tracked_devices[tracked_device_count] = created_device;
    tracked_actuators[tracked_device_count] = get_actuator_fn ? get_actuator_fn(created_device) : NULL;
    tracked_device_count++;

    if (create_device_list_fn != NULL) {
        CFMutableArrayRef list = create_device_list_fn();
        if (list != NULL) {
            CFIndex list_count = CFArrayGetCount(list);
            for (CFIndex i = 0; i < list_count && tracked_device_count < MAX_TRACKPAD_DEVICES; i++) {
                MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
                if (dev == NULL) continue;
                bool already_tracked = false;
                for (int j = 0; j < tracked_device_count; j++) {
                    if (tracked_devices[j] == dev) {
                        already_tracked = true;
                        break;
                    }
                }
                if (!already_tracked) {
                    CFRetain(dev);
                    tracked_devices[tracked_device_count] = dev;
                    tracked_actuators[tracked_device_count] = get_actuator_fn ? get_actuator_fn(dev) : NULL;
                    tracked_device_count++;
                }
            }
            CFRelease(list);
        }
    }
    pthread_mutex_unlock(&state_lock);

    register_callback(created_device, contact_frame_callback);
    if (register_button_callback != NULL) {
        register_button_callback(created_device, internal_button_state_callback);
    }
    start_device(created_device, 0);

    apply_hardware_system_response(target_response);
    hardware_silenced_for_gesture = false;
    current_active_contacts = 0;
    return true;
}




bool GLDTGetSurfaceDimensions(double *width_mm, double *height_mm) {
    if (width_mm == NULL || height_mm == NULL) return false;

    pthread_mutex_lock(&state_lock);
    MTDeviceRef current_device = device;
    MTDeviceGetSurfaceDimensionsFunction current_get = get_surface_dimensions;
    pthread_mutex_unlock(&state_lock);

    if (current_device == NULL || current_get == NULL) return false;

    int32_t raw_width = 0;
    int32_t raw_height = 0;
    if (current_get(current_device, &raw_width, &raw_height) != 0) return false;
    if (raw_width <= 0 || raw_height <= 0) return false;

    // Hundredths of a millimetre.
    *width_mm = (double)raw_width / 100.0;
    *height_mm = (double)raw_height / 100.0;
    return true;
}

void GLDTStop(void) {
    pthread_mutex_lock(&state_lock);
    MTDeviceRef current_device = device;
    MTUnregisterContactFrameCallbackFunction current_unregister = unregister_callback;
    MTDeviceStopFunction current_stop = stop_device;
    MTDeviceReleaseFunction current_release = release_device;

    client_callback = NULL;
    client_context = NULL;
    forwarding_gesture = false;
    last_forwarded_timestamp = 0;
    last_forwarded_active_count = 0;
    device = NULL;
    unregister_callback = NULL;
    stop_device = NULL;
    release_device = NULL;
    device_is_running = NULL;
    pthread_mutex_unlock(&state_lock);

    if (current_device != NULL) {
        if (current_unregister != NULL) {
            current_unregister(current_device, contact_frame_callback);
        }
        if (unregister_button_callback != NULL) {
            unregister_button_callback(current_device, internal_button_state_callback);
        }
        if (current_stop != NULL) {
            current_stop(current_device);
        }
        // Restore system force response and actuations on exit
        if (hardware_silenced_for_gesture || !desired_system_response_enabled) {
            apply_hardware_system_response(true);
        }
        hardware_silenced_for_gesture = false;
        current_active_contacts = 0;
        if (current_release != NULL) {
            current_release(current_device);
        }
    }

    pthread_mutex_lock(&state_lock);
    for (int i = 0; i < tracked_device_count; i++) {
        if (tracked_devices[i] != NULL && tracked_devices[i] != current_device) {
            CFRelease(tracked_devices[i]);
        }
        tracked_devices[i] = NULL;
        tracked_actuators[i] = NULL;
    }
    tracked_device_count = 0;
    pthread_mutex_unlock(&state_lock);

    // `framework_handle` is deliberately kept, and dlclose is deliberately not
    // called. MTUnregisterContactFrameCallback gives no guarantee that an
    // in-flight contact_frame_callback on the multitouch thread has returned, so
    // unmapping the framework here could pull the code out from under a running
    // callback. Glide starts and stops the bridge on every sleep/wake cycle, so
    // that window is hit routinely. A retained handle costs one mapping for the
    // life of the process; GLDTStart reuses it on the next start.
}

void GLDTSetButtonStateCallback(GLDTButtonStateCallback callback, void *context) {
    pthread_mutex_lock(&state_lock);
    client_button_callback = callback;
    client_button_context = context;
    pthread_mutex_unlock(&state_lock);
}

int32_t GLDTGetLastButtonState(void) {
    return last_button_state;
}

void GLDTSetLastButtonStateForTest(int32_t state) {
    pthread_mutex_lock(&state_lock);
    last_button_state = state;
    pthread_mutex_unlock(&state_lock);
}


bool GLDTSetSystemResponseEnabled(bool enabled) {
    pthread_mutex_lock(&state_lock);
    desired_system_response_enabled = enabled;
    pthread_mutex_unlock(&state_lock);

    apply_hardware_system_response(enabled);
    return true;
}

bool GLDTGetSystemResponseEnabled(void) {
    pthread_mutex_lock(&state_lock);
    bool desired = desired_system_response_enabled;
    int count = tracked_device_count;
    void *first_actuator = count > 0 ? tracked_actuators[0] : NULL;
    MTDeviceRef first_dev = count > 0 ? tracked_devices[0] : NULL;
    pthread_mutex_unlock(&state_lock);

    if (first_actuator != NULL && get_actuations_enabled_fn != NULL) {
        return get_actuations_enabled_fn(first_actuator);
    }
    if (first_dev != NULL && get_force_response_fn != NULL) {
        return get_force_response_fn(first_dev);
    }
    return desired;
}

void GLDTSimulateTouchStatesForTest(const int32_t *states, int32_t count, int32_t buttonState) {
    MTTouch touches[32];
    if (count > 32) count = 32;
    for (int32_t i = 0; i < count; i++) {
        memset(&touches[i], 0, sizeof(MTTouch));
        touches[i].identifier = i + 1;
        touches[i].state = states[i];
        touches[i].normalized.position.x = 0.3f + 0.1f * (float)i;
        touches[i].normalized.position.y = 0.5f;
        touches[i].size = 1.0f;
    }
    pthread_mutex_lock(&state_lock);
    last_button_state = buttonState;
    pthread_mutex_unlock(&state_lock);
    contact_frame_callback(device, touches, count, 100.0, 1);
}



// ─────────────────────────────────────────────
// MARK: - IOKit Event Status Driver Control
// ─────────────────────────────────────────────

#include <IOKit/IOKitLib.h>

typedef io_connect_t (*NXOpenEventStatusFn)(void);
typedef void (*NXCloseEventStatusFn)(io_connect_t);

static io_connect_t g_evs_handle = 0;
static pthread_mutex_t g_evs_lock = PTHREAD_MUTEX_INITIALIZER;

static io_connect_t get_evs_handle(void) {
    pthread_mutex_lock(&g_evs_lock);
    if (!g_evs_handle) {
        NXOpenEventStatusFn open_fn = (NXOpenEventStatusFn)dlsym(RTLD_DEFAULT, "NXOpenEventStatus");
        if (open_fn) {
            g_evs_handle = open_fn();
        }
    }
    io_connect_t h = g_evs_handle;
    pthread_mutex_unlock(&g_evs_lock);
    return h;
}

bool GLDTSetSystemGestureProperties(CFDictionaryRef properties) {
    if (!properties) return false;
    io_connect_t handle = get_evs_handle();
    if (!handle) return false;
    kern_return_t kr = IOConnectSetCFProperties(handle, properties);
    if (kr != KERN_SUCCESS) {
        pthread_mutex_lock(&g_evs_lock);
        NXCloseEventStatusFn close_fn = (NXCloseEventStatusFn)dlsym(RTLD_DEFAULT, "NXCloseEventStatus");
        if (close_fn && g_evs_handle) {
            close_fn(g_evs_handle);
        }
        NXOpenEventStatusFn open_fn = (NXOpenEventStatusFn)dlsym(RTLD_DEFAULT, "NXOpenEventStatus");
        g_evs_handle = open_fn ? open_fn() : 0;
        handle = g_evs_handle;
        pthread_mutex_unlock(&g_evs_lock);
        if (handle) {
            kr = IOConnectSetCFProperties(handle, properties);
        }
    }
    return kr == KERN_SUCCESS;
}

bool GLDTSetSystemGestureProperty(const char *key, int value) {
    if (!key) return false;
    CFStringRef cfKey = CFStringCreateWithCString(kCFAllocatorDefault, key, kCFStringEncodingUTF8);
    if (!cfKey) return false;
    CFNumberRef cfVal = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &value);
    if (!cfVal) {
        CFRelease(cfKey);
        return false;
    }
    CFMutableDictionaryRef dict = CFDictionaryCreateMutable(kCFAllocatorDefault, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (!dict) {
        CFRelease(cfVal);
        CFRelease(cfKey);
        return false;
    }
    CFDictionarySetValue(dict, cfKey, cfVal);
    bool ok = GLDTSetSystemGestureProperties(dict);
    CFRelease(dict);
    CFRelease(cfVal);
    CFRelease(cfKey);
    return ok;
}

