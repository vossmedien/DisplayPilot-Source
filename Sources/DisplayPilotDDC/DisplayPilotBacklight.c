#include "DisplayPilotBacklight.h"
#include "DisplayPilotDDC.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>

static int dictionaryInt64(CFDictionaryRef dictionary, CFStringRef key, int64_t *result) {
    if (dictionary == NULL || key == NULL || result == NULL) {
        return 0;
    }

    CFTypeRef value = CFDictionaryGetValue(dictionary, key);
    if (value == NULL || CFGetTypeID(value) != CFNumberGetTypeID()) {
        return 0;
    }

    return CFNumberGetValue((CFNumberRef)value, kCFNumberSInt64Type, result);
}

static io_service_t copyBuiltInBacklightService(void) {
    CFMutableDictionaryRef matching = IOServiceMatching("AppleARMBacklight");
    if (matching == NULL) {
        return IO_OBJECT_NULL;
    }

    return IOServiceGetMatchingService(kIOMainPortDefault, matching);
}

static int backlightBrightnessValues(
    io_service_t service,
    int64_t *minimum,
    int64_t *maximum,
    int64_t *value
) {
    CFTypeRef parameters = IORegistryEntryCreateCFProperty(
        service,
        CFSTR("IODisplayParameters"),
        kCFAllocatorDefault,
        0
    );
    if (parameters == NULL || CFGetTypeID(parameters) != CFDictionaryGetTypeID()) {
        if (parameters != NULL) {
            CFRelease(parameters);
        }
        return 0;
    }

    CFTypeRef brightness = CFDictionaryGetValue((CFDictionaryRef)parameters, CFSTR("brightness"));
    if (brightness == NULL || CFGetTypeID(brightness) != CFDictionaryGetTypeID()) {
        CFRelease(parameters);
        return 0;
    }

    int didRead = dictionaryInt64((CFDictionaryRef)brightness, CFSTR("min"), minimum) &&
        dictionaryInt64((CFDictionaryRef)brightness, CFSTR("max"), maximum) &&
        dictionaryInt64((CFDictionaryRef)brightness, CFSTR("value"), value);
    CFRelease(parameters);
    return didRead;
}

int32_t DPBacklightGetBrightness(float *brightness) {
    if (brightness == NULL) {
        return DPDDCStatusInvalidArgument;
    }

    io_service_t service = copyBuiltInBacklightService();
    if (service == IO_OBJECT_NULL) {
        return DPDDCStatusDisplayNotFound;
    }

    int64_t minimum = 0;
    int64_t maximum = 0;
    int64_t value = 0;
    int didRead = backlightBrightnessValues(service, &minimum, &maximum, &value);
    IOObjectRelease(service);

    if (!didRead || maximum <= minimum) {
        return DPDDCStatusRequestFailed;
    }

    double normalized = (double)(value - minimum) / (double)(maximum - minimum);
    if (normalized < 0.0) {
        normalized = 0.0;
    } else if (normalized > 1.0) {
        normalized = 1.0;
    }

    *brightness = (float)normalized;
    return DPDDCStatusSuccess;
}

static int32_t writeBacklightBrightness(
    io_service_t service,
    CFDictionaryRef parameters,
    CFDictionaryRef brightnessEntry,
    int64_t targetValue
) {
    CFMutableDictionaryRef mutableParameters = CFDictionaryCreateMutableCopy(
        kCFAllocatorDefault,
        0,
        parameters
    );
    CFMutableDictionaryRef mutableBrightness = CFDictionaryCreateMutableCopy(
        kCFAllocatorDefault,
        0,
        brightnessEntry
    );
    CFNumberRef targetNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt64Type, &targetValue);

    if (mutableParameters == NULL || mutableBrightness == NULL || targetNumber == NULL) {
        if (targetNumber != NULL) {
            CFRelease(targetNumber);
        }
        if (mutableBrightness != NULL) {
            CFRelease(mutableBrightness);
        }
        if (mutableParameters != NULL) {
            CFRelease(mutableParameters);
        }
        return DPDDCStatusRequestFailed;
    }

    CFDictionarySetValue(mutableBrightness, CFSTR("value"), targetNumber);
    CFDictionarySetValue(mutableParameters, CFSTR("brightness"), mutableBrightness);
    kern_return_t result = IORegistryEntrySetCFProperty(service, CFSTR("IODisplayParameters"), mutableParameters);

    CFRelease(targetNumber);
    CFRelease(mutableBrightness);
    CFRelease(mutableParameters);

    return result == KERN_SUCCESS ? DPDDCStatusSuccess : DPDDCStatusRequestFailed;
}

int32_t DPBacklightSetBrightness(float brightness) {
    if (brightness < 0.0f) {
        brightness = 0.0f;
    } else if (brightness > 1.0f) {
        brightness = 1.0f;
    }

    io_service_t service = copyBuiltInBacklightService();
    if (service == IO_OBJECT_NULL) {
        return DPDDCStatusDisplayNotFound;
    }

    CFTypeRef parameters = IORegistryEntryCreateCFProperty(
        service,
        CFSTR("IODisplayParameters"),
        kCFAllocatorDefault,
        0
    );
    if (parameters == NULL || CFGetTypeID(parameters) != CFDictionaryGetTypeID()) {
        if (parameters != NULL) {
            CFRelease(parameters);
        }
        IOObjectRelease(service);
        return DPDDCStatusRequestFailed;
    }

    CFTypeRef brightnessEntry = CFDictionaryGetValue((CFDictionaryRef)parameters, CFSTR("brightness"));
    if (brightnessEntry == NULL || CFGetTypeID(brightnessEntry) != CFDictionaryGetTypeID()) {
        CFRelease(parameters);
        IOObjectRelease(service);
        return DPDDCStatusRequestFailed;
    }

    int64_t minimum = 0;
    int64_t maximum = 0;
    int didRead = dictionaryInt64((CFDictionaryRef)brightnessEntry, CFSTR("min"), &minimum) &&
        dictionaryInt64((CFDictionaryRef)brightnessEntry, CFSTR("max"), &maximum);
    if (!didRead || maximum <= minimum) {
        CFRelease(parameters);
        IOObjectRelease(service);
        return DPDDCStatusRequestFailed;
    }

    int64_t targetValue = minimum + (int64_t)llround((double)(maximum - minimum) * brightness);
    if (targetValue < minimum) {
        targetValue = minimum;
    } else if (targetValue > maximum) {
        targetValue = maximum;
    }

    int32_t result = writeBacklightBrightness(
        service,
        (CFDictionaryRef)parameters,
        (CFDictionaryRef)brightnessEntry,
        targetValue
    );
    CFRelease(parameters);
    IOObjectRelease(service);
    return result;
}
