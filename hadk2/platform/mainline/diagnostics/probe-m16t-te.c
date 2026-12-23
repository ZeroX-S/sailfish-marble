/* SPDX-License-Identifier: GPL-2.0-only */
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <linux/gpio.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static int64_t monotonic_ms(void)
{
	struct timespec now;

	if (clock_gettime(CLOCK_MONOTONIC, &now) < 0)
		return -1;
	return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

int main(int argc, char **argv)
{
	struct gpio_v2_line_request request = {
		.offsets = { 86 },
		.consumer = "marble-panel-te",
		.config.flags = GPIO_V2_LINE_FLAG_INPUT |
				GPIO_V2_LINE_FLAG_EDGE_RISING,
		.num_lines = 1,
	};
	struct gpio_v2_line_event event;
	uint64_t first = 0, last = 0;
	unsigned int count = 0, settling_edges = 0;
	int64_t now, sample_start, deadline;
	struct pollfd line;
	int chip, result = 1;
	int settle = argc == 3 && strcmp(argv[2], "--settle") == 0;

	if (argc != 2 && !settle) {
		fprintf(stderr, "Usage: %s TLMM_GPIOCHIP [--settle]\n", argv[0]);
		return 2;
	}
	chip = open(argv[1], O_RDONLY | O_CLOEXEC);
	if (chip < 0) {
		perror("open Marble TLMM GPIO chip");
		return 1;
	}
	if (ioctl(chip, GPIO_V2_GET_LINE_IOCTL, &request) < 0) {
		perror("request GPIO 86 as a rising-edge input");
		close(chip);
		return 1;
	}
	close(chip);

	now = monotonic_ms();
	if (now < 0)
		goto close_line;
	sample_start = now + (settle ? 250 : 0);
	deadline = sample_start + 2000;
	line = (struct pollfd){ .fd = request.fd, .events = POLLIN };
	while (now < deadline) {
		int ready = poll(&line, 1, (int)(deadline - now));

		if (ready == 0)
			break;
		if (ready < 0 && errno != EINTR)
			goto close_line;
		if (ready > 0) {
			if (!(line.revents & POLLIN) ||
			    read(request.fd, &event, sizeof(event)) != sizeof(event))
				goto close_line;
			if (settle && event.timestamp_ns / 1000000 < (uint64_t)sample_start) {
				settling_edges++;
			} else {
				if (count == 0)
					first = event.timestamp_ns;
				last = event.timestamp_ns;
				count++;
			}
		}
		now = monotonic_ms();
		if (now < 0)
			goto close_line;
	}
	printf("marble_panel_te=measured|gpio=86|interval_ms=2000|rising_edges=%u",
	       count);
	if (count > 1 && last > first)
		printf("|mean_interval_us=%" PRIu64, (last - first) / (count - 1) / 1000);
	if (settle)
		printf("|settling_edges=%u", settling_edges);
	putchar('\n');
	result = 0;

close_line:
	close(request.fd);
	return result;
}
