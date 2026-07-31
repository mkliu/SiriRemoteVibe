#include <ApplicationServices/ApplicationServices.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/hidsystem/IOHIDLib.h>
#include <IOKit/hidsystem/ev_keymap.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int parse_int(const char *value, const char *name) {
    char *end = NULL;
    errno = 0;
    long parsed = strtol(value, &end, 10);
    if (errno != 0 || !end || *end != '\0' || parsed < INT32_MIN || parsed > INT32_MAX) {
        fprintf(stderr, "invalid %s: %s\n", name, value);
        exit(64);
    }
    return (int)parsed;
}

static io_connect_t open_hid_system(void) {
    io_service_t service = IOServiceGetMatchingService(
        kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass));
    if (service == IO_OBJECT_NULL) {
        fprintf(stderr, "IOHIDSystem service not found\n");
        return IO_OBJECT_NULL;
    }

    io_connect_t connection = IO_OBJECT_NULL;
    kern_return_t result = IOServiceOpen(
        service, mach_task_self(), kIOHIDParamConnectType, &connection);
    IOObjectRelease(service);
    if (result != KERN_SUCCESS) {
        fprintf(stderr, "IOServiceOpen failed: 0x%08x\n", result);
        return IO_OBJECT_NULL;
    }
    return connection;
}

static CGPoint cursor_location(void) {
    CGEventRef event = CGEventCreate(NULL);
    if (!event) return CGPointZero;
    CGPoint point = CGEventGetLocation(event);
    CFRelease(event);
    return point;
}

int main(int argc, char **argv) {
    int dx = argc > 1 ? parse_int(argv[1], "dx") : 3;
    int dy = argc > 2 ? parse_int(argv[2], "dy") : 0;
    int count = argc > 3 ? parse_int(argv[3], "count") : 30;
    int interval_us = argc > 4 ? parse_int(argv[4], "interval_us") : 10000;
    if (count <= 0 || interval_us < 0) {
        fprintf(stderr, "count must be positive and interval_us must be non-negative\n");
        return 64;
    }

    io_connect_t connection = open_hid_system();
    if (connection == IO_OBJECT_NULL) return 1;

    CGPoint before = cursor_location();
    printf("before=(%.0f,%.0f) delta=(%d,%d) count=%d interval_us=%d\n",
           before.x, before.y, dx, dy, count, interval_us);

    NXEventData data;
    memset(&data, 0, sizeof(data));
    data.mouseMove.dx = dx;
    data.mouseMove.dy = dy;
    IOGPoint location = {0, 0};

    int failures = 0;
    for (int index = 0; index < count; index++) {
        kern_return_t result = IOHIDPostEvent(
            connection,
            NX_MOUSEMOVED,
            location,
            &data,
            kNXEventDataVersion,
            NX_NONCOALSESCEDMASK,
            kIOHIDSetRelativeCursorPosition);
        if (result != KERN_SUCCESS) {
            fprintf(stderr, "event %d failed: 0x%08x\n", index + 1, result);
            failures++;
            break;
        }
        if (interval_us > 0) usleep((useconds_t)interval_us);
    }

    CGPoint after = cursor_location();
    printf("after=(%.0f,%.0f) observed_delta=(%.0f,%.0f) failures=%d\n",
           after.x, after.y, after.x - before.x, after.y - before.y, failures);
    IOServiceClose(connection);
    return failures == 0 ? 0 : 2;
}
