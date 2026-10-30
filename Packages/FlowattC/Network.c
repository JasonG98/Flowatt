#include "FlowattC.h"
#include <sys/sysctl.h>
#include <sys/socket.h>
#include <net/if.h>
#include <net/route.h>
#include <net/if_media.h>
#include <net/if_dl.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <errno.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

int fw_net_counters(FWNetCounter **counters, size_t *count) {
    *counters = NULL; *count = 0;
    int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    for (int attempt = 0; attempt < 3; attempt++) {
        size_t size = 0;
        if (sysctl(mib, 6, NULL, &size, NULL, 0)) return errno;
        if (!size) return 0;
        char *data = malloc(size);
        if (!data) return ENOMEM;
        if (sysctl(mib, 6, data, &size, NULL, 0)) {
            int error = errno; free(data);
            if (error == ENOMEM) continue;
            return error;
        }
        size_t capacity = size / sizeof(struct if_msghdr2) + 1;
        FWNetCounter *items = calloc(capacity, sizeof(*items));
        if (!items) { free(data); return ENOMEM; }
        size_t offset = 0, used = 0;
        // Local ioctl only; this socket never connects, sends, or receives packets.
        int media_socket = socket(AF_INET, SOCK_DGRAM, 0);
        while (offset + 4 <= size) {
            // Copy rather than dereference potentially unaligned route messages.
            uint16_t length; memcpy(&length, data + offset, sizeof(length));
            if (length < 4 || length > size - offset) { if (media_socket >= 0) close(media_socket); free(items); free(data); return EINVAL; }
            if ((uint8_t)data[offset + 3] == RTM_IFINFO2 && length >= sizeof(struct if_msghdr2)) {
                struct if_msghdr2 message; memcpy(&message, data + offset, sizeof(message));
                bool has_name = false;
                size_t name_offset = offsetof(struct sockaddr_dl, sdl_data);
                if (used < capacity && (message.ifm_addrs & RTA_IFP) && !(message.ifm_addrs & (RTA_IFP - 1))
                    && length >= sizeof(message) + name_offset) {
                    struct sockaddr_dl link = {0};
                    size_t available = length - sizeof(message);
                    memcpy(&link, data + offset + sizeof(message), available < sizeof(link) ? available : sizeof(link));
                    if (link.sdl_family == AF_LINK && link.sdl_nlen > 0 && link.sdl_nlen < sizeof(items[used].name)
                        && name_offset + link.sdl_nlen <= available && name_offset + link.sdl_nlen <= link.sdl_len) {
                        memcpy(items[used].name, data + offset + sizeof(message) + name_offset, link.sdl_nlen);
                        has_name = true;
                    }
                }
                // Normally the route message already carries the BSD name. Avoid one sysctl per interface.
                if (used < capacity && (has_name || if_indextoname(message.ifm_index, items[used].name))) {
                    items[used].received = message.ifm_data.ifi_ibytes;
                    items[used].sent = message.ifm_data.ifi_obytes;
                    items[used].is_up = (message.ifm_flags & IFF_UP) != 0;
                    if (media_socket >= 0 && strncmp(items[used].name, "en", 2) == 0) {
                        struct ifmediareq media = {0};
                        strlcpy(media.ifm_name, items[used].name, sizeof(media.ifm_name));
                        if (ioctl(media_socket, SIOCGIFMEDIA, &media) == 0 && (media.ifm_status & IFM_AVALID))
                            items[used].is_up = items[used].is_up && (media.ifm_status & IFM_ACTIVE) != 0;
                    }
                    used++;
                }
            }
            offset += length;
        }
        if (media_socket >= 0) close(media_socket);
        free(data); *counters = items; *count = used; return 0;
    }
    return ENOMEM;
}
void fw_net_free(FWNetCounter *counters) { free(counters); }
