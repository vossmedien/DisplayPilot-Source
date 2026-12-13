#ifndef DISPLAY_PILOT_DDC_FRAME_PARSER_H
#define DISPLAY_PILOT_DDC_FRAME_PARSER_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    DPDDCFrameParseSuccess = 0,
    DPDDCFrameParseInvalidArgument = -2001,
    DPDDCFrameParseTruncated = -2002,
    DPDDCFrameParseInvalidHeader = -2003,
    DPDDCFrameParseInvalidLength = -2004,
    DPDDCFrameParseInvalidOpcode = -2005,
    DPDDCFrameParseUnexpectedVCPCode = -2006,
    DPDDCFrameParseDisplayError = -2007,
    DPDDCFrameParseInvalidChecksum = -2008
};

typedef struct {
    uint8_t resultCode;
    uint8_t vcpCode;
    uint8_t typeCode;
    uint16_t maximumValue;
    uint16_t currentValue;
    size_t frameLength;
} DPDDCVCPReply;

int32_t DPDDCParseVCPReply(
    const uint8_t *bytes,
    size_t byteCount,
    uint8_t expectedVCPCode,
    DPDDCVCPReply *reply
);

bool DPDDCFrameChecksumIsValid(const uint8_t *bytes, size_t frameLength);

#ifdef __cplusplus
}
#endif

#endif
