// Layout and signatures of the private MultitouchSupport, DisplayServices and Dock calls used by Kantpad.
// Everything is looked up with dlsym at run time, so a missing symbol turns a feature off instead of crashing.
#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

typedef void *MTDeviceRef;
typedef struct { float x, y; } MTVector;
typedef struct { MTVector position, velocity; } MTReadout;
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;          // 3 = making contact, 4 = touching
    int32_t fingerID, handID;
    MTReadout normalized;   // 0...1 from the bottom left
    float size;
    int32_t reserved1;
    float angle, majorAxis, minorAxis;
    MTReadout millimeters;
    int32_t reserved2[2];
    float density;
} MTTouch;

typedef int (*MTFrameCallback)(MTDeviceRef, MTTouch *, int32_t count, double timestamp, int32_t frame);
typedef CFArrayRef (*MTDeviceCreateListFn)(void);
typedef void (*MTRegisterFn)(MTDeviceRef, MTFrameCallback);
typedef int32_t (*MTDeviceStartFn)(MTDeviceRef, int32_t);
typedef int32_t (*MTDeviceStopFn)(MTDeviceRef);
typedef int32_t (*MTDeviceGetIDFn)(MTDeviceRef, uint64_t *);
typedef int32_t (*MTDeviceGetSizeFn)(MTDeviceRef, int32_t *, int32_t *);
typedef CFTypeRef (*MTActuatorCreateFn)(uint64_t);
typedef int32_t (*MTActuatorOpenFn)(CFTypeRef);
typedef int32_t (*MTActuatorActuateFn)(CFTypeRef, int32_t, uint32_t, float, float);
typedef int32_t (*DSGetBrightnessFn)(CGDirectDisplayID, float *);
typedef int32_t (*DSSetBrightnessFn)(CGDirectDisplayID, float);
typedef void (*CoreDockSendFn)(CFStringRef, int32_t);
typedef bool (*MRSendCommandFn)(int32_t, CFDictionaryRef);
typedef int32_t (*SACLockFn)(void);
