#pragma once
#include <syslog.h>
#define ALOGE(...) syslog(LOG_ERR, __VA_ARGS__)
#define ALOGW(...) syslog(LOG_WARNING, __VA_ARGS__)
#define ALOGI(...) syslog(LOG_INFO, __VA_ARGS__)
#define ALOGD(...) syslog(LOG_DEBUG, __VA_ARGS__)
#define ALOGV(...) syslog(LOG_DEBUG, __VA_ARGS__)
#include <stdlib.h>
#define LOG_ALWAYS_FATAL(...) do { syslog(LOG_CRIT, __VA_ARGS__); abort(); } while (0)
#define ALOGE_IF(cond, ...) do { if (cond) ALOGE(__VA_ARGS__); } while (0)
#define ALOGW_IF(cond, ...) do { if (cond) ALOGW(__VA_ARGS__); } while (0)
#define ALOGI_IF(cond, ...) do { if (cond) ALOGI(__VA_ARGS__); } while (0)
#define ALOGD_IF(cond, ...) do { if (cond) ALOGD(__VA_ARGS__); } while (0)
#define ALOGV_IF(cond, ...) do { if (cond) ALOGV(__VA_ARGS__); } while (0)
