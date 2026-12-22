#import "DisplayPilotPrivateBridge.h"

#import <errno.h>
#import <fcntl.h>
#import <signal.h>
#import <spawn.h>
#import <stdlib.h>
#import <string.h>
#import <sys/wait.h>
#import <time.h>
#import <unistd.h>

extern char **environ;

static void DPFreeStrings(char **values);

static void DPCloseDescriptor(int descriptor)
{
    if (descriptor >= 0) {
        close(descriptor);
    }
}

static void DPClosePipes(int pipes[3][2])
{
    for (int pipe_index = 0; pipe_index < 3; ++pipe_index) {
        DPCloseDescriptor(pipes[pipe_index][0]);
        DPCloseDescriptor(pipes[pipe_index][1]);
    }
}

static int DPMakePipe(int descriptors[2])
{
    if (pipe(descriptors) != 0) {
        return errno;
    }
    for (int index = 0; index < 2; ++index) {
        int descriptor = descriptors[index];
        if (descriptor <= STDERR_FILENO) {
            int replacement = fcntl(descriptor, F_DUPFD_CLOEXEC, STDERR_FILENO + 1);
            if (replacement < 0) {
                int error = errno;
                DPCloseDescriptor(descriptors[0]);
                DPCloseDescriptor(descriptors[1]);
                descriptors[0] = descriptors[1] = -1;
                return error;
            }
            close(descriptor);
            descriptors[index] = replacement;
        } else if (fcntl(descriptor, F_SETFD, FD_CLOEXEC) != 0) {
            int error = errno;
            DPCloseDescriptor(descriptors[0]);
            DPCloseDescriptor(descriptors[1]);
            descriptors[0] = descriptors[1] = -1;
            return error;
        }
    }
    return 0;
}

static char **DPArguments(NSString *path, NSArray<NSString *> *arguments)
{
    char **values = calloc(arguments.count + 2, sizeof(char *));
    if (!values) {
        return NULL;
    }
    values[0] = strdup(path.fileSystemRepresentation);
    if (!values[0]) {
        DPFreeStrings(values);
        return NULL;
    }
    for (NSUInteger index = 0; index < arguments.count; ++index) {
        values[index + 1] = strdup(arguments[index].UTF8String);
        if (!values[index + 1]) {
            DPFreeStrings(values);
            return NULL;
        }
    }
    return values;
}

static char **DPEnvironment(NSDictionary<NSString *, NSString *> *environment)
{
    if (!environment) {
        return NULL;
    }
    NSArray<NSString *> *keys = [environment.allKeys sortedArrayUsingSelector:@selector(compare:)];
    char **values = calloc(keys.count + 1, sizeof(char *));
    if (!values) {
        return NULL;
    }
    for (NSUInteger index = 0; index < keys.count; ++index) {
        NSString *key = keys[index];
        NSString *entry = [NSString stringWithFormat:@"%@=%@", key, environment[key]];
        values[index] = strdup(entry.UTF8String);
        if (!values[index]) {
            DPFreeStrings(values);
            return NULL;
        }
    }
    return values;
}

static void DPFreeStrings(char **values)
{
    if (!values) {
        return;
    }
    for (NSUInteger index = 0; values[index]; ++index) {
        free(values[index]);
    }
    free(values);
}

int32_t DPSpawnProcessInNewProcessGroup(
    NSString *path,
    NSArray<NSString *> *arguments,
    NSDictionary<NSString *, NSString *> *environment,
    NSString *current_directory,
    DPSpawnedProcess *spawned_process
) {
    if (!spawned_process || path.length == 0) {
        return EINVAL;
    }
    int pipes[3][2] = {{-1, -1}, {-1, -1}, {-1, -1}};
    int error = 0;
    for (int index = 0; index < 3; ++index) {
        if ((error = DPMakePipe(pipes[index])) != 0) {
            DPClosePipes(pipes);
            return error;
        }
    }

    char **arguments_values = DPArguments(path, arguments);
    char **environment_values = DPEnvironment(environment);
    if (!arguments_values || (environment && !environment_values)) {
        error = ENOMEM;
        goto cleanup_strings;
    }

    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attributes;
    if ((error = posix_spawn_file_actions_init(&actions)) != 0) {
        goto cleanup_strings;
    }
    if ((error = posix_spawnattr_init(&attributes)) != 0) {
        posix_spawn_file_actions_destroy(&actions);
        goto cleanup_strings;
    }

#define DP_REQUIRE(call) do { if ((error = (call)) != 0) { goto cleanup_spawn; } } while (0)
    DP_REQUIRE(posix_spawn_file_actions_adddup2(&actions, pipes[0][0], STDIN_FILENO));
    DP_REQUIRE(posix_spawn_file_actions_adddup2(&actions, pipes[1][1], STDOUT_FILENO));
    DP_REQUIRE(posix_spawn_file_actions_adddup2(&actions, pipes[2][1], STDERR_FILENO));
    for (int pipe_index = 0; pipe_index < 3; ++pipe_index) {
        DP_REQUIRE(posix_spawn_file_actions_addclose(&actions, pipes[pipe_index][0]));
        DP_REQUIRE(posix_spawn_file_actions_addclose(&actions, pipes[pipe_index][1]));
    }
    if (current_directory) {
        DP_REQUIRE(posix_spawn_file_actions_addchdir(
            &actions,
            current_directory.fileSystemRepresentation
        ));
    }
    // Dispatch workers block signals and children inherit that. Without a clean
    // mask a child never sees SIGTERM and can only be killed.
    sigset_t no_signals;
    sigset_t all_signals;
    sigemptyset(&no_signals);
    sigfillset(&all_signals);
    DP_REQUIRE(posix_spawnattr_setsigmask(&attributes, &no_signals));
    DP_REQUIRE(posix_spawnattr_setsigdefault(&attributes, &all_signals));
    short flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT
        | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF;
    DP_REQUIRE(posix_spawnattr_setpgroup(&attributes, 0));
    DP_REQUIRE(posix_spawnattr_setflags(&attributes, flags));

    pid_t process_id = 0;
    error = posix_spawn(
        &process_id,
        path.fileSystemRepresentation,
        &actions,
        &attributes,
        arguments_values,
        environment_values ?: environ
    );
    if (error == 0) {
        DPCloseDescriptor(pipes[0][0]);
        DPCloseDescriptor(pipes[1][1]);
        DPCloseDescriptor(pipes[2][1]);
        spawned_process->process_id = process_id;
        spawned_process->process_group_id = process_id;
        spawned_process->standard_input_fd = pipes[0][1];
        spawned_process->standard_output_fd = pipes[1][0];
        spawned_process->standard_error_fd = pipes[2][0];
    }

cleanup_spawn:
    posix_spawnattr_destroy(&attributes);
    posix_spawn_file_actions_destroy(&actions);
cleanup_strings:
    DPFreeStrings(arguments_values);
    DPFreeStrings(environment_values);
    if (error != 0) {
        DPClosePipes(pipes);
    }
    return error;
#undef DP_REQUIRE
}

int32_t DPWaitForSpawnedProcess(int32_t process_id, int32_t *termination_status)
{
    if (process_id <= 0 || !termination_status) {
        return EINVAL;
    }
    int status = 0;
    while (waitpid(process_id, &status, 0) < 0) {
        if (errno != EINTR) {
            return errno;
        }
    }
    *termination_status = WIFEXITED(status)
        ? WEXITSTATUS(status)
        : 128 + WTERMSIG(status);
    return 0;
}

int32_t DPSignalSpawnedProcessGroup(int32_t process_group_id, int32_t signal_number)
{
    if (process_group_id <= 1) {
        return EINVAL;
    }
    return kill(-process_group_id, signal_number) == 0 ? 0 : errno;
}

static void DPSleepMilliseconds(uint32_t milliseconds)
{
    struct timespec remaining = {
        .tv_sec = milliseconds / 1000,
        .tv_nsec = (long)(milliseconds % 1000) * 1000000L
    };
    while (nanosleep(&remaining, &remaining) != 0 && errno == EINTR) {
    }
}

/// Real time, because macOS stretches short sleeps of low-priority threads.
static uint64_t DPUptimeMilliseconds(void)
{
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000ULL;
}

int32_t DPTerminateSpawnedProcessGroup(
    int32_t process_group_id,
    uint32_t termination_grace_milliseconds
) {
    if (process_group_id <= 1) {
        return EINVAL;
    }
    int error = DPSignalSpawnedProcessGroup(process_group_id, SIGTERM);
    if (error == ESRCH) {
        return 0;
    }
    if (error != 0) {
        return error;
    }

    const uint32_t polling_interval_milliseconds = 10;
    const uint64_t grace_deadline = DPUptimeMilliseconds() + termination_grace_milliseconds;
    while (DPUptimeMilliseconds() < grace_deadline) {
        DPSleepMilliseconds(polling_interval_milliseconds);
        error = DPSignalSpawnedProcessGroup(process_group_id, 0);
        if (error == ESRCH) {
            return 0;
        }
        if (error != 0 && error != EPERM) {
            return error;
        }
    }

    error = DPSignalSpawnedProcessGroup(process_group_id, SIGKILL);
    if (error == ESRCH) {
        return 0;
    }
    if (error != 0) {
        return error;
    }
    const uint64_t kill_deadline = DPUptimeMilliseconds() + 2000;
    while (DPUptimeMilliseconds() < kill_deadline) {
        error = DPSignalSpawnedProcessGroup(process_group_id, 0);
        if (error == ESRCH) {
            return 0;
        }
        if (error != 0 && error != EPERM) {
            return error;
        }
        DPSleepMilliseconds(polling_interval_milliseconds);
    }
    return ETIMEDOUT;
}
