#pragma once
#include <windows.h>

/* Reads the ini, patches the critical section import (csspin=) and the eight imports with x86
 * bodies (imports=), installs the queue's lock-free pool (queue_lockfree=) or its counting probe
 * (queue_probe=), and starts the worker thread (from DllMain; the thread runs once the loader lock is
 * free). */
void ui_scale_start(HINSTANCE self);
/* The last lines of the log, at process exit (from DllMain). */
void ui_scale_stop(void);
/* One line into gw2-ui-scale.log next to the DLL. */
void ui_log(const char *fmt, ...);
