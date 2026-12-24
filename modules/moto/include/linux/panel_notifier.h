/* Copyright (c) 2016, Motorola Mobility, LLC.
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License version 2 and
 * only version 2 as published by the Free Software Foundation.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 */

#ifndef __PANEL_NOTIFIER_H__
#define __PANEL_NOTIFIER_H__

#include <linux/notifier.h>

enum panel_event {
	PANEL_EVENT_PRE_DISPLAY_OFF,
	PANEL_EVENT_PRE_DISPLAY_ON,
	PANEL_EVENT_DISPLAY_OFF,
	PANEL_EVENT_DISPLAY_ON,
	PANEL_EVENT_DISPLAY_ON_PREPARE,
};

#ifdef CONFIG_PANEL_NOTIFICATIONS

#define MAX_PANEL_IDX 2
enum touch_panel_id {
	TOUCH_PANEL_IDX_PRIMARY = 0,
	TOUCH_PANEL_MAX_IDX,
};

int panel_register_notifier(struct notifier_block *nb);
int panel_unregister_notifier(struct notifier_block *nb);
int panel_notify(unsigned int event, void *data);
int touch_set_state(int state, int panel_idx);
int check_touch_state(int *state, int panel_idx);

#else

#include <linux/errno.h>
static inline int panel_register_notifier(struct notifier_block *nb)
{
	return -ENOSYS;
}
static inline int panel_unregister_notifier(struct notifier_block *nb)
{
	return -ENOSYS;
}
static inline int panel_notify(unsigned int event, void *data)
{
	return -ENOSYS;
}
/*
 * 5.15 has no Moto panel_notifier provider.  Keep a per-module touch power
 * state (nothing in the 5.15 tree consumes check_touch_state()) so the touch
 * drivers using the old helper API still link.
 */
static inline int *__moto_touch_state_array(void)
{
	static int touch_state[2];

	return touch_state;
}
static inline int touch_set_state(int state, int panel_idx)
{
	if (panel_idx < 0 || panel_idx >= 2)
		return -EINVAL;

	__moto_touch_state_array()[panel_idx] = state;
	return 0;
}
static inline int check_touch_state(int *state, int panel_idx)
{
	if (!state || panel_idx < 0 || panel_idx >= 2)
		return -EINVAL;

	*state = __moto_touch_state_array()[panel_idx];
	return 0;
}

#endif /* CONFIG_PANEL_NOTIFICATIONS */
#endif /* __PANEL_NOTIFIER_H__ */
