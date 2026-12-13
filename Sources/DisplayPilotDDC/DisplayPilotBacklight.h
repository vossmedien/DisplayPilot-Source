#ifndef DISPLAY_PILOT_BACKLIGHT_H
#define DISPLAY_PILOT_BACKLIGHT_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

int32_t DPBacklightGetBrightness(float *brightness);
int32_t DPBacklightSetBrightness(float brightness);

#ifdef __cplusplus
}
#endif

#endif
