/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef MARBLE_TDM_H
#define MARBLE_TDM_H

/* q6apm-lpass-dais loads before the PRM provider in the Marble boot list. */
#define MARBLE_V9_TDM_ATTR_INVERT_NO_COUPLING	4
void marble_ter_tdm_clock_applied(bool inverted);

#endif
