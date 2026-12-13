#ifndef DISPLAY_PILOT_PRIVATE_BRIDGE_H
#define DISPLAY_PILOT_PRIVATE_BRIDGE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif

bool DPBridgedWindowSpaceMoveIsAvailable(void);
bool DPPerformBridgedWindowSpaceMove(uint32_t window_id, uint64_t space_id);

#ifdef __OBJC__
NS_ASSUME_NONNULL_BEGIN

typedef struct {
    int32_t process_id;
    int32_t process_group_id;
    int32_t standard_input_fd;
    int32_t standard_output_fd;
    int32_t standard_error_fd;
} DPSpawnedProcess;

int32_t DPSpawnProcessInNewProcessGroup(
    NSString *executable_path,
    NSArray<NSString *> *arguments,
    NSDictionary<NSString *, NSString *> * _Nullable environment,
    NSString * _Nullable current_directory,
    DPSpawnedProcess *spawned_process
);
int32_t DPWaitForSpawnedProcess(int32_t process_id, int32_t *termination_status);
int32_t DPSignalSpawnedProcessGroup(int32_t process_group_id, int32_t signal_number);
int32_t DPTerminateSpawnedProcessGroup(
    int32_t process_group_id,
    uint32_t termination_grace_milliseconds
);

NS_ASSUME_NONNULL_END
#endif

#endif
