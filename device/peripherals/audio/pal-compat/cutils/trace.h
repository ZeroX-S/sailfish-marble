#pragma once
#include <stdlib.h>
#include <syslog.h>
#define ATRACE_TAG_AUDIO (1 << 8)
#define ATRACE_BEGIN(name) do { if (getenv("MARBLE_PAL_TRACE")) syslog(LOG_DEBUG, "PAL begin %s", name); } while (0)
#define ATRACE_END() do { if (getenv("MARBLE_PAL_TRACE")) syslog(LOG_DEBUG, "PAL end"); } while (0)
#define ATRACE_ASYNC_BEGIN(name, cookie) do { if (getenv("MARBLE_PAL_TRACE")) syslog(LOG_DEBUG, "PAL async begin %s %d", name, (int)(cookie)); } while (0)
#define ATRACE_ASYNC_END(name, cookie) do { if (getenv("MARBLE_PAL_TRACE")) syslog(LOG_DEBUG, "PAL async end %s %d", name, (int)(cookie)); } while (0)
