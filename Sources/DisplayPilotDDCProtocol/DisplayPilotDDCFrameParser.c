#include "DisplayPilotDDCFrameParser.h"

#include <string.h>

enum {
    DPDDCReplySourceAddress = 0x6E,
    DPDDCReplyLengthMarker = 0x80,
    DPDDCGetVCPReplyOpcode = 0x02,
    DPDDCGetVCPReplyPayloadLength = 0x08,
    DPDDCHostVirtualAddress = 0x50
};

bool DPDDCFrameChecksumIsValid(const uint8_t *bytes, size_t frameLength) {
    if (bytes == NULL || frameLength < 3) {
        return false;
    }

    uint8_t checksum = DPDDCHostVirtualAddress;
    for (size_t index = 0; index < frameLength; index++) {
        checksum ^= bytes[index];
    }
    return checksum == 0;
}

int32_t DPDDCParseVCPReply(
    const uint8_t *bytes,
    size_t byteCount,
    uint8_t expectedVCPCode,
    DPDDCVCPReply *reply
) {
    if (bytes == NULL || reply == NULL) {
        return DPDDCFrameParseInvalidArgument;
    }
    memset(reply, 0, sizeof(*reply));

    if (byteCount < 3) {
        return DPDDCFrameParseTruncated;
    }
    if (bytes[0] != DPDDCReplySourceAddress || (bytes[1] & DPDDCReplyLengthMarker) == 0) {
        return DPDDCFrameParseInvalidHeader;
    }

    const size_t payloadLength = (size_t)(bytes[1] & 0x7F);
    const size_t frameLength = payloadLength + 3;
    if (payloadLength != DPDDCGetVCPReplyPayloadLength) {
        return DPDDCFrameParseInvalidLength;
    }
    if (frameLength > byteCount) {
        return DPDDCFrameParseTruncated;
    }
    if (bytes[2] != DPDDCGetVCPReplyOpcode) {
        return DPDDCFrameParseInvalidOpcode;
    }
    if (bytes[4] != expectedVCPCode) {
        return DPDDCFrameParseUnexpectedVCPCode;
    }
    if (bytes[3] != 0) {
        return DPDDCFrameParseDisplayError;
    }
    if (!DPDDCFrameChecksumIsValid(bytes, frameLength)) {
        return DPDDCFrameParseInvalidChecksum;
    }

    reply->resultCode = bytes[3];
    reply->vcpCode = bytes[4];
    reply->typeCode = bytes[5];
    reply->maximumValue = ((uint16_t)bytes[6] << 8) | (uint16_t)bytes[7];
    reply->currentValue = ((uint16_t)bytes[8] << 8) | (uint16_t)bytes[9];
    reply->frameLength = frameLength;
    return DPDDCFrameParseSuccess;
}
