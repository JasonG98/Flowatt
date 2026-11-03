#include "FlowattC.h"
#include <libproc.h>

int32_t fw_parent_pid(int32_t pid) {
    struct proc_bsdinfo info;
    int result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof(info));
    if (result != (int)sizeof(info)) { return -1; }
    return (int32_t)info.pbi_ppid;
}
