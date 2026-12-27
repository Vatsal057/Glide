#ifndef GLIDE_MULTITOUCH_BRIDGE_H
#define GLIDE_MULTITOUCH_BRIDGE_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    int32_t identifier;
    int32_t state;
    float x;
    float y;
    float vx;
    float vy;
    float size;
} GLDTouchPoint;

typedef void (*GLDTFrameCallback)(
    const GLDTouchPoint *points,
    int32_t count,
    double timestamp,
    void *context
);

typedef void (*GLDTButtonStateCallback)(
    int32_t buttonState,
    double timestamp,
    void *context
);

void GLDTSetButtonStateCallback(GLDTButtonStateCallback callback, void *context);
int32_t GLDTGetLastButtonState(void);
void GLDTSetLastButtonStateForTest(int32_t state);


typedef int32_t GLDTStatus;
enum {
    GLDTStatusAvailable = 0,
    GLDTStatusInvalidCallback = 1,
    GLDTStatusFrameworkUnavailable = 2,
    GLDTStatusRequiredSymbolsUnavailable = 3,
    GLDTStatusDefaultDeviceUnavailable = 4,
    GLDTStatusStartFailed = 5
};

GLDTStatus GLDTGetAvailabilityStatus(void);
GLDTStatus GLDTGetLastStartStatus(void);
bool GLDTIsAvailable(void);

// Whether the device Glide holds is still started. A sleep/wake cycle can leave the
// handle in place while the hardware behind it has gone, and a handle acquired
// before the trackpad finishes re-enumerating never delivers a frame; either way
// this reports false and the device needs rebuilding. False also when nothing is
// started. True when the state cannot be established, so a working device is never
// torn down on a guess.
bool GLDTIsDeviceRunning(void);
bool GLDTStart(GLDTFrameCallback callback, void *context);
void GLDTStop(void);

/// Fewest simultaneous contacts a frame must carry to be forwarded to Swift.
/// Defaults to 3 — the floor for every gesture rule — which keeps one- and
/// two-finger cursor work entirely out of the app. Features that need sparser
/// contact (the corner TrackPoint reads a single finger) lower it to 1 while
/// they are enabled. Clamped to 1...32; safe to call from any thread.
void GLDTSetMinimumContactCount(int32_t count);

/// Physical size of the sensor surface in millimetres, or false when the device or
/// the symbol is unavailable.
///
/// Edge margins are configured in millimetres so the same number feels the same on
/// any trackpad. Assuming a nominal size instead makes that a lie on every machine
/// whose trackpad differs — the setting silently means something else.
bool GLDTGetSurfaceDimensions(double *width_mm, double *height_mm);

#include <CoreFoundation/CoreFoundation.h>

/// Sets macOS system gesture properties directly in the kernel event status driver
/// via NXOpenEventStatus / IOConnectSetCFProperties. This takes effect immediately
/// without requiring a Dock restart or user logout.
bool GLDTSetSystemGestureProperties(CFDictionaryRef properties);
bool GLDTSetSystemGestureProperty(const char *key, int value);

/// Controls hardware force response (pressure threshold) and Taptic system actuations.
/// Disabling silences the native physical click sound/vibration so Glide can deliver
/// clean synthesized haptics without hardware double-crunch.
void GLDTSetHardwareClickFingerMask(uint64_t mask);
bool GLDTIsHardwareClickConfigured(int32_t count);
bool GLDTSetSystemResponseEnabled(bool enabled);
bool GLDTGetSystemResponseEnabled(void);
void GLDTSimulateTouchStatesForTest(const int32_t *states, int32_t count, int32_t buttonState);

#endif



